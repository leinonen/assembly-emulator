# 8. The assembler

[← BIOS and DOS](07-bios-and-dos.md) · [Contents](README.md#contents)

The assembler turns NASM source into the bytes the CPU runs. It is separate
from the emulator: its only product is a `.COM` image, the same as a file from
disk would be.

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
| Splitting lines into tokens | [`lexer.go`](../../assembler/lexer.go) |
| Macros, conditions, includes | [`preprocessor.go`](../../assembler/preprocessor.go) |
| Labels, directives and data | [`parser.go`](../../assembler/parser.go) |
| Registers and memory operands | [`operand.go`](../../assembler/operand.go) |
| Constant expressions | [`expr.go`](../../assembler/expr.go) |
| The instruction table | [`table.go`](../../assembler/table.go) |
| Choosing and writing an encoding | [`encoder.go`](../../assembler/encoder.go) |
| The passes | [`assembler.go`](../../assembler/assembler.go) |

## Finding an encoding

An instruction can often be written in several ways. The table lists the
possible forms of each mnemonic. These are some for `add`:

| Template | Operands | Meaning |
|---|---|---|
| `01 /r` | r/m16, r16 | register into register or memory |
| `03 /r` | r16, r/m16 | register or memory into register |
| `83 /0 ibs` | r/m16, small number | one byte, sign-extended |
| `05 iv` | AX, number | short form for `AX` |
| `81 /0 iv` | r/m16, number | full-size number |

The encoder takes the first form that fits, so the order in the table decides
the result. That order is chosen to give the same bytes as NASM: `add ax, 5`
becomes `83 C0 05`, and `add ax, 500` becomes `05 F4 01`.

A template describes the bytes. `/r` is a ModR/M byte with a register in it,
`/0` is a ModR/M byte whose register field is part of the opcode, and `ibs` and
`iv` are numbers of one byte and of full size.

## Jumps that change size

A jump to a nearby label takes 2 bytes, and a far one needs more. The assembler
cannot know which it needs until it knows where the label is, and that depends
on the sizes of all the jumps in between.

It solves this by repeating. Each pass uses the addresses from the one before:

```mermaid
flowchart TD
    A["Pass: compute every size and address"] --> B{"Did anything change?"}
    B -->|yes| A
    B -->|no| C["Final pass: write the bytes"]
```

Two jumps could keep undoing each other's work this way, one shrinking as the
other grows. So there is one rule: **a jump that has needed the long form keeps
it.** Sizes then settle, usually within a few passes. The assembler reports an
error if 40 are not enough.

## Try it

The listing shows the result of all this, with addresses and bytes next to the
source:

```
asm-emu asm examples/plasma.asm -o plasma.com -l plasma.lst
```

If you have NASM installed, compare its output with ours:

```
nasm -f bin examples/plasma.asm -o reference.com
cmp plasma.com reference.com
```

[← BIOS and DOS](07-bios-and-dos.md) · [Contents](README.md#contents)
