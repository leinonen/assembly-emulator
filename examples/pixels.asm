; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Simple pixel test for Mode 13h
; Writes a few colored pixels to verify VGA works

section .text
    ; Set VGA Mode 13h (320x200, 256 colors)
    mov ax, 13h
    int 10h

    ; Set ES to VGA segment
    mov ax, 0A000h
    mov es, ax

    ; VGA offset = y * 320 + x
    mov byte [es:10*320+10], 4     ; Red pixel at (10, 10)
    mov byte [es:10*320+20], 1     ; Blue pixel at (20, 10)
    mov byte [es:10*320+30], 2     ; Green pixel at (30, 10)
    mov byte [es:10*320+40], 15    ; White pixel at (40, 10)

    ret                ; .COM exit: returns to the INT 20h at PSP:0000
