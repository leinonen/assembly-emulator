# 3. Memory

[← The CPU](02-cpu.md) · [Contents](README.md#contents) · [Ports, interrupts and time →](04-interrupts-and-time.md)

## Segments and offsets

A 16-bit register can count to 65,535, but the machine has a megabyte of
memory. Real mode bridges the gap by using two numbers, written
`segment:offset`:

```
   physical address = segment × 16 + offset

        A000 : 7DA0

        A 0 0 0 _        segment, shifted one hex digit left
      +   7 D A 0        offset
      ───────────
        A 7 D A 0        physical address
```

The segment picks where a 64 KB window begins, in steps of 16 bytes. The offset
picks a byte in that window. Windows overlap, so one byte has many names:
`A000:7DA0` and `A7DA:0000` are the same place.

Which segment register an instruction uses depends on the address it forms:

| Access | Segment |
|---|---|
| fetching instructions | `CS` |
| `push`, `pop`, `call`, and addresses based on `BP` | `SS` |
| destination of `stosb`, `movsb` and other string instructions | `ES` |
| everything else | `DS` |

An override such as `[es:di]` adds a prefix byte that picks another segment.
String destinations always use `ES`.

A word at offset `FFFFh` would run past the end of the window. A 386 raises an
exception there, while the older 8088 wraps to offset 0. Both behaviours are in
`rd16` and its neighbours in [`cpu.go`](../../emulator/cpu.go).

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

A `.COM` program owns all memory up to `9FC0:0000` when it starts, not only its
first 64 KB. To use `int 21h/48h` to allocate more, it must first shrink its
block with `int 21h/4Ah`, just as on DOS.

Every access goes through [`memory.go`](../../emulator/memory.go), which decides
what the address refers to:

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

**The interrupt vector table** has 256 entries of 4 bytes. Entry *n*, at
address *n* × 4, holds the offset and then the segment of the handler for
interrupt *n*. Changing an entry is all it takes to intercept an interrupt.

**The BIOS data area** is where the BIOS keeps its notes. Programs often read
it directly:

| Address | Contents |
|---|---|
| `0040:0017` | shift, ctrl, alt and lock state |
| `0040:001A`, `001C` | head and tail of the keyboard buffer |
| `0040:001E` | the keyboard buffer: 16 words |
| `0040:0049` | current video mode |
| `0040:0050` | cursor position for each of 8 pages |
| `0040:006C` | timer ticks since midnight (32 bits) |

## The program's segment

DOS places a `.COM` file at offset `100h` of a segment and sets `CS`, `DS`,
`ES` and `SS` to that segment. Code, data and stack share the same 64 KB:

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

This explains two familiar details:

- **`org 100h`** tells the assembler where the file will be loaded, so that
  labels get correct offsets.
- **A plain `ret` ends the program.** It pops the `0000` that was placed on the
  stack, jumps to offset 0, and executes the `int 20h` found there.

The [`loader`](../../loader/com.go) copies the file and sets the registers.
`BuildPSP` in [`dos.go`](../../emulator/dos/dos.go) fills the first 256 bytes,
the *program segment prefix*.

## A20

The highest `segment:offset` is `FFFF:FFFF`, or 10FFEFh, slightly more than one
megabyte. The original PC had 20 address lines and wrapped around to zero.
Later machines have more, and a switch called the **A20 gate** that chooses
between wrapping and reaching the extra memory (the *high memory area*).

Here A20 starts enabled, as it would be with `HIMEM.SYS` loaded. A program can
change it through port `92h`, the keyboard controller, or `int 15h/24h`.

[← The CPU](02-cpu.md) · [Contents](README.md#contents) · [Ports, interrupts and time →](04-interrupts-and-time.md)
