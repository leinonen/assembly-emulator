# 3. Memory

[← The CPU](02-cpu.md) · [Contents](README.md#contents) · [Ports, interrupts and time →](04-interrupts-and-time.md)

## Segments and offsets

A 16-bit register can count to 65,535, but the machine has one megabyte of
memory. Thus, real mode uses two numbers for each address, written as
`segment:offset`:

```
   physical address = segment × 16 + offset

        A000 : 7DA0

        A 0 0 0 _        segment, shifted one hex digit left
      +   7 D A 0        offset
      ───────────
        A 7 D A 0        physical address
```

The segment gives the start of a 64 KB window, in steps of 16 bytes. The offset
gives a byte in that window. Windows overlap, and thus one byte has many names.
For example, `A000:7DA0` and `A7DA:0000` are the same location.

The type of access selects the segment register:

| Access | Segment |
|---|---|
| instruction fetch | `CS` |
| `push`, `pop`, `call`, and addresses that use `BP` as the base | `SS` |
| destination of `stosb`, `movsb` and other string instructions | `ES` |
| all other accesses | `DS` |

An override such as `[es:di]` adds a prefix byte that selects a different
segment. String destinations always use `ES`.

A word at offset `FFFFh` crosses the end of the window. The 386 raises an
exception for this access. The older 8088 wraps to offset 0. `rd16` and the
related functions in [`cpu.go`](../../emulator/cpu.go) contain both behaviors.

## The memory map

```
 physical
 10FFEF ┌───────────────────────────────┐
        │ HMA (reachable with A20 on)   │  FFFF:0010 and up
 100000 ├───────────────────────────────┤
        │ BIOS ROM                      │  F000:0000   writes ignored
  F0000 ├───────────────────────────────┤
        │ unused (reads as plain RAM)   │
  C0000 ├───────────────────────────────┤
        │ colour text and CGA           │  B800:0000 ┐
  B8000 ├───────────────────────────────┤            │ handled by
        │ mono text                     │  B000:0000 │ the VGA, not
  B0000 ├───────────────────────────────┤            │ by RAM
        │ VGA graphics                  │  A000:0000 ┘
  A0000 ├───────────────────────────────┤
        │ not given to programs (1 KB)  │
  9FC00 ├───────────────────────────────┤
        │                               │
        │ free memory for the program   │
        │                               │
  18000 ├───────────────────────────────┤
        │ the program's own 64 KB       │  0800:0000
  08000 ├───────────────────────────────┤
        │ low memory, unused            │
  00500 ├───────────────────────────────┤
        │ BIOS data area                │  0040:0000
  00400 ├───────────────────────────────┤
        │ interrupt vector table        │  0000:0000
  00000 └───────────────────────────────┘
```

At the start, a `.COM` program owns all memory up to `9FC0:0000`, not only its
first 64 KB. To allocate more memory with `int 21h/48h`, the program must first
make its block smaller with `int 21h/4Ah`. DOS has the same rule.

Each access goes through [`memory.go`](../../emulator/memory.go). This code finds
the correct destination for the address:

```mermaid
flowchart TD
    A["Physical address"] --> B["Apply A20"]
    B --> C{"A0000-BFFFF?"}
    C -->|yes| D["VGA.Read / VGA.Write<br/>(chapter 5)"]
    C -->|no| E{"Write to<br/>F0000-FFFFF?"}
    E -->|yes| F["Ignore: it is ROM"]
    E -->|no| G["Plain RAM array"]
```

## Two tables at the bottom

**The interrupt vector table** has 256 entries of 4 bytes. Entry *n* is at
address *n* × 4. It contains the offset and then the segment of the handler for
interrupt *n*. To intercept an interrupt, a program changes only this entry.

**The BIOS data area** contains the status data of the BIOS. Programs frequently
read it directly:

| Address | Contents |
|---|---|
| `0040:0017` | shift, ctrl, alt and lock state |
| `0040:001A`, `001C` | head and tail of the keyboard buffer |
| `0040:001E` | the keyboard buffer: 16 words |
| `0040:0049` | current video mode |
| `0040:0050` | cursor position for each of 8 pages |
| `0040:006C` | timer ticks since midnight (32 bits) |

## The program's segment

DOS puts a `.COM` file at offset `100h` of a segment. It sets `CS`, `DS`, `ES`
and `SS` to that segment. Code, data and stack share the same 64 KB:

```
 0800:FFFE  ┌──────────────────────┐ ← SP starts here, holding 0000
            │ stack, grows down  ↓ │
            │                      │
            │                      │
            │ uninitialised data   │   (resb, resw)
            ├──────────────────────┤
            │ the .COM file:       │
            │ code and data        │
 0800:0100  ├──────────────────────┤ ← IP starts here
            │ command line text    │
 0800:0080  ├──────────────────────┤   its length, then the text
            │ PSP: DOS housekeeping│
 0800:0000  └──────────────────────┘ ← the bytes CD 20: int 20h
```

This layout has two results:

- **`org 100h`** tells the assembler the load address of the file. Labels then
  get the correct offsets.
- **A simple `ret` stops the program.** It pops the initial `0000` from the
  stack, jumps to offset 0 and executes the `int 20h` at that address.

The [`loader`](../../loader/com.go) copies the file and sets the registers.
`BuildPSP` in [`dos.go`](../../emulator/dos/dos.go) fills the first 256 bytes.
These bytes are the *program segment prefix* (PSP).

An `.EXE` file can have many segments. Its header, which starts with the letters
`MZ`, gives the initial `CS:IP` and `SS:SP`. The file also has a list of the
segment values in the code. The loader in [`exe.go`](../../loader/exe.go) puts the
program after the PSP and adds the load segment to each of these values. At the
start, `DS` and `ES` point to the PSP.

## A20

The highest `segment:offset` is `FFFF:FFFF`, or 10FFEFh. This is a small
quantity more than one megabyte. The first PC had 20 address lines, and such
addresses wrapped to zero. Later machines have more address lines. They have a
switch, the **A20 gate**, that selects one of two behaviors. The address wraps,
or it reaches the added memory (the *high memory area*).

In this emulator, A20 is on at the start, as with `HIMEM.SYS`. A program can
change it through port `92h`, the keyboard controller or `int 15h/24h`.

[← The CPU](02-cpu.md) · [Contents](README.md#contents) · [Ports, interrupts and time →](04-interrupts-and-time.md)
