# 4. Ports, interrupts and time

[← Memory](03-memory.md) · [Contents](README.md#contents) · [Video →](05-video.md)

## Ports

`in` and `out` use a 16-bit port number to address a device. The
[bus](../../emulator/io/bus.go) has a table from port number to device and sends
each byte to the correct device. A port with no device reads as `FFh` and
ignores writes. An empty slot in a real machine does the same.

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

Some other ranges (DMA, POST codes, the joystick) connect to stubs. The stubs
ignore writes and return a fixed value.

Many devices have more registers than ports. They use an **index and data**
pair. Write the register number to the first port. Then write the value to the
second port. For example, the palette uses `3C8h` for the index and `3C9h` for
the data.

## What an interrupt does

When an interrupt occurs, the CPU stops its current work, runs a handler and
returns. Hardware can cause an interrupt, and the `int` instruction can also
cause one. The steps are the same:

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

`iret` restores `FLAGS`. Thus, a service that gives its result in the carry flag
must change the *saved* copy on the stack. The `setCF` helpers in the BIOS and
DOS code do this.

## The interrupt controller

More than one device can request an interrupt at the same time. The
[PIC](../../emulator/io/pic.go) (two 8259A chips) selects one of them. Each chip
uses three sets of bits:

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
BIOS handler must also send the EOI. If it does not, the program receives one
interrupt and no more.

| IRQ | Vector | Device |
|---|---|---|
| 0 | `08h` | timer |
| 1 | `09h` | keyboard |
| 2 | – | connects the second chip |
| 8-15 | `70h`-`77h` | second chip (no device in the emulator raises these) |

The CPU looks for a pending interrupt after each instruction, and between the
repetitions of a `rep` instruction. It does not accept an interrupt immediately
after `sti` or `mov ss, ax`. It executes one more instruction first. Thus, the
pairs `sti` / `hlt` and `mov ss` / `mov sp` are safe.

## The timer

The [PIT](../../emulator/io/pit.go) counts down at 1,193,182 Hz. When the
counter of a channel gets to its end, the channel loads the counter again and
continues:

```
        1,193,182 Hz
  rate = ────────────        reload 0 means 65,536 → 18.2 Hz
           reload
```

Channel 0 raises IRQ 0 each time. The default rate is 18.2 times each second,
and a program can change it. Channel 2 makes the tone of the
[speaker](06-sound.md).

The BIOS handler for `int 08h` shows how a timer tick gets to a program:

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

By default, `int 1Ch` does nothing. Programs can hook it, and then they do not
have to control the PIC.

## The keyboard

The keyboard does not send characters. It sends a **scancode** when you push a
key. When you release the key, it sends the same code plus `80h`. The BIOS
changes these codes into letters.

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

The controller holds one byte at a time. The next byte raises IRQ 1 only after a
program reads port `60h`. The BIOS buffer has 16 slots but holds only 15 keys.
One slot stays empty, because "full" and "empty" must be different. The buffer
does not show which keys are down at this time. Thus, games hook `int 09h` and
read port `60h` directly.

Key events come from the goroutine of the window. This goroutine only adds them
to a queue with a lock. The goroutine of the machine removes them as the clock
moves forward, and it raises the interrupt. Thus, no other goroutine uses the
PIC.

If you hold a key, it repeats after 250 ms, 30 times each second. The virtual
clock measures these times.

## The virtual clock

Each instruction has an approximate cost in cycles. The clock runs at 40 MHz,
unless you set a different `-speed`.

| Instruction | Cycles |
|---|---|
| most instructions | 2 |
| short conditional jump, when it jumps | 4 |
| string instruction, for each repetition | 4 |
| multiply | 10, plus 2 for a memory operand |
| divide | 20, plus 2 for a memory operand |
| x87 | 20, plus 2 for a memory operand |
| each `in` or `out` | approximately 1 µs: 40 at 40 MHz |

This is not a model of the real 386 timing. It gives the program a stable and
realistic time source. The port cost is important, because old sound code reads
a port a fixed number of times to make a delay.

All other rates come from the same counter. At 40 MHz:

| Event | Every |
|---|---|
| audio sample (48 kHz) | 833 cycles |
| screen line | 1,272 cycles |
| screen frame (70 Hz) | 571,428 cycles |
| default timer tick (18.2 Hz) | 2.2 million cycles |

### How the machine waits

`hlt` stops the CPU until the next interrupt. The emulator does not step through
millions of idle cycles. `Machine.idle` jumps to the next event:

```mermaid
flowchart TD
    H["CPU halted, IF = 1"] --> N["Find the nearest of:<br/>timer, vertical retrace, OPL2 timer"]
    N --> L["Limit the jump to 1 ms"]
    L --> A["Advance the clock and all devices"]
    A --> I{"Interrupt pending?"}
    I -->|no| N
    I -->|yes| R["Wake up and run the handler"]
```

The 1 ms limit keeps the keyboard response fast. If a program halts with
interrupts disabled, nothing can start it again. A real PC does the same.

### Matching real time

`Machine.Run` executes 1 ms of virtual time. Then, if it is ahead of the host
clock, it sleeps. If it is more than 200 ms behind, it does not try to recover
the lost time.

With `-speed unlimited`, the machine does not sleep, but the virtual clock does
not change. A program sees the same number of cycles for each frame. Devices
never use the host clock. Thus, `-gif` and `-wav` give the same result each time.
There is one exception: the time of day comes from the host. A program that
reads it can give different results.

[← Memory](03-memory.md) · [Contents](README.md#contents) · [Video →](05-video.md)
