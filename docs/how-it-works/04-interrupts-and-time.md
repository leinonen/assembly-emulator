# 4. Ports, interrupts and time

[← Memory](03-memory.md) · [Contents](README.md#contents) · [Video →](05-video.md)

## Ports

`in` and `out` address devices by a 16-bit port number. The
[bus](../../emulator/io/bus.go) keeps a table from port number to device, and
passes each byte along. A port with no device reads as `FFh` and ignores
writes, as an empty slot in a real machine would.

```mermaid
flowchart LR
    CPU["CPU<br/>in / out"] --> BUS["Bus"]
    BUS -->|"20-21, A0-A1"| PIC
    BUS -->|"40-43, 61"| PIT["PIT and speaker"]
    BUS -->|"60, 64"| KBD["Keyboard"]
    BUS -->|"70-71"| CMOS
    BUS -->|"92"| A20["A20 gate"]
    BUS -->|"388-389, 228-229"| OPL["OPL2"]
    BUS -->|"3B0-3DF"| VGA
    BUS -->|"other"| OPEN["reads FFh"]
```

A few more ranges (DMA, POST codes, the joystick) are mapped to stubs that
ignore writes and return a fixed value.

Many devices have more registers than ports. They use an **index and data**
pair: write the register number to the first port, then the value to the
second. The palette, for example, uses `3C8h` as index and `3C9h` as data.

## What an interrupt does

An interrupt makes the CPU drop what it is doing, run a handler, and come back.
Hardware can cause one, and so can the `int` instruction. Either way, these
steps follow:

```
 1. look up the handler      IP = word at n × 4,  CS = word at n × 4 + 2

 2. save where we were              ┌────────┐
                                    │ FLAGS  │
                                    │  CS    │
                             SP →   │  IP    │
                                    └────────┘
 3. clear IF and TF          no further hardware interrupts for now

 4. run the handler          it ends with iret, which pops all three
```

Because `iret` restores `FLAGS`, a service that reports success or failure in
the carry flag has to change the *saved* copy on the stack. The BIOS and DOS
code does this in its `setCF` helpers.

## The interrupt controller

Several devices may want attention at once. The
[PIC](../../emulator/io/pic.go) (two 8259A chips) sorts that out with three
sets of bits per chip:

```mermaid
flowchart TD
    D["Device raises IRQ n"] --> IRR["Request register<br/>'wants service'"]
    IRR --> IMR{"Masked?"}
    IMR -->|yes| WAIT["stays pending"]
    IMR -->|no| ISR{"Equal or higher priority<br/>already in service?"}
    ISR -->|yes| WAIT
    ISR -->|no| INT["Offer the vector to the CPU<br/>which takes it if IF = 1"]
    INT --> SVC["In-service register<br/>'being handled'"]
    SVC -->|"handler: out 20h, 20h"| DONE["Cleared"]
```

The last step is the **end of interrupt** (EOI). A handler that replaces the
BIOS one and forgets it will see exactly one interrupt and then silence.

| IRQ | Vector | Device |
|---|---|---|
| 0 | `08h` | timer |
| 1 | `09h` | keyboard |
| 2 | – | connects the second chip |
| 8-15 | `70h`-`77h` | second chip (nothing here raises these) |

The CPU checks for a pending interrupt after each instruction, and between the
repetitions of a `rep` instruction. The one instruction after `sti` or
`mov ss, ax` is protected, which makes `sti` / `hlt` and `mov ss` / `mov sp`
safe pairs.

## The timer

The [PIT](../../emulator/io/pit.go) counts down at 1,193,182 Hz. When a
channel's counter runs out it reloads and starts again:

```
        1,193,182 Hz
  rate = ────────────        reload 0 means 65,536 → 18.2 Hz
           reload
```

Channel 0 raises IRQ 0 each time, 18.2 times per second unless reprogrammed.
Channel 2 makes the [speaker's](06-sound.md) tone.

The BIOS handler for `int 08h` shows how a timer tick reaches a program:

```mermaid
sequenceDiagram
    participant PIT
    participant PIC
    participant CPU
    participant ROM as BIOS int 08h
    participant P as Your int 1Ch

    PIT->>PIC: IRQ 0
    PIC->>CPU: vector 08h
    CPU->>ROM: save FLAGS, CS, IP and jump
    ROM->>ROM: add 1 to 0040:006C
    ROM->>P: int 1Ch
    P-->>ROM: iret
    ROM->>PIC: EOI (out 20h, 20h)
    ROM-->>CPU: iret, program continues
```

`int 1Ch` does nothing by default. It exists so that programs can hook it
without having to deal with the PIC.

## The keyboard

The keyboard does not send characters. It sends a **scancode** when a key goes
down, and the same code plus `80h` when it comes up. Turning these into letters
is the BIOS's work.

```mermaid
sequenceDiagram
    participant W as Window
    participant K as 8042 keyboard controller
    participant C as CPU
    participant B as BIOS int 09h
    participant Q as Buffer at 0040:001E
    participant P as Program

    W->>K: A pressed: 1Eh
    K->>C: IRQ 1, vector 09h
    C->>B: run the handler
    B->>K: in al, 60h → 1Eh
    B->>Q: store 1E61h (scancode, 'a')
    B->>C: EOI and iret
    P->>B: int 16h
    B->>Q: take the oldest key
    B-->>P: AX = 1E61h
```

The controller holds one byte at a time, and the next one raises IRQ 1 only
after port `60h` has been read. The BIOS buffer holds 15 keys: one of its 16
slots stays empty so that "full" can be told apart from "empty". Games hook
`int 09h` and read port `60h` themselves, since the buffer cannot tell them
which keys are being held down.

Key presses arrive from the window's goroutine, which only adds them to a
locked queue. The machine's own goroutine takes them out as the clock advances
and raises the interrupt, so nothing else ever touches the PIC.

Held keys repeat after 250 ms, 30 times per second, measured on the
virtual clock.

## The virtual clock

Each instruction has a rough cost in cycles. The clock runs at 40 MHz unless
`-speed` says otherwise.

| Instruction | Cycles |
|---|---|
| most instructions | 2 |
| taken short conditional jump | 4 |
| string instruction, per repetition | 4 |
| multiply | 10, plus 2 for a memory operand |
| divide | 20, plus 2 for a memory operand |
| x87 | 20, plus 2 for a memory operand |
| each `in` or `out` | about 1 µs: 40 at 40 MHz |

This is not a model of a 386's real timings. It gives the program a steady,
plausible sense of time. The port cost matters more than it seems: old sound
code waits by reading a port a fixed number of times.

All other rates come from the same counter. At 40 MHz:

| Event | Every |
|---|---|
| audio sample (48 kHz) | 833 cycles |
| screen line | 1,272 cycles |
| screen frame (70 Hz) | 571,428 cycles |
| default timer tick (18.2 Hz) | 2.2 million cycles |

### Waiting without spinning

`hlt` stops the CPU until the next interrupt. Rather than step through millions
of idle cycles, `Machine.idle` jumps towards the next event:

```mermaid
flowchart TD
    H["CPU halted, IF = 1"] --> N["Find the nearest of:<br/>timer, vertical retrace, OPL2 timer"]
    N --> L["Limit the jump to 1 ms"]
    L --> A["Advance the clock and all devices"]
    A --> I{"Interrupt pending?"}
    I -->|no| N
    I -->|yes| R["Wake up and run the handler"]
```

The 1 ms limit keeps the keyboard responsive. If a program halts with
interrupts disabled, nothing can wake it, just as on a real PC.

### Matching real time

`Machine.Run` executes 1 ms of virtual time, then sleeps if it is ahead of the
host's clock. If it falls more than 200 ms behind, it gives up on the lost time
rather than racing to catch up.

With `-speed unlimited`, the sleeping is skipped and the virtual clock is left
as it is. A program sees the same number of cycles per frame either way. Since
devices never look at the host's clock, a recording made with `-gif` or `-wav`
gives the same result each time. The exception is a program that asks for the
time of day, which does come from the host.

[← Memory](03-memory.md) · [Contents](README.md#contents) · [Video →](05-video.md)
