# From `mov` to demoscene

This is a practical guide to x86 assembly for `asm-emu`. The first program prints
one line of text. The last programs show a plasma, a fire, copper bars, a
starfield and a sine scroller, and play an AdLib tune. DOS intros of the 1990s
used these parts.

Each numbered listing is a complete program. To learn assembly, do these steps
for each listing:

1. Save the listing and run it.
2. Change a number.
3. Run the program again and examine the result.

## Contents

| | |
|---|---|
| **[Part 1 — The basics](01-basics.md)** | [1. Hello, DOS](01-basics.md#1-hello-dos) · [2. Registers, flags and loops](01-basics.md#2-registers-flags-and-loops) · [3. Memory, the stack and procedures](01-basics.md#3-memory-the-stack-and-procedures) · [4. Reading the keyboard](01-basics.md#4-reading-the-keyboard) · [5. Macros and the preprocessor](01-basics.md#5-macros-and-the-preprocessor) |
| **[Part 2 — Pixels](02-pixels.md)** | [6. Mode 13h and your first pixel](02-pixels.md#6-mode-13h-and-your-first-pixel) · [7. The palette](02-pixels.md#7-the-palette) · [8. The frame loop: back buffer and vsync](02-pixels.md#8-the-frame-loop-back-buffer-and-vsync) · [9. Lookup tables and the sine table](02-pixels.md#9-lookup-tables-and-the-sine-table) · [10. Fixed-point maths](02-pixels.md#10-fixed-point-maths) |
| **[Part 3 — Effects](03-effects.md)** | [11. Plasma](03-effects.md#11-plasma) · [12. Fire](03-effects.md#12-fire) · [13. Copper bars](03-effects.md#13-copper-bars) · [14. Starfield](03-effects.md#14-starfield) · [15. A sine scroller](03-effects.md#15-a-sine-scroller) |
| **[Part 4 — Sound](04-sound.md)** | [16. The PC speaker](04-sound.md#16-the-pc-speaker) · [17. AdLib (OPL2) FM](04-sound.md#17-adlib-opl2-fm) |
| **[Part 5 — Making a demo](05-demo.md)** | [18. Structure and a timeline](05-demo.md#18-structure-and-a-timeline) · [19. Going faster](05-demo.md#19-going-faster) · [20. Size coding](05-demo.md#20-size-coding) |
| **[How a cracktro works](07-cracktro.md)** | flow charts of a complete intro: [one frame](07-cracktro.md#one-frame) · [copper bars](07-cracktro.md#copper-bars) · [stars](07-cracktro.md#stars) · [typewriter](07-cracktro.md#the-typewriter) · [scroller](07-cracktro.md#the-sine-scroller) · [music](07-cracktro.md#the-music-player) |
| **[Debugging and reference](06-reference.md)** | [Debugging](06-reference.md#debugging) · [Cheat sheet](06-reference.md#cheat-sheet) |

## Getting set up

Build the emulator one time:

```
go build -o asm-emu .
```

Then, use this command for each listing in this guide:

```
./asm-emu run lesson01.asm
```

`run` assembles the source in memory and starts it as a DOS `.COM` program. These
flags are useful while you learn:

| Flag | Function |
|------|--------------|
| `-headless` | Runs without a window. Console output goes to your terminal. |
| `-stats` | Prints the instruction count, the cycle count and the final `CS:IP`. |
| `-max-insns N` | Stops after N instructions. This stops infinite loops. |
| `-screenshot out.png` | Writes the final screen to a PNG file. |
| `-gif out.gif -gif-frames 150` | Records an animated GIF file (deterministic). |
| `-speed 8` | Runs at 8 MHz, not at the default 40 MHz. This is almost the speed of a 286. |

Push **F12** to close the window. Your program receives all other keys, and this
includes ESC. The graphics programs in this guide stop when you push ESC.

You can also assemble to a real `.COM` file. The optional listing file shows the
bytes for each source line:

```
./asm-emu asm lesson01.asm -o lesson01.com -l lesson01.lst
```

The syntax is the NASM syntax. Thus, you can use the same source with real NASM
and on real DOS machines. [MANUAL.md](../../MANUAL.md) is the reference for the
assembler, the instruction set, the BIOS/DOS calls and the I/O ports.

---

[Part 1 — The basics →](01-basics.md)
