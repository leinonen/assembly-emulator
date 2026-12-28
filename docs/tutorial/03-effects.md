# Part 3 — Effects

Most programs in this part have the same structure. They make tables first. Then,
for each frame, they fill 64000 bytes and do the flip. The difference is the
function that changes *(x, y, time)* into a color. Obey two general rules:

1. **Move work out of the inner loop.** If a value depends only on the row,
   calculate it one time for each row. If it depends only on the frame, calculate
   it one time for each frame.
2. **Let bytes wrap.** An 8-bit index into a table of 256 entries wraps
   automatically. Thus, demo code frequently uses `add al, something` with no
   mask.

## 11. Plasma

A plasma is the sum of some sine waves. The sum is a palette index. The usual
version is `sin(x + t) + sin(y*2 - t)`. Both values come from the same table of
256 bytes, and the sum is a byte. Thus, the inner loop has only a small number of
instructions for each pixel.

```nasm
; lesson11.asm - plasma
org 100h
bits 16

BACK equ 07000h

start:
    mov ax, 0013h
    int 10h
    cld
    call build_sine
    call build_palette
    mov ax, BACK
    mov es, ax

frame:
    xor di, di
    mov bx, sine            ; XLAT base, constant for the whole frame
    mov dl, [ytime]         ; DL = the phase of the vertical wave
    mov cx, 200             ; rows
.row:
    mov al, dl
    xlatb
    mov dh, al              ; DH = this row's wave value - computed ONCE
    mov ah, [xtime]         ; AH = the horizontal phase, walks along the row
    mov si, 320
.col:
    mov al, ah
    xlatb                   ; AL = sine[x phase]
    add al, dh              ; + the row's value; the byte wraps by itself
    stosb                   ; that is the pixel
    inc ah
    dec si
    jnz .col
    add dl, 2               ; the vertical wave runs twice as fast
    dec cx
    jnz .row

    call flip
    inc byte [xtime]        ; scroll the two waves in opposite directions
    sub byte [ytime], 3

    mov ah, 01h
    int 16h
    jz frame
    xor ah, ah
    int 16h
    cmp al, 27
    jne frame

    mov ax, 0003h
    int 10h
    ret

; build_palette: a smooth rainbow - R, G and B are the same sine curve
; sampled 120 degrees apart.
build_palette:
    mov dx, 3C8h
    xor al, al
    out dx, al
    inc dx
    mov bx, sine
    xor cx, cx
.p:
    mov al, cl
    xlatb
    shr al, 2
    out dx, al              ; R = sine[i]
    mov al, cl
    add al, 85
    xlatb
    shr al, 2
    out dx, al              ; G = sine[i + 85]
    mov al, cl
    add al, 170
    xlatb
    shr al, 2
    out dx, al              ; B = sine[i + 170]
    inc cl
    jnz .p
    ret

; flip: wait for the vertical retrace, then copy BACK to video memory.
flip:
    mov dx, 3DAh
.v1:
    in al, dx
    test al, 8
    jnz .v1
.v2:
    in al, dx
    test al, 8
    jz .v2
    push ds
    mov ax, BACK
    mov ds, ax
    push 0A000h
    pop es
    xor si, si
    xor di, di
    mov cx, 32000
    rep movsw
    pop ds
    mov ax, BACK
    mov es, ax
    ret

; build_sine: sine[i] = round(sin(i * 2pi/256) * 127 + 127)
build_sine:
    finit
    fild word [c256]
    fldpi
    fld1
    fld1
    faddp
    fmulp
    fdivrp                  ; step = 2pi/256
    fldz
    mov di, sine
    mov cx, 256
.gen:
    fld st0
    fsin
    fild word [c127]
    fmulp
    fild word [c127]
    faddp
    fistp word [tmp]
    mov al, [tmp]
    mov [di], al
    inc di
    fadd st1
    loop .gen
    finit
    ret

xtime: db 0
ytime: db 0
c256:  dw 256
c127:  dw 127
tmp:   dw 0
sine:  times 256 db 0
```

Try these changes:

- Change `add dl, 2` to `add dl, 5`. The horizontal bands become narrower.
- Add a third wave with the index `x+y`.
- Animate the palette and not the pixels. It is much faster to write 768 DAC
  bytes for each frame than 64000 pixels.

## 12. Fire

