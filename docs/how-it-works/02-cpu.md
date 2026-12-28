# 2. The CPU

[← The big picture](README.md) · [Contents](README.md#contents) · [Memory →](03-memory.md)

The processor does one task continuously. It reads the bytes at `CS:IP`, finds
the instruction, executes it and continues with the next one. The emulated chip
is a 386 in real mode. DOS programs run in this mode. An x87 floating-point unit
is attached.

## Registers

Registers are the internal storage of the processor. The general registers have
32 bits. Older, shorter names refer to parts of the same register:

```
 31              16 15       8 7        0
┌──────────────────┬──────────┬──────────┐
│                  │    AH    │    AL    │   EAX = all 32 bits
└──────────────────┴──────────┴──────────┘   AX  = the low 16 bits
                   └──────── AX ─────────┘
```

A write to `AL` changes the low byte of `EAX` and does not change the other
bytes. `EAX`, `EBX`, `ECX` and `EDX` have byte halves. `ESI`, `EDI`, `EBP` and
`ESP` have only a 16-bit form (`SI`, `DI`, `BP`, `SP`).

| Register | Usual function |
|---|---|
| `AX` | arithmetic, results, service numbers |
| `BX` | base address |
| `CX` | loop and repeat count |
| `DX` | port numbers, high half of multiply and divide |
| `SI`, `DI` | source and destination of string instructions |
| `BP` | access to data in the stack |
| `SP` | top of the stack |
| `CS`, `DS`, `ES`, `SS`, `FS`, `GS` | segments: code, data, extra, stack, two spares ([chapter 3](03-memory.md)) |
| `IP` | offset of the next instruction |

In the code, these are simple arrays: `Regs [8]uint32` and `Segs [6]uint16`. The
order is the same as in the Intel encoding. Thus, a register number from an
instruction byte is directly an array index.

## Flags

Arithmetic instructions record data about their result in the flags register.
Conditional jumps read these flags.

```
bit  11  10   9   8   7   6   5   4   3   2   1   0
    ┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
    │OF │DF │IF │TF │SF │ZF │ 0 │AF │ 0 │PF │ 1 │CF │
    └───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘
```

| Flag | Set when |
|---|---|
| `CF` carry | an unsigned result is too large |
| `ZF` zero | the result is zero |
| `SF` sign | the top bit of the result is 1 |
| `OF` overflow | a signed result is out of range |
| `PF` parity | the low byte has an even number of 1 bits |
| `AF` adjust | there is a carry out of bit 3 (decimal arithmetic) |
| `DF` direction | string instructions must count down |
| `IF` interrupt | hardware interrupts are permitted |
| `TF` trap | the CPU must stop after each instruction (debuggers) |

Some emulators calculate a flag only when a program reads it. This emulator
calculates flags immediately, in [`flags.go`](../../emulator/flags.go). Thus,
the register always contains its real value, and `pushf` is not a special case.

## From bytes to action

x86 instructions do not all have the same length. Each instruction has optional
parts in a fixed order:

```
┌──────────┬────────┬────────┬───────┬──────────────┬───────────┐
│ prefixes │ opcode │ ModR/M │  SIB  │ displacement │ immediate │
└──────────┴────────┴────────┴───────┴──────────────┴───────────┘
   0 or       1-2      0-1      0-1     0,1,2 or 4    0,1,2 or 4      bytes
   more
```

Some instructions have two immediates. Examples are `enter`, and a far jump with
its offset and segment.

This is the pixel write from chapter 1, `mov byte [es:320*100+160], 15`:

```
  26        C6         06             A0 7D            0F
┌────┐    ┌────┐    ┌────┐          ┌───────┐        ┌────┐
│ ES │    │MOV │    │mod │          │ 7DA0h │        │ 15 │
│pfx │    │r/m8│    │reg │          │offset │        │    │
└────┘    │imm8│    │r/m │          │  low  │        └────┘
          └────┘    └─┬──┘          │ first │
                      │             └───────┘
        06h = 00 000 110
              │   │   └── r/m 110 ┐ together: the address is
              └───┼────── mod 00  ┘ a plain 16-bit offset
                  └────── reg 000: part of the opcode here
```

The CPU stores the lowest byte of a number first ("little-endian"). Thus, 7DA0h
appears as `A0 7D`.

`execute` in [`decode.go`](../../emulator/decode.go) uses the same order:

```mermaid
flowchart TD
    S["Snapshot registers"] --> F["Fetch a byte at CS:IP"]
    F --> P{"Prefix?"}
    P -->|"segment, 66h, 67h,<br/>LOCK, REP"| R["Remember it"]
    R --> F
    P -->|no: opcode| X["exec1: one big switch"]
    X -->|"0Fh"| X2["exec0F: second opcode byte"]
    X -->|"D8h-DFh"| FP["fpuOp: x87"]
    X --> M["fetchModRM if the opcode needs it:<br/>register, or segment + offset"]
    M --> W["Read operands, compute,<br/>write result and flags"]
```

A prefix changes the meaning of the bytes after it. `66h` changes the operand
size from 16 to 32 bits. `67h` does the same for addresses. Real-mode code needs
the `66h` prefix to use `EAX`.

### Where the code is

| File | Instructions |
|---|---|
| [`exec.go`](../../emulator/exec.go) | the one-byte opcode switch: moves, stack, jumps, ports |
| [`ops_alu.go`](../../emulator/ops_alu.go) | arithmetic, multiply, divide, decimal adjust |
| [`ops_shift.go`](../../emulator/ops_shift.go) | shifts and rotates |
| [`ops_string.go`](../../emulator/ops_string.go) | `movs`, `stos`, `lods`, `scas`, `cmps`, `ins`, `outs` and `rep` |
| [`ops_0f.go`](../../emulator/ops_0f.go) | two-byte opcodes that start with `0Fh` |
| [`fpu.go`](../../emulator/fpu.go), [`fpu_ops.go`](../../emulator/fpu_ops.go) | x87 |

## The stack

`push` decreases `SP` and stores a value at that address. `pop` reads the value
and increases `SP`. Thus, the stack grows *down* in memory. `call` pushes the
return address, and `ret` pops it into `IP`:

```
 before call        inside the routine      after ret

SP→┌────────┐          ┌────────┐         SP→┌────────┐
   │  data  │          │  data  │            │  data  │
   └────────┘       SP→├────────┤            └────────┘
                       │ return │
    lower              │ address│
    addresses ↓        └────────┘
```

## When an instruction goes wrong

Some instructions cannot complete. Examples are a division by zero, an opcode
that does not exist, and a word that crosses the end of a segment. The CPU then
raises an **exception**. An exception is an interrupt that the CPU sends to
itself.

| Vector | Name | Cause |
|---|---|---|
| 0 | `#DE` | division by zero, or a quotient that is too large |
| 5 | `#BR` | `bound` check failure |
| 6 | `#UD` | invalid opcode |
| 12 | `#SS` | stack access past the 64 KB limit |
| 13 | `#GP` | other access past the 64 KB limit |

After an exception, the registers must be the same as before the instruction.
This is necessary even if the instruction changed a register before the fault.
The emulator uses panic and recover in Go to do this:

```mermaid
flowchart LR
    A["Snapshot<br/>registers"] --> B["Execute"]
    B -->|success| C["Next instruction"]
    B -->|"raise(vec) panics"| D["Recover:<br/>restore the snapshot"]
    D --> E["Interrupt(vec):<br/>the program's handler runs"]
```

These faults belong to the program that runs. Thus, they are never Go errors. Go
errors are only for conditions that the emulator cannot continue from.

## The FPU

The x87 has eight registers in a stack. `fld` pushes a value. `ST0` is always
the top:

```
          fld1            fldpi           faddp
        ┌───────┐       ┌───────┐       ┌───────┐
  ST0 → │  1.0  │ ST0 → │ 3.14… │ ST0 → │ 4.14… │
        └───────┘ ST1 → │  1.0  │       └───────┘
                        └───────┘
```

The real chip uses 80-bit numbers. The emulator uses `float64` values. It
converts them when it loads and stores the 80-bit format. Thus, the last digits
can be different from the hardware.

## How do we know it is right?

Tests compare the core with data from real chips. The data contains millions of
instructions, each with the full state before and after. For the results and the
known differences, refer to [ACCURACY.md](../ACCURACY.md).

The same code also emulates an 8088. `Model8088` and `Model386` select the small
number of behaviors that are different. `asm-emu` always makes a 386. The 8088
is only for the test suite.

[← The big picture](README.md) · [Contents](README.md#contents) · [Memory →](03-memory.md)
