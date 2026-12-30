; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; FPU Plasma - sine table generated at runtime via x87 FPU
; Demonstrates: FSIN, FISTP, FLDPI, FIDIV, FIMUL, FIADD, FLD ST(i)

section .data
val_127    dw 127
val_128    dw 128

; 256-entry byte sine table (populated by FPU at startup)
sine_table:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

section .text
start:
    mov ax, 0x13
    int 0x10

    ; ==================================================
    ; Build sine_table[i] = round(sin(i*2pi/256)*127+127)
    ; ==================================================
    finit

    fldpi                   ; ST0=pi
    fidiv word [val_128]    ; ST0=step=pi/128=2pi/256

    fldz                    ; ST0=0(angle), ST1=step

    mov di, sine_table
    mov cx, 256

gen_loop:
    fld st0                 ; ST0=angle, ST1=angle, ST2=step
    fsin                    ; ST0=sin,   ST1=angle, ST2=step
    fimul word [val_127]    ; ST0=sin*127
    fiadd word [val_127]    ; ST0=result, ST1=angle, ST2=step
    fistp word [di]         ; the next entry overwrites the high byte
    inc di

    fadd st1                ; angle += step
    loop gen_loop

    ; ==================================================
    ; Rainbow palette (R/G/B from sine table with offsets)
    ; ==================================================
    mov dx, 0x3C8
    xor al, al
    out dx, al
    inc dx              ; DX = 0x3C9
    mov bx, sine_table      ; XLAT base (the index in AL wraps at 256 for free)
    xor cx, cx
pal_loop:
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
    jnz pal_loop            ; wraps to 0 after 255

    xor bp, bp              ; BP = frame counter (incremented by 3 each frame)

main_loop:
    mov ax, 0x7000
    mov es, ax
    mov fs, ax              ; source segment for the blit
    xor di, di
    xor si, si              ; SI = y (0..199)

y_loop:
    ; wave2 = sine[(y + y/2 + frame*3) & 0xFF], constant along a row -> DL
    mov ax, si
    shr ax, 1
    add ax, si              ; ax = y + y/2
    add ax, bp
    add ax, bp
    add ax, bp              ; + frame*3
    xlat
    mov dl, al

    xor cx, cx              ; CX = x (0..319)

x_loop:
    ; wave1 = sine[(x + x/2 + frame*2) & 0xFF] -> DH
    mov ax, cx
    shr ax, 1
    add ax, cx              ; ax = x + x/2
    add ax, bp
    add ax, bp              ; + frame*2
    xlat
    mov dh, al

    ; wave3 = sine[(x + y + frame) & 0xFF]
    mov ax, cx
    add ax, si
    add ax, bp
    xlat
    ; final: al = wave3 + wave1 + wave2
    add al, dh
    add al, dl
    stosb

    inc cx
    cmp cx, 320
    jl x_loop

    inc si
    cmp si, 200
    jl y_loop

    add bp, 3               ; Advance frame counter

    ; VBlank sync, then blit backbuffer → VGA
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs184a:
    in al, dx
    test al, 8
    jnz .vs184a
.vs184b:
    in al, dx
    test al, 8
    jz .vs184b

    xor si, si
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 32000
    rep fs movsw

    ; Key check
    mov ah, 0x01
    int 0x16
    jz main_loop

    mov ah, 0x00
    int 0x16
    cmp al, 27
    jne main_loop

    ret                     ; .COM exit: returns to the INT 20h at PSP:0000
