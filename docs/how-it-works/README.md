# How the computer works

`asm-emu` is a whole PC in software: a processor, memory, a graphics card, a
sound card, a keyboard, timers, a BIOS and enough DOS to run a `.COM` file.
This guide explains how that computer works, and how the emulator builds it.
It is meant for two readers:

- **You write assembly** and want to know what happens behind `int 10h`,
  `out dx, al` or `hlt`.
- **You work on the emulator** and want to know which file does what, and why.

Each chapter explains the hardware first, then the Go code behind it.
To learn to *program* the machine, start with the [tutorial](../tutorial).
For lists of supported instructions, services and ports, see the
[manual](../../MANUAL.md).

## Contents

| Chapter | Covers |
|---|---|
| **1. The big picture** (this page) | the parts, the main loop, one program from source to screen |
| **[2. The CPU](02-cpu.md)** | registers, flags, instruction decoding, faults, the FPU |
| **[3. Memory](03-memory.md)** | segments, the memory map, the program's segment, A20 |
| **[4. Ports, interrupts and time](04-interrupts-and-time.md)** | the I/O bus, PIC, PIT, keyboard, the virtual clock |
| **[5. Video](05-video.md)** | text mode, mode 13h, planes, the palette, retrace |
| **[6. Sound](06-sound.md)** | the PC speaker, AdLib FM, the mixer |
| **[7. BIOS and DOS](07-bios-and-dos.md)** | ROM stubs, the trap into Go, blocking calls, files |
| **[8. The assembler](08-assembler.md)** | from NASM source to bytes |

Numbers ending in `h` are hexadecimal, as in NASM: `10h` is 16.

## The parts

A PC is a processor connected to two separate address spaces. **Memory** holds
code, data and the screen. **Ports** are numbered doorways to devices, reached
only with `in` and `out`. Devices get the processor's attention the other way,
through **interrupts**.

```mermaid
flowchart LR
    CPU["CPU<br/>386 real mode + x87"]

    subgraph MEM["Memory space (1 MB + HMA)"]
        RAM["RAM<br/>640 KB for programs"]
        VMEM["Video window<br/>A0000-BFFFF"]
        ROM["BIOS ROM<br/>F0000-FFFFF"]
    end

    subgraph IO["Port space"]
        PIC["PIC<br/>interrupts"]
        PIT["PIT<br/>timer"]
        KBD["8042<br/>keyboard"]
        CMOS["CMOS<br/>clock"]
        OPL["OPL2<br/>AdLib"]
        VGA["VGA<br/>graphics"]
    end

    SPK["PC speaker"]

    CPU <-->|"mov, push, stosb"| MEM
    CPU <-->|"in, out"| IO
    PIT -->|IRQ 0| PIC
    KBD -->|IRQ 1| PIC
    PIC -->|interrupt| CPU
    VMEM <--> VGA
    PIT -->|channel 2| SPK
```

The VGA sits in both spaces: pixels are written through memory, while its
settings (palette, scroll position, write modes) are changed through ports.

In the code, each part is a Go type, and `machine.New` in
[`machine/machine.go`](../../machine/machine.go) does the wiring:

| Part | Code |
|---|---|
| CPU and memory | [`emulator/`](../../emulator) |
| Devices | [`emulator/io/`](../../emulator/io) |
| BIOS | [`emulator/bios/`](../../emulator/bios) |
| DOS | [`emulator/dos/`](../../emulator/dos) |
| Assembler | [`assembler/`](../../assembler) |
| `.COM` loader | [`loader/`](../../loader) |
| Window, keyboard input, audio output, GIF | [`graphics/`](../../graphics) |

The core does not depend on the window. A headless run uses the same machine
with nothing attached to it.

## The heartbeat

Everything happens inside one loop. The CPU executes one instruction, and the
cost of that instruction in cycles is handed to every device so that it can
move forward by the same amount of time.

```mermaid
flowchart TD
    A["Execute one instruction"] --> B["Add its cost to CPU.Cycles"]
    B --> C["Advance devices by that cost:<br/>PIT, keyboard, VGA, OPL2, mixer"]
    C --> D{"Interrupt pending<br/>and allowed?"}
    D -->|no| A
    D -->|yes| E["Save FLAGS, CS, IP<br/>jump to the handler"]
    E --> A
```

No device looks at the host's clock to decide what to do next. The timer tick,
the screen's refresh and every audio sample are derived from `CPU.Cycles`.
Real time only matters at the edge, where the run loop sleeps so that 40
million virtual cycles take one second.
[Chapter 4](04-interrupts-and-time.md#the-virtual-clock) goes into this.

## One program, end to end

This program puts a white dot in the middle of the screen, waits for a key, and
exits:

```nasm
org 100h
    mov ax, 13h
    int 10h                         ; 320x200, 256 colours
    push 0A000h
    pop es
    mov byte [es:320*100+160], 15   ; the dot
    xor ah, ah
    int 16h                         ; wait for a key
    mov ax, 4C00h
    int 21h                         ; exit
```

Running `asm-emu run dot.asm` sets off this chain:

```mermaid
sequenceDiagram
    participant H as Host (main.go)
    participant A as Assembler
    participant C as CPU
    participant B as BIOS / DOS
    participant V as VGA
    participant W as Window

    H->>A: source text
    A-->>H: 24 bytes of machine code
    H->>C: load at 0800:0100, set registers
    C->>B: int 10h, AX=0013h
    B->>V: set mode 13h
    C->>V: write 15 to A000:7DA0
    Note over V: at the next vertical retrace
    V-->>W: finished 320x200 frame
    C->>B: int 16h (no key yet)
    Note over C,B: CPU halts between interrupts
    W->>C: key press arrives as IRQ 1
    B-->>C: key in AX
    C->>B: int 21h, AX=4C00h
    B->>H: exit code 0
```

The assembler's listing (`asm-emu asm dot.asm -o dot.com -l dot.lst`) shows the
bytes that the CPU actually runs. Nothing else is passed along; the emulator
would run the same bytes from a 1990s floppy just as well.

```
00100  B8 13 00                    mov ax,13h
00103  CD 10                       int 10h
00105  68 00 A0                    push 0A000h
00108  07                          pop es
00109  26 C6 06 A0 7D 0F           mov byte [es:320*100+160],15
0010F  30 E4                       xor ah,ah
00111  CD 16                       int 16h
00113  B8 00 4C                    mov ax,4C00h
00116  CD 21                       int 21h
```

The next chapters follow that program inwards, starting with
[the CPU](02-cpu.md).
