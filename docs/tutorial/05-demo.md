# Part 5 — Making a demo

Five effects are not a demo. A demo also needs a timeline, transitions, a limit
for the frame time and a limit for the size.

## 18. Structure and a timeline

A demo is a sequence of parts with a clock. You already have the clock: the frame
counter. The flip waits for the retrace, and thus 70 frames are one second. The
demo also needs a table of parts. Each part has a duration, a setup routine and a
routine for each frame. A transition connects the parts.

This demo uses a palette fade as the transition. It keeps the palette in a buffer
of 768 bytes and multiplies it by a brightness when it sends it to the DAC. The
brightness increases at the start of a part and decreases at the end. The fade
adds no work for each pixel, and you can use it with all effects.

```nasm
; lesson18.asm - a two-part demo with a timeline and palette fades
org 100h
bits 16

BACK   equ 07000h
NSTARS equ 256
SPEED  equ 6
FADE   equ 16               ; frames of fade at each end of a part

start:
    mov ax, 0013h
    int 10h
    cld
    call build_sine
    mov ax, BACK
    mov es, ax
    call part_enter

main:
    mov bx, [part]          ; run this part's renderer
    imul bx, 6              ; six bytes per timeline entry
    mov bx, [parts+bx+2]
    call bx

    call wait_vsync
    call upload             ; palette changes belong in the blank
    call blit

    inc word [frames]       ; advance the clock
    mov ax, [dur]
    cmp [frames], ax
    jb .keys
    mov word [frames], 0
    inc word [part]
    mov bx, [part]
    imul bx, 6
    cmp word [parts+bx], 0  ; a zero duration ends the demo
    je .quit
    call part_enter

.keys:
    mov ah, 01h
    int 16h
    jz main
    xor ah, ah
    int 16h
    cmp al, 27
    jne main
.quit:
    mov ax, 0003h
    int 10h
    ret

; ---------------------------------------------------------------- timeline
; each entry: duration in frames, render routine, setup routine
parts:
    dw 400, render_stars,  setup_stars
    dw 500, render_plasma, setup_plasma
    dw 0,   0,             0

; part_enter: latch the new part's duration and run its setup
part_enter:
    mov bx, [part]
    imul bx, 6
    mov ax, [parts+bx]
    mov [dur], ax
    mov byte [lastfade], 0FFh   ; force the next upload
    mov bx, [parts+bx+4]
    call bx
    ret

; ---------------------------------------------------------------- fading
; fade_level: AL = 0..16, ramping in at the start of a part and out at its end
fade_level:
    mov ax, [frames]
    mov bx, [dur]
    sub bx, [frames]
    cmp bx, ax
    jae .keep
    mov ax, bx
.keep:
    cmp ax, FADE
    jbe .done
    mov ax, FADE
.done:
    ret

; upload: DAC <- pal, scaled by the fade level.  Skipped entirely when the
; level has not changed, so a part at full brightness costs nothing.
upload:
    call fade_level
    cmp al, [lastfade]
    je .skip
    mov [lastfade], al
    mov bl, al
    mov dx, 3C8h
    xor al, al
    out dx, al
    inc dx
    mov si, pal
    mov cx, 768
.u:
    lodsb
    mul bl                  ; AX = component * level
    shr ax, 4               ; / 16
    out dx, al
    loop .u
.skip:
    ret

; ---------------------------------------------------------------- part 1
setup_stars:
    mov di, pal             ; a grey ramp: colour = brightness
    xor cx, cx
.p:
    mov al, cl
    shr al, 2
    mov [di], al
    mov [di+1], al
    mov [di+2], al
    add di, 3
    inc cl
    jnz .p
    xor si, si              ; scatter the stars
.s:
    call respawn
    add si, 2
    cmp si, NSTARS*2
    jb .s
    ret

render_stars:
    xor di, di
    xor ax, ax
    mov cx, 32000
    rep stosw
    xor si, si
.star:
    sub word [zs+si], SPEED
    cmp word [zs+si], 16
    jb .new
    mov ax, [xs+si]
    cwd
    idiv word [zs+si]
    add ax, 160
    cmp ax, 320
    jae .new
    mov di, ax
    mov ax, [ys+si]
    cwd
    idiv word [zs+si]
    add ax, 100
    cmp ax, 200
    jae .new
    mov bx, ax
    shl ax, 6
    shl bx, 8
    add bx, ax
    add bx, di
    mov ax, 271
    sub ax, [zs+si]
    mov [es:bx], al
    jmp .next
.new:
    call respawn
.next:
    add si, 2
    cmp si, NSTARS*2
    jb .star
    ret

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

; ---------------------------------------------------------------- part 2
setup_plasma:
    mov di, pal             ; a rainbow, straight out of the sine table
    mov bx, sine
    xor cx, cx
.p:
    mov al, cl
    xlatb
    shr al, 2
    mov [di], al
    mov al, cl
    add al, 85
    xlatb
    shr al, 2
    mov [di+1], al
    mov al, cl
    add al, 170
    xlatb
    shr al, 2
    mov [di+2], al
    add di, 3
    inc cl
    jnz .p
    ret

render_plasma:
    xor di, di
    mov bx, sine
    mov dl, [ytime]
    mov cx, 200
.row:
    mov al, dl
    xlatb
    mov dh, al
    mov ah, [xtime]
    mov si, 320
.col:
    mov al, ah
    xlatb
    add al, dh
    stosb
    inc ah
    dec si
    jnz .col
    add dl, 2
    dec cx
    jnz .row
    inc byte [xtime]
    sub byte [ytime], 3
    ret

; ---------------------------------------------------------------- plumbing
wait_vsync:
    mov dx, 3DAh
.a:
    in al, dx
    test al, 8
    jnz .a
.b:
    in al, dx
    test al, 8
    jz .b
    ret

blit:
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

part:     dw 0
frames:   dw 0
dur:      dw 0
lastfade: db 0
xtime:    db 0
ytime:    db 0
seed:     dw 12345
c256:     dw 256
c127:     dw 127
tmp:      dw 0
sine:     times 256 db 0
pal:      times 768 db 0
xs:       times NSTARS dw 0
ys:       times NSTARS dw 0
zs:       times NSTARS dw 0
```

