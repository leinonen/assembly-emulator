# 6. Sound

[← Video](05-video.md) · [Contents](README.md#contents) · [BIOS and DOS →](07-bios-and-dos.md)

The machine has two sound sources: the speaker found in every PC, and an AdLib
card with a Yamaha OPL2 chip. The mixer adds them together, 48,000 times per
virtual second.

```mermaid
flowchart LR
    P42["Ports 42h, 43h<br/>pitch"] --> CH2["PIT channel 2"]
    P61["Port 61h<br/>on / off"] --> SPK
    CH2 --> SPK["Speaker<br/>square wave"]
    P388["Ports 388h, 389h<br/>registers"] --> OPL["OPL2<br/>9 FM channels"]
    SPK --> MIX["Mixer<br/>48 kHz"]
    OPL --> MIX
    MIX --> RING["Ring buffer<br/>200 ms"] --> OUT["Audio output"]
    MIX --> TAP["Tap"] --> WAV[".wav file"]
```

## The PC speaker

The speaker can only be pushed out or pulled in. Timer channel 2 flips it at a
steady rate, which gives a square wave, and two bits in port `61h` connect the
timer to the speaker:

```
  frequency = 1,193,182 / divisor         divisor 2712 → 440 Hz

       ┌─────┐     ┌─────┐     ┌─────┐
       │     │     │     │     │     │
  ─────┘     └─────┘     └─────┘     └─────

  port 61h:   bit 0 = let the timer run (gate)
              bit 1 = connect it to the speaker
```

[`speaker.go`](../../emulator/io/speaker.go) reads that state for each block of
samples, generates the wave, and smooths it slightly so that switching it on
and off does not click.

## AdLib: making tones from sine waves

The OPL2 makes richer sounds through **frequency modulation**. Its building
block is the *operator*, a sine wave with its own volume curve. A channel has
two. In the usual arrangement the first, the *modulator*, is not heard: it
bends the phase of the second, the *carrier*, and that produces overtones.

```mermaid
flowchart LR
    subgraph FM["FM (connection bit = 0)"]
        direction LR
        M1["Modulator"] -->|bends phase| C1["Carrier"] --> O1["Out"]
        M1 -->|feedback| M1
    end
    subgraph AM["Additive (connection bit = 1)"]
        direction LR
        M2["Operator 1"] --> S["+"]
        C2["Operator 2"] --> S
        S --> O2["Out"]
        M2 -->|feedback| M2
    end
```

A louder modulator gives a brighter tone. Nine channels with two operators each
make 18 operators in total.

### The volume curve

Each operator shapes its volume with an **envelope**. A program starts it with
the channel's key-on bit and ends it by clearing the bit:

```
 volume
   │     /\
   │    /  \
   │   /    \________________
   │  /                      \
   │ /                        \
   └┴──────┴────┴─────────────┴─────┴── time
    attack  decay   sustain    release
    ↑                         ↑
    key on                    key off
```

### Registers

Write the register number to port `388h` and its value to `389h`.

| Registers | Set |
|---|---|
| `20h`-`35h` | per operator: tremolo, vibrato, sustain, frequency multiple |
| `40h`-`55h` | per operator: volume (0 is loudest) |
| `60h`-`75h` | per operator: attack and decay speed |
| `80h`-`95h` | per operator: sustain level and release speed |
| `A0h`-`A8h` | per channel: low 8 bits of the frequency |
| `B0h`-`B8h` | per channel: key on, octave, high bits of the frequency |
| `C0h`-`C8h` | per channel: feedback and connection |
| `E0h`-`F5h` | per operator: waveform |

The operator numbering has gaps. A channel's two operators are always three
apart: channel 0 uses `20h` and `23h`, channel 3 uses `28h` and `2Bh`.

The chip also has two timers. Programs detect an AdLib card by starting one and
checking that it runs out, so [`opl2.go`](../../emulator/io/opl2.go) emulates
them on the virtual clock even when nothing is listening.

## The mixer

[`mixer.go`](../../emulator/io/mixer.go) is told about elapsed cycles like every
other device. When enough have passed for another sample, it asks both sources
to add theirs, limits the sum to 16 bits, and passes it on.

Sound leaves the virtual clock here and meets the host's audio hardware, which
runs at its own pace. The ring buffer absorbs the difference:

- **Buffer full**: the oldest samples are dropped, so delay cannot build up.
- **Buffer empty**: the last sample fades to silence, which avoids a click.

A `.wav` recording takes the samples before that buffer. It loses nothing, and
is the same on each run. Nothing is generated at all until a window or `-wav`
asks for it, and windows running with `-speed unlimited` stay silent.

[ACCURACY.md](../ACCURACY.md#sound) lists where the FM model differs from the
real chip.

[← Video](05-video.md) · [Contents](README.md#contents) · [BIOS and DOS →](07-bios-and-dos.md)