Fire is a cellular automaton. The program fills the bottom rows with random heat.
Each other pixel becomes the average of four pixels below it, minus a small
value. Thus, the heat moves up and decreases. The palette changes the heat value
into black → red → orange → yellow → white.

```nasm
; lesson12.asm - the classic demoscene fire
org 100h
bits 16

BACK equ 07000h

; RAMP: emit one DAC component that ramps from 0 at index %1 to 63 at %1+63
%macro RAMP 1
    mov al, cl
    sub al, %1
    jnc %%not_negative
    xor al, al
%%not_negative:
    cmp al, 63
    jbe %%send
    mov al, 63
%%send:
    out dx, al
%endmacro

start:
    mov ax, 0013h
    int 10h
    cld

    ; --- palette: red rises first, then green, then blue ---
    mov dx, 3C8h
    xor al, al
    out dx, al
    inc dx
    xor cx, cx
.pal:
    RAMP 0                  ; R
    RAMP 64                 ; G
    RAMP 160                ; B
    inc cl
    jnz .pal

    mov ax, BACK
    mov es, ax
    xor di, di              ; start with a cold screen
    xor ax, ax
    mov cx, 32000
    rep stosw

frame:
    ; --- seed the bottom two rows ---
    mov di, 198*320
    mov cx, 640
.seed:
    call rnd
    test ah, 40h
    jz .cold
    or al, 0C0h             ; white hot: 192..255
    jmp .put
.cold:
    xor al, al              ; a black speck: this is what makes it flicker
.put:
    stosb
    loop .seed

    ; --- propagate upward ---
    xor di, di
    xor dx, dx              ; DH = 0 so DL can widen bytes to words
    mov cx, 198*320
.prop:
    movzx ax, byte [es:di+319]  ; below left
    mov dl, [es:di+320]         ; below
    add ax, dx
    mov dl, [es:di+321]         ; below right
    add ax, dx
    mov dl, [es:di+640]         ; two rows below
    add ax, dx
    shr ax, 2                   ; average of the four
    jz .store
    dec ax                      ; cool down
.store:
    stosb                       ; writes [ES:DI], DI = DI + 1
    loop .prop

    call flip

    mov ah, 01h
    int 16h
    jz frame
    xor ah, ah
    int 16h
    cmp al, 27
    jne frame

    mov ax, 0003h
    int 10h
    ret

; rnd: AX = the next value of a 16-bit xorshift generator
rnd:
    mov ax, [seed]
    mov dx, ax
    shl ax, 7
    xor ax, dx
    mov dx, ax
    shr dx, 9
    xor ax, dx
    mov dx, ax
    shl dx, 8
    xor ax, dx
    mov [seed], ax
    ret

; flip: wait for the retrace, then copy BACK to video memory.
flip:
    mov dx, 3DAh
.v1:
    in al, dx
    test al, 8
    jnz .v1
.v2:
    in al, dx
    test al, 8
    jz .v2
    push ds
    mov ax, BACK
    mov ds, ax
    push 0A000h
    pop es
    xor si, si
    xor di, di
    mov cx, 32000
    rep movsw
    pop ds
    mov ax, BACK
    mov es, ax
    ret

seed: dw 1
```

These details are important:

- **The program reads the average from rows that it did not write yet.** The loop
  increases `DI` and reads at `DI+320`. Thus, each source pixel still has the
  value from the last frame. If the direction is wrong, the fire smears.
- **`movzx` clears the high byte.** Thus, the additions do not include incorrect
  data. On an 8086, use `xor ah, ah` / `mov al, ...`.
- **The black pixels make the effect.** If all the bottom pixels are hot, you see
  only an orange wall. The random black pixels make the flames.
- **This loop is slow.** It processes 63360 pixels with approximately ten
  instructions each. No other loop in this guide has a higher cost. The usual
  solution is a lower resolution. Render 160×100 and double the pixels when you
  copy them.

## 13. Copper bars

On the Amiga, the copper chip could change a color register in the middle of a
scanline. A PC can give a similar result. Give each screen row its own palette
entry, and write those entries again for each frame. The program does not change
the pixels after the start. This effect has the lowest cost in this guide.

