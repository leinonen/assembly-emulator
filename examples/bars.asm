; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Color Bars
; Displays vertical color bars across the screen

section .text
    ; Set VGA Mode 13h
    mov ax, 13h
    int 10h

    ; Set ES to VGA segment
    mov ax, 0xA000
    mov es, ax

    ; Draw 16 vertical bars (20 pixels wide each = 320 total)
    ; The bars fill each row exactly, so DI just runs on into the next row
    xor di, di
    mov bl, 200        ; Rows left

row_loop:
    xor ax, ax         ; AL = color (0-15)

bar_loop:
    mov cx, 20         ; 20 pixels of the current color
    rep stosb
    inc ax             ; Next color
    cmp al, 16
    jb bar_loop

    dec bl
    jnz row_loop

    ret                ; .COM exit: returns to the INT 20h at PSP:0000
