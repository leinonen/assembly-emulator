; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Starfield with Perspective Projection
; 200 stars, depth-based brightness
;
; Memory layout in segment 0x7000:
; Offset 0-1199: Star data (200 stars × 6 bytes: X, Y, Z as words)
;
; The stars are drawn in a back buffer in segment 0x8000. A copy to the screen
; follows, so the screen never shows a picture that is not complete.

STARS_END equ 200*6

section .data
; PRNG seed (persisted across function calls)
prng_seed: dw 12345

section .text
start:
    ; Set VGA Mode 13h (320x200, 256 colors)
    mov ax, 0x13
    int 0x10

    ; Set up grayscale palette: color 0 is black, colors 1-16 are the
    ; shades 0-15 (the DAC index increments after each RGB triple)
    mov dx, 0x3C8
    xor ax, ax
    out dx, al
    inc dx              ; DX = 0x3C9
    out dx, al  ; R
    out dx, al  ; G
    out dx, al  ; B
    mov cx, 16
palette_loop:
    out dx, al  ; R
    out dx, al  ; G
    out dx, al  ; B
    inc ax      ; Increment brightness
    loop palette_loop

    ; DS = ES = star data segment
    mov ax, 0x7000
    mov ds, ax
    mov es, ax

    ; Initialize stars with random positions
    xor di, di          ; Start at offset 0
    mov cx, 200         ; 200 stars for better coverage
init_loop:
    call prng
    stosw               ; X (0-255)
    call prng
    stosw               ; Y (0-255)
    call prng
    add ax, 128
    stosw               ; Z (128-383)
    loop init_loop

    ; ES = back buffer from here on
    mov ax, 0x8000
    mov es, ax

main_loop:
    ; Clear the back buffer to black
    xor di, di
    xor ax, ax
    mov cx, 32000   ; 64000 bytes / 2
    rep stosw

    ; ---- Render all stars with perspective ----
    xor si, si      ; Start at offset 0

star_loop:
    mov bx, [si+4]      ; BX = Z (128-383)

    ; Perspective projection from center
    ; screen_x = 160 + (X - 128) * 160 / Z
    ; X range is 0-255, centered at 128
    ; Focal length 160: at Z=128 the offset is -160 to 158, always on screen
    lodsw               ; AX = X
    sub ax, 128
    imul ax, ax, 160
    cwd
    idiv bx
    mov cx, ax          ; CX = screen_x - 160

    ; screen_y = 100 + (Y - 128) * 160 / Z
    lodsw               ; AX = Y
    sub ax, 128
    imul ax, ax, 160
    cwd
    idiv bx
    add ax, 100
    cmp ax, 200         ; unsigned: also skips negative Y
    jae next_star

    ; Calculate offset: Y * 320 + X
    imul di, ax, 320
    add di, cx

    ; Calculate brightness from Z (closer = brighter)
    ; 24 - (Z/16): Z=128 → 16, Z=383 → 1
    shr bx, 4
    mov al, 24
    sub al, bl
    mov [es:di+160], al

next_star:
    lodsw               ; Skip Z
    cmp si, STARS_END
    jb star_loop

    ; ---- Copy the back buffer to the screen ----
    push ds
    push es
    push es
    pop ds              ; DS = back buffer
    mov ax, 0xA000
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 16000       ; 64000 bytes / 4
    rep movsd
    pop es
    pop ds

    ; ---- Move stars forward (decrease Z), wrap if behind camera ----
    xor si, si

move_loop:
    mov ax, [si+4]      ; Z is at offset +4 (after X and Y)
    sub ax, 4           ; Movement speed

    ; Check if behind camera
    cmp ax, 128
    jge store_z

    ; Star wrapped - generate new random position
    call prng
    mov [si], ax        ; Store new X
    call prng
    mov [si+2], ax      ; Store new Y

    ; Reset Z to a random far depth (320-383) so stars don't respawn in a plane
    call prng
    shr ax, 2
    add ax, 320

store_z:
    mov [si+4], ax
    add si, 6           ; Next star (X=2, Y=2, Z=2 bytes)
    cmp si, STARS_END
    jb move_loop

    ; ---- Delay to slow down animation ----
    mov dl, 10
delay_outer:
    mov cx, 0x8000
delay_inner:
    nop
    loop delay_inner
    dec dl
    jnz delay_outer

    ; Check for ESC key
    mov ah, 1
    int 0x16
    jz main_loop

    xor ah, ah
    int 0x16
    cmp al, 27  ; ESC key
    jne main_loop

    ; Return to text mode
    mov ax, 0x03
    int 0x10

    ret         ; .COM exit: returns to the INT 20h at PSP:0000

; PRNG: 16-bit xorshift (period 65535, all bits of good quality)
; Output: AX = random byte (0-255). Changes BX.
prng:
    mov ax, [cs:prng_seed]
    mov bx, ax
    shl bx, 7
    xor ax, bx          ; x ^= x << 7
    mov bx, ax
    shr bx, 9
    xor ax, bx          ; x ^= x >> 9
    xor ah, al          ; x ^= x << 8
    mov [cs:prng_seed], ax

    xor al, ah          ; fold both halves into the returned byte
    xor ah, ah
    ret
