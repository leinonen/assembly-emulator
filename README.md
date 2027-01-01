# asm-emu — a DOS PC emulator with a built-in assembler

`asm-emu` runs real DOS `.COM` and `.EXE` programs and assembly sources in NASM syntax.
It emulates a 386-class PC with VGA graphics. The emulator is written in Go.

- **Accurate CPU**: The CPU executes real x86 machine code, from the 8086 to
  386 real mode. It also has the x87 FPU. The
  [SingleStepTests](https://github.com/SingleStepTests) suites from real
  hardware validate each instruction. All of the 8088 suite passes, and 933 of
  the 941 files of the 80386 suite pass. Refer to
  [docs/ACCURACY.md](docs/ACCURACY.md).
- **PC hardware**: The machine has a PIT timer, a PIC, a keyboard controller, a
  CMOS clock and a register-level VGA. The VGA has these functions:
  - text modes, CGA modes, EGA/VGA planar modes and mode 13h
  - unchained "Mode X"
  - the DAC palette, with palette changes on each scanline (raster bars)
  - text fonts that a program can load
  - real vertical and horizontal retrace timing on port `3DAh`.
- **Sound**: The machine has an AdLib-compatible OPL2 (Yamaha YM3812) FM
  synthesizer on ports `388h`/`389h`. It also has the PC speaker (PIT channel 2
  and port `61h`), which can play samples through the pulse width. The mixer sends 48 kHz audio to the window or to a `-wav`
  file.
- **BIOS and DOS**: The BIOS supplies INT 10h/11h/12h/13h/15h/16h/1Ah services
  and a BIOS data area. Programs can hook the interrupt vector table (timer,
  keyboard, INT 1Ch). DOS supplies the common INT 21h calls for the console,
  files, memory, time, vectors and program exit. Each program gets a correct
  PSP, `CS=DS=ES=SS` and `org 100h`.
- **NASM-compatible assembler**: The assembler accepts macros, conditionals,
  `%include`, `times`, `$`/`$$` and local labels. It accepts all 16-bit and
  32-bit address forms, and all integer and x87 instructions. Its output for
  [fire-asm](https://github.com/runawaydevil/fire-asm) and the
  [Memories](https://github.com/cesarmiquel/memories-256b-msdos-intro) intro is
  byte-identical to the output of NASM.
- **Front end**: An [Ebiten](https://ebitengine.org) window accepts keyboard
  input. The emulator can also run without a window, write PNG screenshots and
  record deterministic GIF files.

## Build

```
go build -o asm-emu .
```

On Linux, the window and the audio need C headers. On Debian or Ubuntu, install
these packages:

```
sudo apt install gcc pkg-config libasound2-dev libgl1-mesa-dev libx11-dev \
    libxcursor-dev libxi-dev libxinerama-dev libxrandr-dev libxxf86vm-dev
```

## Run

```
asm-emu run examples/plasma.asm          # assemble and run a source file
asm-emu run FIRE.COM                     # run a DOS .COM or .EXE binary
asm-emu asm examples/fire.asm -o fire.com [-l fire.lst]   # assemble only
```

These are useful `run` flags:

| Flag | Meaning |
|------|---------|
| `-speed 40` | Sets the virtual CPU speed in MHz. The default is 40. `-speed unlimited` runs as fast as possible. |
| `-headless` | Runs without a window. Console output goes to stdout. |
| `-max-insns N` | Stops after N instructions. |
| `-screenshot out.png` | Writes the final screen to a PNG file. |
| `-gif out.gif -gif-frames 150` | Records the display to an animated GIF file. The result is deterministic, and there is no window. |
| `-wav out.wav` | Writes the audio output (mono, 16-bit, 48 kHz) to a WAV file. You can use it with `-headless` and with `-gif`. |
| `-stats` | Prints the instruction count, the cycle count and the final CS:IP. |

Push **F12** to close the window. The program receives all other keys as PC
scancodes, and this includes ESC. When a program exits through `int 21h`/`4Ch`,
its last frame stays on the screen until you push a key.

A program can open files only in the directory that contains the program. The
emulator ignores drive letters and refuses `..`.

## Writing programs

Sources use NASM syntax. The assembler makes flat `.COM` binaries from them:

```nasm
org 100h
    mov ax, 13h
    int 10h
    push 0A000h
    pop es
    xor di, di
    mov cx, 64000
    xor al, al
.fill:
    stosb
    inc al
    loop .fill
    xor ah, ah
    int 16h          ; wait for a key
    mov ax, 4C00h
    int 21h
```

If assembly is new to you, start with [docs/tutorial](docs/tutorial). This guide
has six parts. It starts with "hello world". It ends with plasma, fire, copper
bars, a starfield, a sine scroller, AdLib music and a small demo with a
timeline. Each numbered listing is a complete program that you can run.

To learn how the emulated computer operates, read
[docs/how-it-works](docs/how-it-works). It uses diagrams to explain the CPU,
memory, interrupts, video, sound, BIOS/DOS and the assembler.

For reference data, read [MANUAL.md](MANUAL.md). It gives the assembler syntax,
the instruction set, the BIOS/DOS services and the I/O ports.

## Examples

The `examples/` directory contains demos. Most of them use mode 13h. To run a
demo, use `asm-emu run examples/<name>.asm`. Push ESC to stop it.

| | |
|---|---|
| **[plasma](examples/plasma.asm)** — plasma from a sine table<br>![plasma](examples/gifs/plasma.gif) | **[fire](examples/fire.asm)** — demoscene fire, DAC palette through 3C8h/3C9h<br>![fire](examples/gifs/fire.gif) |
| **[tunnel](examples/tunnel.asm)** — angle and depth tables from the x87 (FPATAN, FSQRT)<br>![tunnel](examples/gifs/tunnel.gif) | **[rotozoom](examples/rotozoom.asm)** — a texture that turns and zooms in 8.8 fixed point<br>![rotozoom](examples/gifs/rotozoom.gif) |
| **[cube](examples/cube.asm)** — a 3D wireframe cube that turns<br>![cube](examples/gifs/cube.gif) | **[starfield](examples/starfield.asm)** — perspective starfield<br>![starfield](examples/gifs/starfield.gif) |
| **[sine_scroller](examples/sine_scroller.asm)** — text on a sine wave in the BIOS font<br>![sine_scroller](examples/gifs/sine_scroller.gif) | **[bouncing-line](examples/bouncing-line.asm)** — Bresenham line, double buffer and VSync<br>![bouncing-line](examples/gifs/bouncing-line.gif) |
| **[spiky_twister](examples/spiky_twister.asm)** — a column with spikes that turns and sways, with light for each pixel from a table of surface normals<br>![spiky_twister](examples/gifs/spiky_twister.gif) | **[cracktro](examples/cracktro.asm)** — crack intro with DAC copper bars, a starfield, typewriter pages, a sine scroller and a three-channel AdLib (OPL2) tune<br>![cracktro](examples/gifs/cracktro.gif) |
| **[uwloader](examples/uwloader.asm)** — port of the Underworld BBS loader (1994) by Air Richter, moon by Pinball Wizard, with flames, stars and text that folds<br>![uwloader](examples/gifs/uwloader.gif) | **[dynasty](examples/dynasty.asm)** — port of a Dynasty intro (1996) by Hetero and LKCC, with music by Jozz on the PC speaker<br>![dynasty](examples/gifs/dynasty.gif) |

These examples have no GIF:

- `mandelbrot` (x87, FCOMP/FSTSW/SAHF)
- `fpu_plasma` (a table from FSIN)
- `noise`, `gradient` and `cp437_13h`
- some small tests for colors and pixels.

### An original DOS intro

The emulator also runs **SQUID1**, a BBS intro by cld and The Doctor from 1994.
The program has only 1899 bytes. It shows raster bars, a large scroller with its
own font, and AdLib music.

![SQUID1 in the emulator](docs/images/squid1.png)

This repository does not contain the program or its source. You must download
them from the original URL:

1. Download [sqd1_src.zip](https://files.scene.org/view/mirrors/hornet/code/demosrc/bbsintro/sqd1_src.zip)
   from scene.org.
2. Extract `SQUID1.COM` from the archive.
3. Run the program:

```
asm-emu run SQUID1.COM
```

Push ESC to stop the intro. The archive also contains the source, but the source
uses TASM syntax. The assembler does not accept it.

The file [examples/uwloader.asm](examples/uwloader.asm) is a port of the
**Underworld BBS loader** from 1994. It shows flames, stars, a moon and text that
folds. The original source uses TASM syntax and is in
[uwloader.zip](https://files.scene.org/view/mirrors/hornet/code/demosrc/bbsintro/uwloader.zip).

Air Richter of HaRDCoDE wrote the original code, and Pinball Wizard drew the moon.
All rights to the original work stay with them. The original archive does not
contain a license.

The file [examples/dynasty.asm](examples/dynasty.asm) is a port of an intro of the
group **Dynasty** from 1996. It shows stars with a shadow in the EGA mode 0Dh. A
ProTracker module plays through the PC speaker. Hetero and LKCC wrote the code,
and Jozz of TRSI wrote the music. All rights to the original work stay with them.

There is no source for this intro. The port comes from a disassembly of the
original file `HT-DNS1.EXE`, which is in
[siedler_2_cracktro.zip](https://files.scene.org/view/demos/compilations/lost_found_and_more/cracktro/siedler_2_cracktro.zip)
on scene.org. Two protection layers pack that file, and it unpacks
correctly in the emulator. The port shows the same picture in each frame.

## Testing

```
go test ./...                          # unit tests, examples, corpus (fast sample of SingleStepTests)
SINGLESTEP_FULL=1 go test ./tests/singlestep   # the complete CPU suites (~10 min)
```

The CPU suites and the corpus of real programs are optional test data. Put them
in `~/.cache/asm-emu/`. For the exact locations, refer to
[docs/ACCURACY.md](docs/ACCURACY.md) and `tests/corpus_test.go`.

## Limitations

- The CPU has real mode only. There is no protected mode.
- There is no EMS or XMS memory, but the HMA is available.
- There is no Sound Blaster digital audio. The sound sources are the OPL2 and
  the speaker.
- There is no mouse.
- The assembler does not accept MASM or TASM syntax.
- The time source is a simple virtual clock. It is not cycle-accurate.

## License

This project uses the [MIT License](LICENSE). The license does not apply to these
files, because they contain the work of other authors:

| File | Authors |
|------|---------|
| `examples/uwloader.asm`, `examples/gifs/uwloader.gif` | Air Richter (code) and Pinball Wizard (moon) |
| `examples/dynasty.asm`, `examples/dynasty/`, `examples/gifs/dynasty.gif` | Hetero and LKCC (code), Jozz (music) |
| `docs/images/squid1.png` | cld and The Doctor (the SQUID1 intro) |

The 8x8 font in `font/cp437font8x8.go` is in the public domain. It comes from the
`fntcol16` collection by Joseph Gil.