```nasm
; lesson13.asm - copper bars by palette animation
org 100h
bits 16

ROW0 equ 56                 ; row y uses colour ROW0 + y

; ADDC: add AL to the byte at %1, clamped to 63
%macro ADDC 1
    add [%1], al
    cmp byte [%1], 63
    jbe %%ok
    mov byte [%1], 63
%%ok:
%endmacro

start:
    mov ax, 0013h
    int 10h
    cld
    call build_sine

    ; --- paint row y in colour ROW0 + y, once ---
    push 0A000h
    pop es
    xor di, di
    mov al, ROW0
    mov dx, 200
.fill:
    mov cx, 320
    rep stosb
    inc al
    dec dx
    jnz .fill
    push ds
    pop es                  ; from now on STOSB fills palbuf, not the screen

frame:
    ; --- where are the three bars this frame? ---
    mov bx, sine
    mov al, [t]
    xlatb
    shr al, 1
    add al, 30
    mov [bar0], al          ; 30..157
    mov al, [t]
    add al, 85              ; the second bar trails by 120 degrees
    xlatb
    shr al, 1
    add al, 30
    mov [bar1], al
    mov al, [t]
    add al, 170
    xlatb
    shr al, 1
    add al, 30
    mov [bar2], al

    ; --- build 200 RGB triples ---
    mov di, palbuf
    xor bx, bx              ; BX = row
.row:
    mov word [r], 0
    mov byte [b], 0

    movzx ax, byte [bar0]   ; bar 0 is red
    call bar_intensity
    ADDC r
    shr al, 2
    ADDC g

    movzx ax, byte [bar1]   ; bar 1 is green
    call bar_intensity
    ADDC g
    shr al, 2
    ADDC b

    movzx ax, byte [bar2]   ; bar 2 is blue
    call bar_intensity
    ADDC b
    shr al, 2
    ADDC r

    mov al, [r]             ; store the triple
    stosb
    mov al, [g]
    stosb
    mov al, [b]
    stosb
    inc bx
    cmp bx, 200
    jb .row

    ; --- upload during the vertical retrace, where it is invisible ---
    mov dx, 3DAh
.v1:
    in al, dx
    test al, 8
    jnz .v1
.v2:
    in al, dx
    test al, 8
    jz .v2

    mov dx, 3C8h
    mov al, ROW0
    out dx, al
    inc dx                  ; DX = 3C9h
    mov si, palbuf
    mov cx, 200*3
    rep outsb               ; OUT DX, [DS:SI] - 600 bytes, one instruction

    inc byte [t]

    mov ah, 01h
    int 16h
    jz frame
    xor ah, ah
    int 16h
    cmp al, 27
    jne frame

    mov ax, 0003h
    int 10h
    ret

; bar_intensity: AX = the bar's centre row, BX = this row
;                -> AL = 0..60, brightest at the centre
bar_intensity:
    sub ax, bx
    jns .abs
    neg ax
.abs:
    cmp ax, 16
    jae .dark
    mov dx, 16
    sub dx, ax
    mov ax, dx
    shl ax, 2
    ret
.dark:
    xor ax, ax
    ret

; build_sine: sine[i] = round(sin(i * 2pi/256) * 127 + 127)
build_sine:
    finit
    fild word [c256]
    fldpi
    fld1
    fld1
    faddp
    fmulp
    fdivrp
    fldz
    mov di, sine
    mov cx, 256
.gen:
    fld st0
    fsin
    fild word [c127]
    fmulp
    fild word [c127]
    faddp
    fistp word [tmp]
    mov al, [tmp]
    mov [di], al
    inc di
    fadd st1
    loop .gen
    finit
    ret

t:      db 0
bar0:   db 0
bar1:   db 0
bar2:   db 0
r:      db 0
g:      db 0
b:      db 0
c256:   dw 256
c127:   dw 127
tmp:    dw 0
sine:   times 256 db 0
palbuf: times 200*3 db 0
```

`mov word [r], 0` clears `r` and `g` with one instruction, because they are
adjacent. Use this method only when the data layout is near the code that uses
it. If the layout changes, this code becomes a bug.

The program writes the 600 bytes with `outsb` during the vertical blank. On real
hardware, if you change a DAC entry while the beam draws, you see an error on
that scanline. The emulator renders each frame in one step at the start of the
retrace. Thus, it does not show this error.

## 14. Starfield

A 3D starfield projects each point (x, y, z) to (x/z, y/z). Thus, it needs two
divisions for each star. This is fast enough for some hundreds of stars, even on
a 286. The depth also gives the brightness.

