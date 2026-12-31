# 6. Sound

[← Video](05-video.md) · [Contents](README.md#contents) · [BIOS and DOS →](07-bios-and-dos.md)

The machine has two sound sources. One is the speaker, which all PCs have. The
other is an AdLib card with a Yamaha OPL2 chip. The mixer adds the two sources
48,000 times for each virtual second.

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

The speaker has only two positions: out and in. Timer channel 2 changes the
position at a constant rate, and this makes a square wave. Two bits in port
`61h` connect the timer to the speaker:

```
  frequency = 1,193,182 / divisor         divisor 2712 → 440 Hz

       ┌─────┐     ┌─────┐     ┌─────┐
       │     │     │     │     │     │
  ─────┘     └─────┘     └─────┘     └─────

  port 61h:   bit 0 = let the timer run (gate)
              bit 1 = connect it to the speaker
```

[`speaker.go`](../../emulator/io/speaker.go) reads that state for each block of
samples and makes the wave. It also applies a small filter to prevent a click
when the speaker goes on or off.

A program can also play samples through the speaker. It sets channel 2 to mode 0,
which makes one pulse for each byte that the program writes. A timer interrupt
writes a new byte approximately 18,000 times in a second. The width of each pulse
sets the average position of the speaker. The emulator calculates that average for
each output sample. The example [`dynasty.asm`](../../examples/dynasty.asm) plays
a full song with this method.

## AdLib: making tones from sine waves

The OPL2 uses **frequency modulation** to make more complex sounds. Its basic
part is the *operator*, a sine wave with its own volume curve. Each channel has
two operators. In the usual arrangement, you do not hear the first operator, the
*modulator*. It changes the phase of the second operator, the *carrier*. This
adds overtones.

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

A louder modulator gives a brighter tone. There are nine channels with two
operators each, for a total of 18 operators.

### The volume curve

Each operator controls its volume with an **envelope**. A program sets the
key-on bit of the channel to start the envelope. It clears the bit to release
the note:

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

Write the register number to port `388h`. Then write its value to `389h`.

| Registers | Function |
|---|---|
| `20h`-`35h` | for each operator: tremolo, vibrato, sustain, frequency multiple |
| `40h`-`55h` | for each operator: volume (0 is loudest) |
| `60h`-`75h` | for each operator: attack and decay speed |
| `80h`-`95h` | for each operator: sustain level and release speed |
| `A0h`-`A8h` | for each channel: low 8 bits of the frequency |
| `B0h`-`B8h` | for each channel: key on, octave, high bits of the frequency |
| `C0h`-`C8h` | for each channel: feedback and connection |
| `E0h`-`F5h` | for each operator: waveform |

The operator numbers are not continuous. The two operators of a channel are
always three apart. For example, channel 0 uses `20h` and `23h`, and channel 3
uses `28h` and `2Bh`.

The chip also has two timers. To find an AdLib card, a program starts a timer
and makes sure that it expires. Thus, [`opl2.go`](../../emulator/io/opl2.go)
emulates the timers on the virtual clock, even when there is no audio output.

## The mixer

[`mixer.go`](../../emulator/io/mixer.go) receives the elapsed cycles, as all
other devices do. When it is time for a new sample, the two sources add their
values. The mixer limits the sum to 16 bits and sends it to the output.

At this point, sound goes from the virtual clock to the audio hardware of the
host, which has its own speed. The ring buffer absorbs the difference:

- **Buffer full**: The mixer discards the oldest samples. Thus, the delay cannot
  increase.
- **Buffer empty**: The last sample fades to silence. This prevents a click.

A `.wav` recording gets the samples before that buffer. It loses no samples and
is the same for each run. The mixer makes no samples until a window or `-wav`
requests them. A window with `-speed unlimited` has no sound.

For the differences between the FM model and the real chip, refer to
[ACCURACY.md](../ACCURACY.md#sound).

[← Video](05-video.md) · [Contents](README.md#contents) · [BIOS and DOS →](07-bios-and-dos.md)
