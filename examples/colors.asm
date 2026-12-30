; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Simple Color Test - Set bright colors and display them

section .text
    ; Set video mode 13h
    mov ax, 0x0013
    int 0x10

    ; Set ES to VGA segment
    mov ax, 0xA000
    mov es, ax

    ; Set palette colors 1-4 (the DAC index increments after each RGB triple)
    mov dx, 0x03C8
    mov al, 1
    out dx, al
    inc dx              ; DX = 0x03C9 (DAC Data port)
    mov si, palette
    mov cx, 4*3
    rep outsb

    ; Fill screen with color stripes, 50 rows (8000 words) each
    xor di, di
    mov ax, 0x0101      ; Color 1 in both bytes
fill:
    mov cx, 8000
    rep stosw
    add ax, 0x0101
    cmp al, 5
    jne fill

    ret                 ; .COM exit: returns to the INT 20h at PSP:0000

section .data
palette:
    db 63, 0, 0         ; 1 = BRIGHT RED
    db 0, 63, 0         ; 2 = BRIGHT GREEN
    db 0, 0, 63         ; 3 = BRIGHT BLUE
    db 63, 63, 63       ; 4 = WHITE
