; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; TV Static Noise - Segment-based version
; Fills the screen with pseudo-random greyscale pixels

section .text
    ; Set VGA Mode 13h
    mov ax, 13h
    int 10h

    ; Set up 256-level greyscale palette
    mov dx, 0x03C8      ; DAC Write Index
    xor al, al
    out dx, al
    inc dx              ; DAC Data port
    xor bx, bx          ; BL = color index

palette_loop:
    mov al, bl
    shr al, 2
    add al, 16
    cmp al, 63
    jbe pal_ok
    mov al, 63
pal_ok:
    out dx, al
    out dx, al
    out dx, al
    inc bl
    jnz palette_loop    ; Wraps to 0 after 255

    ; Set DS and ES to back buffer segment for rendering (0x7000)
    ; This is our off-screen buffer in regular RAM (64000 bytes)
    mov ax, 0x7000
    mov ds, ax
    mov es, ax

    ; Initialize PRNG seeds (BP for seed1, SI for seed2)
    mov bp, 0x7FFF      ; seed1
    mov si, 0xACE1      ; seed2

    ; Main animation loop
frame_loop:
    xor di, di          ; Start at offset 0
    mov cx, 64000       ; 64000 pixels

pixel_loop:
    ; Linear Congruential Generator (LCG)
    ; seed1 = (seed1 * 1103515245 + 12345) & 0xFFFF
    imul bp, bp, 0x4E35 ; Low word of 1103515245
    add bp, 0x3039      ; 12345

    ; Xorshift for seed2
    ; seed2 ^= seed2 << 7
    mov ax, si
    shl ax, 7
    xor si, ax

    ; seed2 ^= seed2 >> 9
    mov ax, si
    shr ax, 9
    xor si, ax

    ; seed2 ^= seed2 << 8 (the shift moves AL into AH)
    mov ax, si
    xor ah, al
    mov si, ax

    ; Combine both PRNGs and write the low byte to the back buffer
    xor ax, bp
    stosb

    loop pixel_loop

    ; Advance seed1 for next frame to ensure different pattern
    ; (the blit below leaves seed2 at SI = 64000)
    add bp, 0x1234

    ; Wait for VBlank - this will block until next frame
    ; This prevents screen tearing by synchronizing with the display
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs96a:
    in al, dx
    test al, 8
    jnz .vs96a
.vs96b:
    in al, dx
    test al, 8
    jz .vs96b

    ; DOUBLE BUFFER FLIP: Copy complete back buffer to VGA memory
    ; Source: back buffer at 0x7000 (DS is already set to this)
    xor si, si

    ; Dest: VGA memory
    mov ax, 0xA000
    mov es, ax
    xor di, di

    ; Copy 64000 bytes (320x200)
    mov cx, 32000      ; 64000 / 2 = 32000 words
    rep movsw

    ; Restore ES to back buffer for next frame
    push ds
    pop es

    ; Check for ESC
    mov ah, 0x01
    int 0x16
    jz frame_loop

    mov ah, 0x00
    int 0x16
    cmp al, 0x1B
    jne frame_loop

    ret                 ; .COM exit: returns to the INT 20h at PSP:0000