This is a full demo. It has parts, a clock, transitions and a correct exit. To add
a third part, write two routines and add one line to `parts`. To add music, call a
player routine from `main` one time for each frame.

Real intros usually synchronize to the music, not to the frame counter. The
player knows the current row of the song, and the parts read that row.
[examples/cracktro.asm](../../examples/cracktro.asm) has the same structure, with
four effects and an OPL2 player on the same frame tick. For flow charts of that
intro, refer to [How a cracktro works](07-cracktro.md).

## 19. Going faster

When a frame takes too much time, use these methods in this order:

1. **Do less work for each pixel.** Six instructions for each of 64000 pixels are
   384000 instructions for each frame. At 70 frames each second, this is 27
   million instructions each second. Always examine the inner loop first.
2. **Move constant work out of the loop.** If a value depends only on `y`,
   calculate it in the row loop. If it depends only on the frame, calculate it
   above the row loop. For example, `examples/plasma.asm` makes a table of 320
   entries for the x wave one time for each frame. Then it adds one byte for each
   pixel.
3. **Replace arithmetic with tables.** One `xlat` or one `mov al, [bx+si]` can
   replace a multiply, a divide, a square root or a sine.
4. **Use the string instructions.** `stosb`/`movsw` store data and increase the
   pointer. With `rep`, they also do the loop. `lodsb` does the same for reads.
   `rep movsw` is the fastest memory copy on a 286, and `rep movsd` is the
   fastest on a 386.
5. **Unroll the loop.** Put `%rep 4` around the body of an inner loop. This
   removes three quarters of the loop overhead. If you unroll a full row of 320
   pixels, there is almost no overhead, but the code is larger.
6. **Decrease the resolution.** Render 160×100 and double the pixels when you
   copy them. As an alternative, render each second row and copy it two times.
   Many well-known effects (fire, plasma, tunnels) used this method.
7. **Change only the necessary pixels.** A starfield can erase and draw
   individual pixels and not clear 64000 bytes. Copper bars change no pixels.

Measure the speed. Do not guess:

```
./asm-emu run -headless -max-insns 20000000 -stats lesson11.asm
./asm-emu run -speed 8 lesson11.asm      # would it have run on a 286?
```

## 20. Size coding

Many intros have a size limit: 4096 bytes, 1024 bytes or 256 bytes. A `.COM` file
has no header. Thus, the size of the file is the size of the code and data. These
methods decrease the size:

- **Exit with `ret`** (1 byte), not with `mov ax,4C00h` / `int 21h` (5 bytes).
- **Exit with `int 20h`** (2 bytes) if you cannot use `ret`.
- **Set mode 13h in four bytes**: `mov al, 13h` / `int 10h`. `AH` is already 0
  when DOS starts your program.
- **Use `push 0A000h` / `pop es`** (4 bytes), not `mov ax, 0A000h` / `mov es, ax`
  (5 bytes). `push cs` / `pop ds` (2 bytes) resets `DS`.
- **Use `AL`/`AX` where possible.** Many instructions have a short form for the
  accumulator. `xchg ax, reg` and 16-bit `inc reg` are one byte each.
- **Use `xor ax, ax`** (2 bytes), not `mov ax, 0` (3 bytes). A `cwd` after it also
  sets `DX` to zero.
- **Use the flags that you already have.** `jcxz`, `loop`, `salc` and `sbb al, al`
  (changes `CF` into 0 or −1) can replace comparisons.
- **Use `xlat`.** It does a table lookup in one byte.
- **Let bytes wrap** and do not use a mask. `inc al` goes from 255 to 0 with no
  added code.
- **Use memory that is already there.** The PSP has 128 free bytes at offset 80h.
  The unused BIOS data and the full segment above your code are also free.
- **Calculate data and do not store it.** A sine table of 256 bytes uses 256 bytes
  as `db`, but approximately 40 bytes as FPU code.

`memories` is an intro of 256 bytes with more than one effect. It is in the corpus
that tests this emulator. When you understand the listings in this guide,
disassemble it and study it.

---

[← Part 4 — Sound](04-sound.md) · [Contents](README.md) · [How a cracktro works →](07-cracktro.md)
