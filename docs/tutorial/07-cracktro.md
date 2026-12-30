# How a cracktro works

This page shows the structure of
[examples/cracktro.asm](../../examples/cracktro.asm) as flow charts. The intro
has copper bars, stars, a typewriter, a sine scroller and AdLib music. Most intros
of this type have the same structure. Read this page and the source together. The
names in the charts are the labels in the source.

![cracktro](../../examples/gifs/cracktro.gif)

To run the intro, use this command:

```
./asm-emu run examples/cracktro.asm
```

- [The full program](#the-full-program)
- [One frame](#one-frame)
- [The color map](#the-color-map)
- [Copper bars](#copper-bars)
- [Stars](#stars)
- [The typewriter](#the-typewriter)
- [The sine scroller](#the-sine-scroller)
- [The music player](#the-music-player)
- [Ideas to keep](#ideas-to-keep)

## The full program

The program has three parts: the setup, the main loop and the exit. The setup runs
one time. The main loop runs one time for each screen refresh, which is 70 times
each second.

```mermaid
flowchart TD
    START(["start"]) --> MODE["Set mode 13h<br/>FS = BIOS font, GS = screen, ES = band buffer"]

    subgraph SETUP["Setup: one time"]
        MODE --> PAL["setup_palette<br/>fixed colors"]
        PAL --> BG["draw_background<br/>one color for each two rows"]
        BG --> STARS["init_stars<br/>96 random stars"]
        STARS --> DET["opl_detect"]
        DET --> OPL["opl_init<br/>clear the chip, load 7 instruments"]
    end

    OPL --> VS

    subgraph LOOP["Main loop: one time for each frame"]
        VS["wait_vsync"] --> UP["upload_palette"]
        UP --> BLIT["blit_band"]
        BLIT --> MUS["music_tick"]
        MUS --> COP["copper_update"]
        COP --> ST["stars_update"]
        ST --> TW["typewriter_update"]
        TW --> SCR["scroller_update"]
        SCR --> INC["frame = frame + 1"]
        INC --> KEY{"ESC?"}
    end

    KEY -->|no| VS
    KEY -->|yes| SIL["opl_silence<br/>key off on all channels"]
    SIL --> TXT["Set text mode 03h"]
    TXT --> RET(["ret to DOS"])
```

There are no threads and no interrupt handlers. Each effect is a routine that does
a small step and then returns. Each effect keeps its position in memory variables
between frames.

## One frame

The order of the calls is important. The first two routines change what the monitor
shows, so they run immediately after the retrace starts. The beam draws no picture
at that time, so the viewer does not see a partial change.

```mermaid
flowchart LR
    subgraph CALC["During the picture: calculate"]
        COP["copper_update"]
        SCR["scroller_update"]
        ST["stars_update"]
        TW["typewriter_update"]
        MUS["music_tick"]
    end

    subgraph BUF["Buffers in RAM"]
        PB["pal_buf<br/>100 colors, 300 bytes"]
        BAND["band buffer at 7000:0<br/>320 x 32 pixels"]
    end

    subgraph SHOW["During the retrace: show"]
        UP["upload_palette"]
        BLIT["blit_band"]
    end

    COP --> PB --> UP --> DAC["VGA palette<br/>ports 3C8h, 3C9h"]
    SCR --> BAND --> BLIT --> VRAM["Screen memory<br/>A000:0"]
    ST -->|"a few pixels"| VRAM
    TW -->|"one character"| VRAM
    MUS --> CHIP["OPL2 chip<br/>ports 388h, 389h"]
```

The copper bars and the scroller use a buffer. The result that they calculate in
one frame shows at the subsequent retrace. The stars and the typewriter change only
a few pixels, so they write directly to the screen.

This table shows the mean cost of each routine at 40 MHz. One frame has
approximately 571000 cycles.

| Routine | Cycles | Part of the frame |
|---|---|---|
| `wait_vsync` | 433400 | 76% (free time) |
| `upload_palette` | 13300 | 2.3% |
| `blit_band` | 10300 | 1.8% |
| `music_tick` | 6000 (maximum 31900) | 1.0% |
| `copper_update` | 3200 | 0.6% |
| `stars_update` | 8200 | 1.4% |
| `typewriter_update` | 700 (maximum 4600) | 0.1% |
| `scroller_update` | 96300 | 17% |

The scroller is the most expensive effect, because it draws its full band again in
each frame. The copper bars cover the full screen, but they are almost free.

## The color map

The palette is the center of this design. Each effect has its own range of color
numbers. An effect can thus change its colors and not change the other effects.

| Colors | Use | Changes |
|---|---|---|
| 8 | text shadow | never |
| 14 | cursor | never |
| 15 | text | never |
| 16–18 | stars: far, middle, near | never |
| 32–47 | scroller, one color for each row of a character | never |
| 56–155 | background, one color for each two screen rows | in each frame |

The background color of row `y` is always `56 + y/2`. The routine `rowcol`
calculates it. Thus, each effect can erase its pixels without a copy of the
background.

## Copper bars

The Amiga had a coprocessor, the Copper, that changed colors during the picture. A
PC does not have one. This intro draws the background one time and then changes
only the 100 palette entries of the rows.

```mermaid
flowchart TD
    A(["copper_update"]) --> B["Clear pal_buf to black"]
    B --> C["Next bar"]
    C --> D["angle = frame x bar_speed + bar_phase"]
    D --> E["position = sine_table[angle] x 84 / 256<br/>0 to 83"]
    E --> F["Add 16 colors from bar_ramp<br/>to pal_buf at the position"]
    F --> G["Limit each component to 63"]
    G --> H{"Three bars done?"}
    H -->|no| C
    H -->|yes| I(["ret<br/>upload_palette shows it at the next retrace"])
```

The code **adds** the colors of a bar to the buffer. Where two bars cross, the
colors mix and become brighter. The three bars have different speeds (2, 3 and 5),
so the pattern does not look regular.

## Stars

Each star has a position and a layer. The layer sets the color and the speed. Near
stars are brighter and faster, and this gives an impression of depth.

```mermaid
flowchart TD
    A(["stars_update"]) --> B["Next star"]
    B --> C{"Is the pixel still<br/>the color of this star?"}
    C -->|yes| D["Erase it with the row color"]
    C -->|"no: text is there"| E
    D --> E["x = x - (layer + 1)"]
    E --> F{"x below 0?"}
    F -->|yes| G["x = 319, y = random"]
    F -->|no| H
    G --> H{"Is the new pixel<br/>plain background?"}
    H -->|yes| I["Draw the star"]
    H -->|"no: text is there"| J
    I --> J{"96 stars done?"}
    J -->|no| B
    J -->|yes| K(["ret"])
```

The two color tests make the stars go behind the text. The program has no list of
objects and no depth buffer. The color of the pixel gives sufficient data.

## The typewriter

The typewriter must do a long sequence, but it can use only a short time in each
frame. It is thus a **state machine**. The variable `tw_state` contains the current
state, and each call does one step.

```mermaid
stateDiagram-v2
    [*] --> TYPE
    TYPE --> TYPE: one character each 3 frames
    TYPE --> HOLD: end of the page (0)
    HOLD --> HOLD: wait 210 frames (3 s)
    HOLD --> WIPE: the timer is 0
    WIPE --> WIPE: erase 4 rows each frame
    WIPE --> TYPE: text box is empty, next page
```

After the last page, the typewriter starts again at the first page. This chart shows
the `TYPE` state:

```mermaid
flowchart TD
    A(["TYPE"]) --> B{"tw_timer = 0?"}
    B -->|no| CUR
    B -->|yes| C["Read the byte at tw_ptr"]
    C --> D{"Which byte?"}
    D -->|"0"| E["Hide the cursor<br/>go to HOLD"]
    D -->|"10"| F["Hide the cursor<br/>go to the next line"]
    D -->|"space"| H["Hide the cursor<br/>tw_x = tw_x + 8"]
    D -->|"other"| G["Hide the cursor<br/>draw the shadow in color 8<br/>draw the character in color 15"]
    G --> H
    F --> CUR
    H --> CUR["Blink the cursor<br/>bit 4 of frame: 16 frames on, 16 off"]
    CUR --> R(["ret"])
    E --> R
```

`draw_glyph` reads the shape of each character from the 8×16 font in the BIOS ROM.
The intro does not contain a font.

## The sine scroller

The scroller draws the text one **column** at a time. All 16 pixels of a column move
down by the same value from the sine table.

```mermaid
flowchart TD
    A(["scroller_update"]) --> B["Fill the band buffer<br/>with the row colors"]
    B --> C["Next character of the text"]
    C --> D{"End of the text<br/>or x at 320 or more?"}
    D -->|no| E["scroll_glyph: for each of 8 columns"]
    E --> F["offset = sine_table[2x + wave_t] / 16<br/>0 to 15 rows"]
    F --> G["Draw 16 pixels down<br/>colors 32 to 47"]
    G --> C
    D -->|yes| H["wave_t = wave_t + 3<br/>scroll_x = scroll_x - 2"]
    H --> I{"First character<br/>off the screen?"}
    I -->|yes| J["scroll_x = scroll_x + 8<br/>start at the next character"]
    I -->|no| K(["ret<br/>blit_band shows it at the next retrace"])
    J --> K
```

Two movements occur at the same time. `scroll_x` moves the text to the left, and
`wave_t` moves the wave. The text in memory does not move. Only the start position
changes.

## The music player

The player runs from the main loop, so the frame rate is its clock. One row of the
song is 7 frames, which is 0.1 seconds. Each of the 6 tracks is a list of pairs: a
value and a number of rows.

```mermaid
flowchart TD
    A(["music_tick"]) --> B["arp_step<br/>play the next of the 3 chord notes"]
    B --> C{"7 frames done?"}
    C -->|no| Z(["ret"])
    C -->|yes| D["Next track"]
    D --> E{"trk_wait = 0?"}
    E -->|no| W
    E -->|yes| F["Read value and rows<br/>at FFh, start the track again"]
    F --> G{"trk_kind"}
    G -->|note| N["value = note, 0 = rest"]
    G -->|chord| H["value = chord number<br/>load 3 notes for arp_step"]
    G -->|drum| I["value = drum number<br/>get the channel and the pitch"]
    N --> K
    H --> K
    I --> K["note_off, then note_on"]
    K --> W["trk_wait = trk_wait - 1"]
    W --> X{"6 tracks done?"}
    X -->|no| D
    X -->|yes| Z
```

`note_on` changes a note into two register writes for the chip:

```mermaid
flowchart LR
    N["note<br/>octave x 12 + semitone"] --> AAM["aam 12"]
    AAM -->|semitone| FN["fnum_table<br/>10-bit frequency number"]
    AAM -->|octave| BL["block"]
    FN -->|"low 8 bits"| A0["Register A0h + channel"]
    FN -->|"high 2 bits"| B0["Register B0h + channel"]
    BL --> B0
    KEY["key-on bit"] --> B0
```

Two methods make the song sound larger than its data:

- **Arpeggio.** One channel plays the three notes of a chord in sequence, one note
  for each frame. The ear hears a chord.
- **Echo.** Two tracks read the same melody. The second track starts three rows
  later and is quieter.

## Ideas to keep

1. **Use one clock.** All effects and the music use the retrace as their clock. They
   always stay synchronized.
2. **Make each effect a small step.** An effect never waits. It does its step, keeps
   its state and returns.
3. **Calculate first and show later.** Prepare data in RAM during the picture. Copy
   it to the VGA during the retrace.
4. **Change colors, not pixels.** 300 bytes of palette data move the full
   background.
5. **Change only the necessary pixels.** The stars and the typewriter touch a very
   small part of the screen.
6. **Put the content in tables.** The song, the pages and the bars are data. You can
   change them and not change the code.

To learn how to write each effect, refer to [Part 3 — Effects](03-effects.md) and
[Part 4 — Sound](04-sound.md).

---

[← Part 5 — Making a demo](05-demo.md) · [Contents](README.md) · [Debugging and reference →](06-reference.md)
