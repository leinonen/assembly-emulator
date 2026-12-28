# 8. The assembler

[← BIOS and DOS](07-bios-and-dos.md) · [Contents](README.md#contents)

The assembler changes NASM source into the bytes that the CPU executes. It is
separate from the emulator. Its only product is a `.COM` image, which is the same
as a file from a disk.

```mermaid
flowchart LR
    SRC["Source text"] --> PP["Preprocessor<br/>macros, %include, %if"]
    PP --> PA["Parser<br/>labels, data, instructions"]
    PA --> SZ["Sizing passes<br/>until nothing moves"]
    SZ --> EN["Final pass<br/>emit bytes"]
    EN --> COM[".COM image"]
    EN -.-> LST["Listing (-l)"]
```

| Stage | File |
|---|---|
| Divide lines into tokens | [`lexer.go`](../../assembler/lexer.go) |
| Macros, conditions, includes | [`preprocessor.go`](../../assembler/preprocessor.go) |
| Labels, directives and data | [`parser.go`](../../assembler/parser.go) |
| Registers and memory operands | [`operand.go`](../../assembler/operand.go) |
| Constant expressions | [`expr.go`](../../assembler/expr.go) |
| The instruction table | [`table.go`](../../assembler/table.go) |
| Select and write an encoding | [`encoder.go`](../../assembler/encoder.go) |
| The passes | [`assembler.go`](../../assembler/assembler.go) |

## Finding an encoding

Frequently, an instruction has more than one possible encoding. The table lists
the possible forms of each mnemonic. These are some forms of `add`:

| Template | Operands | Meaning |
|---|---|---|
| `01 /r` | r/m16, r16 | register into register or memory |
| `03 /r` | r16, r/m16 | register or memory into register |
| `83 /0 ibs` | r/m16, small number | one byte, sign-extended |
| `05 iv` | AX, number | short form for `AX` |
| `81 /0 iv` | r/m16, number | full-size number |

The encoder uses the first form that is correct for the operands. Thus, the order
in the table controls the result. The order gives the same bytes as NASM. For
example, `add ax, 5` becomes `83 C0 05`, and `add ax, 500` becomes `05 F4 01`.

A template describes the bytes:

- `/r` is a ModR/M byte that contains a register.
- `/0` is a ModR/M byte. Its register field is part of the opcode.
- `ibs` is a number of one byte.
- `iv` is a full-size number.

## Jumps that change size

A jump to a near label uses 2 bytes. A jump to a label that is farther away needs
more. The assembler must know the address of the label to select the size. But
that address depends on the sizes of all the jumps before the label.

To solve this problem, the assembler does more than one pass. Each pass uses the
addresses from the previous pass:

```mermaid
flowchart TD
    A["Pass: compute every size and address"] --> B{"Did anything change?"}
    B -->|yes| A
    B -->|no| C["Final pass: write the bytes"]
```

It is possible that one jump becomes shorter while a different jump becomes
longer, again and again. One rule prevents this: **if a jump needs the long form
one time, it keeps the long form.** The sizes then become stable, usually after a
small number of passes. If 40 passes are not sufficient, the assembler reports an
error.

## Try it

The listing shows the addresses and the bytes adjacent to the source:

```
asm-emu asm examples/plasma.asm -o plasma.com -l plasma.lst
```

If NASM is installed, compare its output with the output of `asm-emu`:

```
nasm -f bin examples/plasma.asm -o reference.com
cmp plasma.com reference.com
```

[← BIOS and DOS](07-bios-and-dos.md) · [Contents](README.md#contents)
