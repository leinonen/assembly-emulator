# 2. The CPU

[← The big picture](README.md) · [Contents](README.md#contents) · [Memory →](03-memory.md)

The processor does one thing: read the bytes at `CS:IP`, work out which
instruction they are, carry it out, and move on. The emulated chip is a 386
running in real mode, the mode in which DOS programs run. An x87 floating-point
unit is attached.

## Registers

Registers are the processor's own storage. The general registers are 32 bits
wide, and older, smaller names refer to parts of the same register:

```
 31              16 15       8 7        0
┌──────────────────┬──────────┬──────────┐
│                  │    AH    │    AL    │   EAX = all 32 bits
└──────────────────┴──────────┴──────────┘   AX  = the low 16 bits
                   └──────── AX ─────────┘
```

Writing `AL` changes the bottom byte of `EAX` and leaves the rest alone.
`EAX`, `EBX`, `ECX` and `EDX` have byte halves. `ESI`, `EDI`, `EBP` and `ESP`
have only a 16-bit form (`SI`, `DI`, `BP`, `SP`).

| Register | Usual job |
|---|---|
| `AX` | arithmetic, results, service numbers |
| `BX` | base address |
| `CX` | loop and repeat count |
| `DX` | port numbers, high half of multiply and divide |
| `SI`, `DI` | source and destination of string instructions |
| `BP` | reaching into the stack |
| `SP` | top of the stack |
| `CS`, `DS`, `ES`, `SS`, `FS`, `GS` | segments: code, data, extra, stack, two spares ([chapter 3](03-memory.md)) |
| `IP` | offset of the next instruction |

In the code these are plain arrays, `Regs [8]uint32` and `Segs [6]uint16`, in
the order Intel's encoding uses. A register number taken from an instruction
byte is therefore directly an array index.

## Flags

Arithmetic leaves notes about its result in the flags register. Conditional
jumps read them.

```
bit  11  10   9   8   7   6   5   4   3   2   1   0
    ┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
    │OF │DF │IF │TF │SF │ZF │ 0 │AF │ 0 │PF │ 1 │CF │
    └───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘
```

| Flag | Set when |
|---|---|
| `CF` carry | an unsigned result did not fit |
| `ZF` zero | the result was zero |
| `SF` sign | the top bit of the result is set |
| `OF` overflow | a signed result did not fit |
| `PF` parity | the low byte has an even number of 1 bits |
| `AF` adjust | there was a carry out of bit 3 (decimal arithmetic) |
| `DF` direction | string instructions should count down |
| `IF` interrupt | hardware interrupts are allowed |
| `TF` trap | the CPU should stop after every instruction (debuggers) |

Some emulators postpone flag calculation until a flag is read. This one
computes them immediately in [`flags.go`](../../emulator/flags.go), so the
register always holds its real value and `pushf` needs no special case.

## From bytes to action

x86 instructions vary in length. Each is built from optional parts in a fixed
order:

```
┌──────────┬────────┬────────┬───────┬──────────────┬───────────┐
│ prefixes │ opcode │ ModR/M │  SIB  │ displacement │ immediate │
└──────────┴────────┴────────┴───────┴──────────────┴───────────┘
   0 or       1-2      0-1      0-1     0,1,2 or 4    0,1,2 or 4      bytes
   more
```

(A few instructions carry two immediates: `enter`, or a far jump's
offset and segment.)

Here is the pixel write from chapter 1, `mov byte [es:320*100+160], 15`:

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

Multi-byte numbers are stored lowest byte first ("little-endian"), which is
why 7DA0h appears as `A0 7D`.

`execute` in [`decode.go`](../../emulator/decode.go) follows the same order:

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

Prefixes change the meaning of what follows. `66h` switches the operand size
from 16 to 32 bits, and `67h` does the same for addresses. That is how
real-mode code gets to use `EAX` at all.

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

`push` lowers `SP` and stores a value there. `pop` reads it back and raises
`SP`. The stack therefore grows *down* in memory. `call` pushes the address to
come back to, and `ret` pops it into `IP`:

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

Some instructions cannot complete: dividing by zero, an opcode that does not
exist, or a word that straddles the end of a segment. The CPU then raises an
**exception**, which is an interrupt that it sends to itself.

| Vector | Name | Cause |
|---|---|---|
| 0 | `#DE` | divide by zero, or the quotient does not fit |
| 5 | `#BR` | `bound` check failed |
| 6 | `#UD` | invalid opcode |
| 12 | `#SS` | stack access beyond the 64 KB limit |
| 13 | `#GP` | other access beyond the 64 KB limit |

An exception must look as if the instruction never started, even if it had
already changed a register. The emulator handles this with Go's panic and
recover:

```mermaid
flowchart LR
    A["Snapshot<br/>registers"] --> B["Execute"]
    B -->|success| C["Next instruction"]
    B -->|"raise(vec) panics"| D["Recover:<br/>restore the snapshot"]
    D --> E["Interrupt(vec):<br/>the program's handler runs"]
```

Such faults belong to the running program, so they never appear as Go errors.
Go errors are reserved for situations the emulator cannot continue from.

## The FPU

The x87 has eight registers arranged as a stack. `fld` pushes a value and
`ST0` always names the top:

```
          fld1            fldpi           faddp
        ┌───────┐       ┌───────┐       ┌───────┐
  ST0 → │  1.0  │ ST0 → │ 3.14… │ ST0 → │ 4.14… │
        └───────┘ ST1 → │  1.0  │       └───────┘
                        └───────┘
```

The real chip works with 80-bit numbers. The emulator keeps `float64` values
and converts when loading and storing the 80-bit format, so the last few digits
can differ from hardware.

## How do we know it is right?

The core is checked against recordings of real chips: millions of
instructions, each with the complete state before and after.
[ACCURACY.md](../ACCURACY.md) has the results and the known differences.

The same code also emulates an 8088. `Model8088` and `Model386` select between
the few behaviours that differ. `asm-emu` itself always builds a 386; the 8088
exists for the test suite.

[← The big picture](README.md) · [Contents](README.md#contents) · [Memory →](03-memory.md)