```nasm
; lesson14.asm - a perspective starfield
org 100h
bits 16

BACK   equ 07000h
NSTARS equ 256
SPEED  equ 6

start:
    mov ax, 0013h
    int 10h
    cld

    ; --- greyscale palette: colour = brightness ---
    mov dx, 3C8h
    xor al, al
    out dx, al
    inc dx
    xor cx, cx
.pal:
    mov al, cl
    shr al, 2
    out dx, al
    out dx, al
    out dx, al
    inc cl
    jnz .pal

    ; --- scatter the stars ---
    xor si, si
.init:
    call respawn
    add si, 2
    cmp si, NSTARS*2
    jb .init

    mov ax, BACK
    mov es, ax

frame:
    xor di, di              ; clear the back buffer
    xor ax, ax
    mov cx, 32000
    rep stosw

    xor si, si              ; SI = star index * 2
.star:
    sub word [zs+si], SPEED ; fly toward the viewer
    cmp word [zs+si], 16
    jb .new

    mov ax, [xs+si]         ; screen x = x/z + 160
    cwd
    idiv word [zs+si]
    add ax, 160
    cmp ax, 320
    jae .new                ; unsigned: catches negatives too
    mov di, ax

    mov ax, [ys+si]         ; screen y = y/z + 100
    cwd
    idiv word [zs+si]
    add ax, 100
    cmp ax, 200
    jae .new

    mov bx, ax              ; offset = y*320 + x
    shl ax, 6
    shl bx, 8
    add bx, ax
    add bx, di

    mov ax, 271             ; brightness: near stars are white
    sub ax, [zs+si]
    mov [es:bx], al
    jmp .next
.new:
    call respawn
.next:
    add si, 2
    cmp si, NSTARS*2
    jb .star

    call flip

    mov ah, 01h
    int 16h
    jz frame
    xor ah, ah
    int 16h
    cmp al, 27
    jne frame

    mov ax, 0003h
    int 10h
    ret

; respawn: give star SI/2 a new random position far away
respawn:
    call rnd
    mov [xs+si], ax
    call rnd
    mov [ys+si], ax
    call rnd
    and ax, 0FFh
    add ax, 16
    mov [zs+si], ax
    ret

; rnd: AX = the next value of a 16-bit xorshift generator
rnd:
    mov ax, [seed]
    mov dx, ax
    shl ax, 7
    xor ax, dx
    mov dx, ax
    shr dx, 9
    xor ax, dx
    mov dx, ax
    shl dx, 8
    xor ax, dx
    mov [seed], ax
    ret

; flip: wait for the retrace, then copy BACK to video memory.
flip:
    mov dx, 3DAh
.v1:
    in al, dx
    test al, 8
    jnz .v1
.v2:
    in al, dx
    test al, 8
    jz .v2
    push ds
    mov ax, BACK
    mov ds, ax
    push 0A000h
    pop es
    xor si, si
    xor di, di
    mov cx, 32000
    rep movsw
    pop ds
    mov ax, BACK
    mov es, ax
    ret

seed: dw 12345
xs:   times NSTARS dw 0
ys:   times NSTARS dw 0
zs:   times NSTARS dw 0
```

You must use `cwd` before `idiv`. `idiv` divides the signed 32-bit value `DX:AX`.
Thus, `DX` must contain the sign extension of `AX`, not old data. When a star
goes off the screen, the program gives it a new position. Thus, the number of
stars stays constant while stars come nearer.

To make the parallax starfield of a cracktro, remove the division. Give each star
one of three or four layers, and move it horizontally. Each layer has its own
speed and its own color.

## 15. A sine scroller

Most intros have text that moves along a wave. The characters come from the BIOS
ROM font at `F000:A000`. Each character has 16 bytes, one byte for each row. Bit
7 is the left pixel. Thus, you get a full 8×16 font, and your program contains no
font data.

