; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Fill entire screen with color
section .text
    ; Set VGA Mode 13h
    mov ax, 13h
    int 10h

    ; Set ES to VGA segment (0xA000)
    mov ax, 0xA000
    mov es, ax

    ; Fill entire screen (320x200 = 64000 pixels)
    xor di, di          ; Start at offset 0
    mov cx, 32000       ; 32000 words = 64000 bytes
    mov ax, 0x0F0F      ; Color 15 (white) in both bytes
    rep stosw            ; Fill screen

    xor ah, ah          ; Wait for a key
    int 0x16

    ret                 ; .COM exit: returns to the INT 20h at PSP:0000
