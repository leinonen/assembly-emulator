; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Classic Plasma - Simple and effective

section .data
sine_table:
    db 127, 130, 133, 136, 139, 143, 146, 149, 152, 155, 158, 161, 164, 167, 170, 173
    db 176, 179, 182, 184, 187, 190, 193, 195, 198, 200, 203, 205, 208, 210, 213, 215
    db 217, 219, 221, 224, 226, 228, 229, 231, 233, 235, 236, 238, 239, 241, 242, 244
    db 245, 246, 247, 248, 249, 250, 251, 251, 252, 253, 253, 254, 254, 254, 254, 254
    db 255, 254, 254, 254, 254, 254, 253, 253, 252, 251, 251, 250, 249, 248, 247, 246
    db 245, 244, 242, 241, 239, 238, 236, 235, 233, 231, 229, 228, 226, 224, 221, 219
    db 217, 215, 213, 210, 208, 205, 203, 200, 198, 195, 193, 190, 187, 184, 182, 179
    db 176, 173, 170, 167, 164, 161, 158, 155, 152, 149, 146, 143, 139, 136, 133, 130
    db 127, 124, 121, 118, 115, 111, 108, 105, 102, 99, 96, 93, 90, 87, 84, 81
    db 78, 75, 72, 70, 67, 64, 61, 59, 56, 54, 51, 49, 46, 44, 41, 39
    db 37, 35, 33, 30, 28, 26, 25, 23, 21, 19, 18, 16, 15, 13, 12, 10
    db 9, 8, 7, 6, 5, 4, 3, 3, 2, 1, 1, 0, 0, 0, 0, 0
    db 0, 0, 0, 0, 0, 0, 1, 1, 2, 3, 3, 4, 5, 6, 7, 8
    db 9, 10, 12, 13, 15, 16, 18, 19, 21, 23, 25, 26, 28, 30, 33, 35
    db 37, 39, 41, 44, 46, 49, 51, 54, 56, 59, 61, 64, 67, 70, 72, 75
    db 78, 81, 84, 87, 90, 93, 96, 99, 102, 105, 108, 111, 115, 118, 121, 124

wave1: times 320 db 0

section .text
start:
    mov ax, 0x13
    int 0x10

    ; Smooth rainbow palette using sine table
    mov dx, 0x3C8
    xor al, al
    out dx, al
    inc dx              ; DX = 0x3C9
    mov bx, sine_table      ; XLAT base (the index in AL wraps at 256 for free)
    xor cx, cx
pal:
    ; Red component: sin(i)
    mov al, cl
    xlat
    shr al, 2           ; scale to 0-63
    out dx, al

    ; Green component: sin(i + 85)
    mov al, cl
    add al, 85
    xlat
    shr al, 2
    out dx, al

    ; Blue component: sin(i + 170)
    mov al, cl
    add al, 170
    xlat
    shr al, 2
    out dx, al

    inc cl
    jnz pal            ; wraps to 0 after 255

    xor bp, bp

main_loop:
    ; Wave 1 depends only on X and time: build a 320-entry row table once
    ; per frame.  wave1[x] = sin(x + x/2 + time*2)
    xor di, di              ; DI = X
    mov dx, bp
    add dx, bp              ; time * 2
w1_loop:
    mov ax, di
    shr ax, 1
    add ax, di              ; X + X/2
    add ax, dx
    xlat
    mov [wave1+di], al
    inc di
    cmp di, 320
    jl w1_loop

    ; Render to backbuffer at 0x7000:0
    mov ax, 0x7000
    mov es, ax
    mov fs, ax              ; source segment for the blit
    xor di, di
    xor cx, cx              ; CX = Y

y_loop:
    push cx

    ; Wave 3: sin(x + y + time) -- index just increments with X, keep it in DL
    mov dx, cx
    add dx, bp

    ; Wave 2 is constant along a row: sin(y + y/2 + time*3) -> DH
    mov ax, cx
    shr ax, 1
    add ax, dx              ; Y/2 + (Y + time)
    add ax, bp
    add ax, bp              ; + time * 2
    xlat
    mov dh, al

    mov si, wave1
    mov cx, 320
x_loop:
    mov al, dl
    xlat                    ; wave 3
    add al, [si]            ; + wave 1 for this X
    inc si
    add al, dh              ; + wave 2
    stosb
    inc dl
    loop x_loop

    pop cx
    inc cx
    cmp cx, 200
    jl y_loop

    ; Wait for VBlank
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs138a:
    in al, dx
    test al, 8
    jnz .vs138a
.vs138b:
    in al, dx
    test al, 8
    jz .vs138b

    ; Copy backbuffer to VGA memory
    xor si, si
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 32000       ; 64000 bytes / 2 = 32000 words
    rep fs movsw

    add bp, 3               ; Increment by 3 to make movement more visible

    ; Check for key
    mov ah, 0x01
    int 0x16
    jz main_loop

    mov ah, 0x00
    int 0x16
    cmp al, 27
    jne main_loop

    mov ax, 0x03
    int 0x10
    ret                     ; .COM exit: returns to the INT 20h at PSP:0000
