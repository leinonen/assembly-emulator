# How the computer works

`asm-emu` is a full PC in software. It has a processor, memory, a graphics card,
a sound card, a keyboard, timers and a BIOS. It also has sufficient DOS
functions to run a `.COM` file. This guide explains how that computer operates
and how the emulator implements it. The guide has two types of reader:

- **You write assembly.** You want to know what occurs behind `int 10h`,
  `out dx, al` or `hlt`.
- **You work on the emulator.** You want to know the function of each file, and
  the reason for it.

Each chapter explains the hardware first and the Go code second. To learn how to
*program* the machine, start with the [tutorial](../tutorial). For lists of
instructions, services and ports, refer to the [manual](../../MANUAL.md).

## Contents

| Chapter | Contents |
|---|---|
| **1. The big picture** (this page) | the parts, the main loop, one program from source to screen |
| **[2. The CPU](02-cpu.md)** | registers, flags, instruction decoding, faults, the FPU |
| **[3. Memory](03-memory.md)** | segments, the memory map, the segment of the program, A20 |
| **[4. Ports, interrupts and time](04-interrupts-and-time.md)** | the I/O bus, PIC, PIT, keyboard, the virtual clock |
| **[5. Video](05-video.md)** | text mode, mode 13h, planes, the palette, retrace |
| **[6. Sound](06-sound.md)** | the PC speaker, AdLib FM, the mixer |
| **[7. BIOS and DOS](07-bios-and-dos.md)** | ROM stubs, the trap into Go, services that wait, files |
| **[8. The assembler](08-assembler.md)** | from NASM source to bytes |

Numbers that end in `h` are hexadecimal, as in NASM. For example, `10h` is 16.

## The parts

The processor of a PC connects to two address spaces. **Memory** contains code,
data and the screen. **Ports** are numbered connections to devices. Only `in`
and `out` can access them. A device uses an **interrupt** to get the attention
of the processor.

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

The VGA is in both spaces. A program writes pixels through memory. It changes
the settings (palette, scroll position, write modes) through ports.

In the code, each part is a Go type. `machine.New` in
[`machine/machine.go`](../../machine/machine.go) connects the parts:

| Part | Code |
|---|---|
| CPU and memory | [`emulator/`](../../emulator) |
| Devices | [`emulator/io/`](../../emulator/io) |
| BIOS | [`emulator/bios/`](../../emulator/bios) |
| DOS | [`emulator/dos/`](../../emulator/dos) |
| Assembler | [`assembler/`](../../assembler) |
| `.COM` and `.EXE` loader | [`loader/`](../../loader) |
| Window, keyboard input, audio output, GIF | [`graphics/`](../../graphics) |

The core does not use the window. A headless run uses the same machine, but no
window is attached.

## The heartbeat

One loop controls the full machine. The CPU executes one instruction. Then, each
device receives the cost of that instruction in cycles and moves forward by the
same quantity of time.

```mermaid
flowchart TD
    A["Execute one instruction"] --> B["Add its cost to CPU.Cycles"]
    B --> C["Advance devices by that cost:<br/>PIT, keyboard, VGA, OPL2, mixer"]
    C --> D{"Interrupt pending<br/>and allowed?"}
    D -->|no| A
    D -->|yes| E["Save FLAGS, CS, IP<br/>jump to the handler"]
    E --> A
```

No device uses the clock of the host to make decisions. The timer tick, the
screen refresh and all audio samples come from `CPU.Cycles`. Only the run loop
uses real time. It sleeps so that 40 million virtual cycles take one second. For
more data, refer to [chapter 4](04-interrupts-and-time.md#the-virtual-clock).

## One program, end to end

This program puts a white dot in the middle of the screen, waits for a key and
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

The command `asm-emu run dot.asm` starts this sequence:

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

The listing from the assembler (`asm-emu asm dot.asm -o dot.com -l dot.lst`)
shows the bytes that the CPU executes. The emulator receives only these bytes.
It would run the same bytes from a floppy disk of the 1990s.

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

The next chapters examine that program in more detail. The first is
[the CPU](02-cpu.md).
