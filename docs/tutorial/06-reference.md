# Debugging and reference

## Debugging

The emulator has no debugger. Use these tools:

| Symptom | Solution |
|---------|-----|
| The program hangs and shows nothing. | Use `-max-insns 5000000 -stats`. The final `CS:IP` shows the location of the loop. |
| The screen is black. | Use `-screenshot out.png`. Examine `ES`. Make sure that the palette is not all zeros. |
| The program runs and then crashes. | A fault goes through the IVT, as on real hardware: divide error (INT 0), invalid opcode (INT 6), segment limit (INT 13). |
| The output is *almost* correct. | Use `-gif out.gif -gif-frames 60` and examine each frame. |
| The assembled code is possibly not correct. | Use `asm ... -l out.lst`. It shows the bytes for each line. |

These errors are common:

- **No `cld`.** When `DF` is 1, `stosb` moves backward through memory and draws
  the screen in reverse.
- **`DS` and `ES` are confused.** `stosb` writes to `ES:DI`, and `lodsb` reads
  from `DS:SI`. An ordinary `[label]` uses `DS`. If your palette buffer appears on
  the screen, `ES` still points to video memory.
- **Signed and unsigned jumps are confused.** After `cmp ax, 200`, `jl` and `jb`
  are different tests. Use unsigned jumps for coordinates. Use signed jumps for
  values that can be negative.
- **`loop` with `CX = 0`.** The loop runs 65536 times, not zero times.
- **`DX` is not clear before `div`.** Also, use `cwd` or `cbw` before `idiv`. An
  old value in `DX` causes a divide error or an incorrect quotient.
- **A byte counter where a word is necessary.** `loop` uses all of `CX`. If you set
  only `CL`, make sure that `CH` is 0. After `mov cx, 320`, a test of only `cl`
  is incorrect.
- **An access crosses a 64 KB segment boundary.** Offsets wrap in a segment. A
  segment such as `7000h` has exactly 64 KB. Thus, `[di+640]` at its end wraps to
  the start.
- **DAC writes while the beam draws.** Change the palette during the vertical
  blank. If you do not, real hardware shows tearing across the picture.
- **No operand size.** `mov [bx], 1` is ambiguous. Write `mov byte [bx], 1`.

## Cheat sheet

**Program skeleton**

```nasm
org 100h
bits 16
start:
    mov ax, 0013h
    int 10h
    ; ... your code ...
    mov ax, 0003h
    int 10h
    mov ax, 4C00h
    int 21h
```

**The calls used in this guide**

| Call | Registers | Function |
|------|-----------|------|
| `int 10h` | `AX=0013h` | 320×200×256 graphics |
| `int 10h` | `AX=0003h` | 80×25 text |
| `int 10h` | `AH=0Ch`, `AL`=color, `CX`=x, `DX`=y | draw a pixel (easy but slow) |
| `int 16h` | `AH=00h` | wait for a key → `AL` ASCII, `AH` scancode |
| `int 16h` | `AH=01h` | look for a key: `ZF=1` if there is no key |
| `int 15h` | `AH=86h`, `CX:DX`=µs | wait |
| `int 1Ah` | `AH=00h` | tick count in `CX:DX` (18.2 Hz) |
| `int 21h` | `AH=02h`, `DL` | print a character |
| `int 21h` | `AH=09h`, `DX` | print a string that ends with `$` |
| `int 21h` | `AH=4Ch`, `AL`=code | exit |

**Ports**

| Port | Use |
|------|-----|
| `3C8h` / `3C9h` | DAC index / RGB data (6-bit values) |
| `3DAh` | bit 3 = vertical retrace, bit 0 = blanking |
| `40h`-`43h` | PIT. For the speaker, write `0B6h` to `43h` and then the divisor to `42h`. |
| `61h` | bits 0-1 control the speaker |
| `388h` / `389h` | AdLib OPL2 register index / data |

**Mode 13h arithmetic**

```nasm
offset = y * 320 + x        ; = (y << 8) + (y << 6) + x
segment A000h, 64000 bytes, one byte per pixel, colour = DAC index
```

**Where to go next**

- [MANUAL.md](../../MANUAL.md) gives the full instruction set, all BIOS and DOS
  calls and all emulated ports.
- [examples/](../../examples) contains plasma, fire, tunnel, rotozoom, cube,
  starfield, mandelbrot, sine scroller and a full cracktro. Use `asm-emu run` to
  run them.
- `asm-emu asm file.asm -l file.lst` shows the bytes for your source.
- `docs/ACCURACY.md` and the `tests/` directory show how data from real hardware
  validates the emulator.

---

[← How a cracktro works](07-cracktro.md) · [Contents](README.md)
