# 5. Video

[← Ports, interrupts and time](04-interrupts-and-time.md) · [Contents](README.md#contents) · [Sound →](06-sound.md)

This machine has no "draw" command. A program stores bytes in video memory. The
graphics card changes that memory into a picture 70 times each second. The video
mode gives the meaning of the bytes.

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

All of this code is in [`emulator/io/vga.go`](../../emulator/io/vga.go).

## Text mode

Mode 3 has 80 columns and 25 rows, at `B800:0000`. Each cell uses two bytes: a
character code and its colors.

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

The renderer draws each character from an 8×16 pixel font. The result is a
640×400 picture. Characters use code page 437. This is the character set of the
first PC, and it includes symbols to draw boxes.

The font is in plane 2 of the video memory, as on a real VGA card. Each
character uses 32 bytes there. INT 10h with `AX=1100h` puts new characters in the
font. Thus, a program can change the shape of the text.

## Mode 13h

This mode has 320×200 pixels, with one byte for each pixel. Almost all the
examples use this mode, because the arithmetic is very simple:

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

The byte is not a color. It is an index into the **palette**.

## The palette

The DAC contains 256 colors. Each color has 6 bits (0-63) of red, green and
blue. To change a color, write its number to port `3C8h`. Then write three
values to `3C9h`. The index increases automatically. Thus, a program can send a
full palette in one sequence.

```
  pixel byte         DAC                        screen
   ┌────┐      ┌─────┬────┬────┬────┐
   │ 28h│ ───→ │ 28h │ 63 │  0 │  0 │ ───────→  bright red
   └────┘      └─────┴────┴────┴────┘
                        R    G    B     each 0-63, widened to 0-255
```

A change to one palette entry changes the color of all pixels that use it. Fades
and color cycles use this function and do not change the pixels.

The 16-color modes and the text modes have one more step. The **attribute
controller** first maps the 4-bit color to a DAC entry.

## Planes

The VGA has 256 KB of memory, but the window at `A000` has only 64 KB. Thus, the
card stores the data in four **planes** of 64 KB that share the same addresses.
Each mode maps a CPU address to the planes in a different way:

| Arrangement | Used by | A CPU address selects |
|---|---|---|
| chain-4 | mode 13h | plane = low two bits, position = the other bits |
| odd/even | text and CGA modes | plane 0 for even addresses, plane 1 for odd |
| planar | modes 0Dh-12h, "Mode X" | the same position in all planes at the same time |

Chain-4 hides the planes. Adjacent pixels go to different planes, but the
program sees a simple row of bytes:

```
  CPU offset     0    1    2    3    4    5    6    7
                 │    │    │    │    │    │    │    │
  plane          0    1    2    3    0    1    2    3
  position       0    0    0    0    1    1    1    1
```

### Planar writes

In the 16-color modes, each plane contains one bit of the color of a pixel. One
byte in each plane contains data for eight pixels:

```
              pixel 0 1 2 3 4 5 6 7
  plane 0 bits      1 0 0 0 0 0 0 0
  plane 1 bits      0 0 0 0 0 0 0 0
  plane 2 bits      1 0 0 0 0 0 0 0
  plane 3 bits      1 0 0 0 0 0 0 0
                    │
                    └─ 1101b = colour 13 (plane 3 is the high bit)
```

One write from the CPU can update all four planes. When the CPU reads a byte, the
card first loads the **latches**, one byte for each plane. A subsequent write can
mix new data with the latches:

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

The diagram shows write mode 0. The other modes are shorter paths:

- Mode 1 copies the latches directly to memory. This moves four bytes at a time.
- Mode 2 uses the CPU byte as a color.
- Mode 3 uses the CPU byte as an added mask.

**Mode X** is mode 13h with chain-4 off. Each byte is still one pixel, but the
program selects the plane with the map mask. As a result, the program can use all
256 KB. This is sufficient for more than one screen. The start address in the
CRTC selects the visible part. Thus, a program can change pages immediately and
scroll smoothly.

## The beam

A monitor draws the picture line by line and then goes back to the top. This
return is the **vertical retrace**. Port `3DAh` gives the position of the beam:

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

If a program draws while the beam moves down, the screen shows parts of the old
picture and the new picture. To prevent this, do these steps:

1. Draw in ordinary memory.
2. Wait for the retrace.
3. Copy the result to video memory.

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

The position of the beam is only a counter. The emulator makes no pixels while
the beam moves. At the start of each vertical retrace, it renders the full
picture in one step. It uses the contents of video memory and the registers at
that time.

The palette is different. The VGA keeps a list of the palette changes in the
current frame, and each change has the number of its scanline. The renderer
applies these changes again while it goes down the picture. Thus, a program can
set a new color on each line and make **raster bars**.

The window runs in its own goroutine at its own refresh rate. It gets the most
recent complete frame:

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

This has one visible effect. A change to the video memory or the scroll position
*in the middle of* a frame does not split the picture. The full frame uses the
values at the start of the retrace. The line-compare register of the CRTC does
split the screen in Mode X, because the renderer implements it.

[← Ports, interrupts and time](04-interrupts-and-time.md) · [Contents](README.md#contents) · [Sound →](06-sound.md)
