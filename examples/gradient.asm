; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Smooth Gradient Demo
; Creates a full 256-color palette and displays a smooth gradient

    ; Set video mode 13h
    mov ax, 0x0013
    int 0x10

    ; Set ES to VGA segment
    mov ax, 0xA000
    mov es, ax

    ; --- Create 256-color gradient palette from black to white ---
    mov dx, 0x03C8      ; DAC Write Index
    xor al, al          ; Start at palette index 0
    out dx, al
    inc dx              ; DX = 0x03C9 (DAC Data port)
    xor bx, bx          ; BL = color counter (0-255)

palette_loop:
    mov al, bl
    shr al, 2           ; Divide by 4 to get 0-63 range
    out dx, al          ; Red
    out dx, al          ; Green
    out dx, al          ; Blue

    inc bl
    jnz palette_loop    ; Wraps to 0 after 255

    ; --- Fill screen with smooth gradient ---
    ; Each row uses the next palette color
    xor di, di
    xor ax, ax          ; AL = color index

row_loop:
    mov cx, 320         ; Fill one row (320 pixels) with current color
    rep stosb
    inc ax
    cmp al, 200         ; Only 200 rows
    jne row_loop

    ret                 ; .COM exit: returns to the INT 20h at PSP:0000