```nasm
; lesson15.asm - a sine scroller in the BIOS ROM font
org 100h
bits 16

BACK     equ 07000h
FONT_SEG equ 0F000h
FONT_OFF equ 0A000h         ; the 8x16 font
STEP     equ 2              ; scroll speed in pixels per frame

start:
    mov ax, 0013h
    int 10h
    cld
    call build_sine
    call build_palette
    mov ax, BACK
    mov es, ax
    mov ax, FONT_SEG
    mov fs, ax              ; FS -> the ROM, so ES stays on the buffer

frame:
    xor di, di              ; clear the back buffer
    xor ax, ax
    mov cx, 32000
    rep stosw

    mov si, [scroll]        ; SI = the text pixel column shown at x = 0
    xor bp, bp              ; BP = screen x
.col:
    ; --- which character is this column in? ---
    mov ax, si
    shr ax, 3               ; 8 pixels per character
    xor dx, dx
    div word [msglen]       ; DX = index into the message (it repeats)
    mov bx, dx
    mov al, [msg+bx]
    movzx di, al
    shl di, 4               ; 16 bytes per character
    add di, FONT_OFF        ; DI -> this character's bitmap in the ROM

    ; --- how high is this column? ---
    mov bx, sine
    mov ax, bp
    add al, [t]
    xlatb                   ; AL = sine[(x + t) & 255]
    shr al, 2               ; 0..63 pixels of wobble
    add al, 80
    movzx bx, al
    mov ax, bx
    shl bx, 8
    shl ax, 6
    add bx, ax              ; y * 320
    add bx, bp              ; + x

    ; --- which of its eight columns? (last, so nothing clobbers AH) ---
    mov cx, si
    and cx, 7
    mov ah, 80h
    shr ah, cl              ; AH = the bit mask for this column

    ; --- draw the 16 pixels of the column ---
    mov dl, 32              ; colour 32..47 = the vertical gradient
    mov cx, 16
.rows:
    mov al, [fs:di]         ; one row of the glyph
    test al, ah             ; is our column set?
    jz .skip
    mov [es:bx], dl
.skip:
    inc di
    inc dl
    add bx, 320
    loop .rows

    inc si
    inc bp
    cmp bp, 320
    jb .col

    call flip

    mov ax, [scroll]        ; advance, wrapping at the end of the message
    add ax, STEP
    cmp ax, [scrollmax]
    jb .keep
    sub ax, [scrollmax]
.keep:
    mov [scroll], ax
    inc byte [t]

    mov ah, 01h
    int 16h
    jz frame
    xor ah, ah
    int 16h
    cmp al, 27
    jne frame

    mov ax, 0003h
    int 10h
    ret

; build_palette: colours 32..47, white at the top of a glyph to blue at the
; bottom.
build_palette:
    mov dx, 3C8h
    mov al, 32
    out dx, al
    inc dx
    xor bx, bx
    mov cx, 16
.p:
    mov al, bl
    shl al, 2
    mov ah, 63
    sub ah, al              ; 63 down to 3
    mov al, ah
    out dx, al              ; R
    out dx, al              ; G
    mov al, 63
    out dx, al              ; B
    inc bx
    loop .p
    ret

; flip: wait for the retrace, then copy BACK to video memory.
flip:
    mov dx, 3DAh
.v1:
    in al, dx
    test al, 8
    jnz .v1
.v2:
    in al, dx
    test al, 8
    jz .v2
    push ds
    mov ax, BACK
    mov ds, ax
    push 0A000h
    pop es
    xor si, si
    xor di, di
    mov cx, 32000
    rep movsw
    pop ds
    mov ax, BACK
    mov es, ax
    ret

; build_sine: sine[i] = round(sin(i * 2pi/256) * 127 + 127)
build_sine:
    finit
    fild word [c256]
    fldpi
    fld1
    fld1
    faddp
    fmulp
    fdivrp
    fldz
    mov di, sine
    mov cx, 256
.gen:
    fld st0
    fsin
    fild word [c127]
    fmulp
    fild word [c127]
    faddp
    fistp word [tmp]
    mov al, [tmp]
    mov [di], al
    inc di
    fadd st1
    loop .gen
    finit
    ret

t:         db 0
scroll:    dw 0
c256:      dw 256
c127:      dw 127
tmp:       dw 0
sine:      times 256 db 0
msg:       db '   GREETINGS FROM ASM-EMU !   THIS SCROLLER USES THE BIOS ROM FONT '
           db 'AND A 256-BYTE SINE TABLE.   PRESS ESC WHEN YOU HAVE SEEN ENOUGH ...   '
MSGLEN     equ $-msg
msglen:    dw MSGLEN
scrollmax: dw MSGLEN*8
```

The wave is `sine[(x + t) & 255]`, with one lookup for each column. Try these
changes:

- Multiply `x` by 2 before the lookup (`shl ax, 1`). The wave becomes shorter.
- Add a second sine with a different rate. The movement becomes less regular.
- Draw each character two times to make a shadow. Draw it first in a dark color,
  one pixel down and to the right.

---

[← Part 2 — Pixels](02-pixels.md) · [Contents](README.md) · [Part 4 — Sound →](04-sound.md)
