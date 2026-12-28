# 5. Video

[← Ports, interrupts and time](04-interrupts-and-time.md) · [Contents](README.md#contents) · [Sound →](06-sound.md)

There is no "draw" command in this machine. A program stores bytes in video
memory, and the graphics card turns that memory into a picture 70 times per
second. The meaning of the bytes depends on the video mode.

```mermaid
flowchart LR
    CPU["CPU writes to<br/>A000 or B800"] --> LOGIC["VGA write logic<br/>chain-4, odd/even or planar"]
    LOGIC --> PL["4 planes<br/>64 KB each"]
    PL --> REND["Renderer<br/>by video mode"]
    REND --> ATTR["Attribute controller<br/>text and 16-colour modes"]
    ATTR --> DAC["DAC palette<br/>256 colours"]
    REND -->|256-colour modes| DAC
    DAC --> FRAME["RGBA frame"]
    FRAME --> OUT["Window, PNG or GIF"]
```

All of it is in [`emulator/io/vga.go`](../../emulator/io/vga.go).

## Text mode

Mode 3 is 80 columns by 25 rows, at `B800:0000`. Each cell takes two bytes: a
character code and its colours.

```
  B800:0000   0001   0002   0003
      ┌──────┬──────┬──────┬──────┬───
      │  'H' │  07h │  'i' │  1Eh │ ...
      └──────┴──────┴──────┴──────┴───
       cell 0        cell 1

  attribute 1Eh =  0   001   1110
                   │    │     └── foreground 14: yellow
                   │    └──────── background 1: blue
                   └───────────── blink

  offset of a cell = (row × 80 + column) × 2
```

The renderer draws each character from an 8×16 pixel font, giving a 640×400
picture. Characters use code page 437, the original PC set with its box-drawing
symbols.

## Mode 13h

320×200 with one byte per pixel. This is the mode nearly every example uses,
because the arithmetic could not be simpler:

```
        x = 0                         319
       ┌─────────────────────────────────┐
 y = 0 │ 0000  0001  0002  ...      013F │
     1 │ 0140  0141  0142  ...      027F │
       │                                 │
   100 │            ● 7DA0               │   offset = y × 320 + x
       │                                 │          = 100 × 320 + 160
   199 │ F8C0  ...                  F9FF │          = 7DA0h
       └─────────────────────────────────┘
```

The byte is not a colour but a position in the **palette**.

## The palette

The DAC holds 256 colours, each with 6 bits (0-63) of red, green and blue. To
change one, write its number to port `3C8h`, then three values to `3C9h`. The
index then moves on by itself, so a whole palette can be sent in one go.

```
  pixel byte         DAC                        screen
   ┌────┐      ┌─────┬────┬────┬────┐
   │ 28h│ ───→ │ 28h │ 63 │  0 │  0 │ ───────→  bright red
   └────┘      └─────┴────┴────┴────┘
                        R    G    B     each 0-63, widened to 0-255
```

Changing one palette entry recolours every pixel that uses it. Fades and colour
cycling work this way, without touching the pixels.

In 16-colour and text modes there is one more step. The **attribute
controller** first maps the 4-bit colour to a DAC entry.

## Planes

The VGA's 256 KB does not fit in the 64 KB window at `A000`. The card stores it
as four **planes** of 64 KB that share the same addresses. How a CPU address is
spread over the planes is what separates the modes:

| Arrangement | Used by | A CPU address selects |
|---|---|---|
| chain-4 | mode 13h | plane = low two bits, position = the rest |
| odd/even | text and CGA modes | plane 0 for even addresses, plane 1 for odd |
| planar | modes 0Dh-12h, "Mode X" | the same position in all planes at once |

Chain-4 makes the planes invisible. Neighbouring pixels land in different
planes, but the program sees a simple row of bytes:

```
  CPU offset     0    1    2    3    4    5    6    7
                 │    │    │    │    │    │    │    │
  plane          0    1    2    3    0    1    2    3
  position       0    0    0    0    1    1    1    1
```

### Planar writes

In the 16-colour modes a pixel's colour is spread out, with one bit in each
plane. One byte per plane covers eight pixels:

```
              pixel 0 1 2 3 4 5 6 7
  plane 0 bits      1 0 0 0 0 0 0 0
  plane 1 bits      0 0 0 0 0 0 0 0
  plane 2 bits      1 0 0 0 0 0 0 0
  plane 3 bits      1 0 0 0 0 0 0 0
                    │
                    └─ 1101b = colour 13 (plane 3 is the high bit)
```

One write from the CPU can update all four planes. Reading a byte first loads
the **latches**, one byte per plane, and a write can then mix new data with
them:

```mermaid
flowchart LR
    V["CPU byte"] --> RO["Rotate"]
    RO --> SR["Set/reset:<br/>optional constant<br/>per plane"]
    SR --> FN["Combine with latch:<br/>copy, AND, OR, XOR"]
    L["Latches<br/>from the last read"] --> FN
    FN --> BM["Bit mask:<br/>which pixels change"]
    L --> BM
    BM --> MM["Map mask:<br/>which planes change"]
    MM --> P["Planes"]
```

The diagram shows write mode 0. The other modes are shortcuts: mode 1 copies
the latches straight to memory, which moves four bytes at a time. Mode 2 treats
the CPU byte as a colour, and mode 3 uses it as an extra mask.

**Mode X** is mode 13h with chain-4 switched off. Each byte is still one pixel,
but the program picks the plane with the map mask. In exchange it can use all
256 KB, enough for several screens. The CRTC's start address chooses which part
is visible, giving instant page flips and smooth scrolling.

## The beam

A monitor draws the picture line by line and then returns to the top. That
return is the **vertical retrace**. Port `3DAh` tells where the beam is:

```
   one frame = 1/70 s = 449 lines
  ┌─────────────────────────────┬───────┐
  │                             │ horiz.│   bit 0 = 1 in both blanking areas
  │  visible part               │ blank │
  │  (first 92% of the frame)   │ (last │
  │                             │  20%) │
  ├─────────────────────────────┴───────┤
  │  vertical retrace (last 8%)         │   bit 3 = 1 here
  └─────────────────────────────────────┘
```

A program that draws while the beam is moving down shows half of the old
picture and half of the new. The cure is to draw in ordinary memory, wait for
the retrace, and copy the result:

```nasm
    mov dx, 3DAh
.w1: in al, dx
    test al, 8
    jnz .w1          ; let a retrace already in progress finish
.w2: in al, dx
    test al, 8
    jz .w2           ; wait for the next one to begin
```

### When the emulator draws

The beam's position is only a counter. No pixels are produced while it moves.
At the start of each vertical retrace, the whole picture is rendered in one
step from the contents of video memory and the registers at that moment.

The window runs in its own goroutine at its own refresh rate, and picks up the
most recent finished frame:

```mermaid
sequenceDiagram
    participant M as Machine goroutine
    participant F as Shared frame (mutex)
    participant W as Window goroutine

    loop 70 times per virtual second
        M->>M: run instructions
        M->>F: retrace begins: render snapshot
    end
    loop at the host's refresh rate
        W->>F: copy the latest frame
        W->>W: scale to 4:3 and show
    end
```

This has one visible consequence: changing the palette or the scroll position
*halfway down* the screen does not split the picture. The whole frame gets the
values in force when the retrace starts. The CRTC's line-compare register does
give a split screen in Mode X, because the renderer handles it.

[← Ports, interrupts and time](04-interrupts-and-time.md) · [Contents](README.md#contents) · [Sound →](06-sound.md)
