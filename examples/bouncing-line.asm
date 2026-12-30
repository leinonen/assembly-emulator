; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Bouncing Line with Bresenham Algorithm
; Two endpoints bounce on screen edges, connected by a line
; Uses double buffering and VSync for smooth animation

section .text
    ; Set VGA mode 13h (320x200, 256 colors)
    mov ax, 0x13
    int 0x10

    ; Set DS and ES to back buffer segment (0x7000)
    ; This is our off-screen buffer in regular RAM (64000 bytes)
    mov ax, 0x7000
    mov ds, ax
    mov es, ax

; Variables live after the 64000 pixels of the back buffer.
; Each velocity is 4 bytes after its position (see move_axis).
X1       equ 64100
Y1       equ 64102
X2       equ 64120
Y2       equ 64122
VEL      equ 4
LINE_END equ 64200          ; offset of the last pixel of the line

    ; Endpoint 1: (50, 50), moves right and down
    mov word [X1], 50
    mov word [Y1], 50
    mov word [X1+VEL], 2
    mov word [Y1+VEL], 3

    ; Endpoint 2: (270, 150), moves left and up
    mov word [X2], 270
    mov word [Y2], 150
    mov word [X2+VEL], -3
    mov word [Y2+VEL], -2

main_loop:
    ; Clear back buffer (black)
    xor di, di
    mov cx, 32000
    xor ax, ax
    rep stosw

    ; Move both endpoints
    mov dx, 319
    mov si, X1
    call move_axis
    mov si, X2
    call move_axis
    mov dx, 199
    mov si, Y1
    call move_axis
    mov si, Y2
    call move_axis

    ; Bresenham's line algorithm, on pixel offsets: y*320 + x
    imul ax, [Y2], 320
    add ax, [X2]
    mov [LINE_END], ax
    imul di, [Y1], 320
    add di, [X1]

    ; dx = abs(x2 - x1), sx = x1 < x2 ? 1 : -1
    mov si, 1
    mov cx, [X2]
    sub cx, [X1]
    jge dx_positive
    neg cx
    neg si
dx_positive:

    ; dy = -abs(y2 - y1), sy = y1 < y2 ? 320 : -320
    mov bp, 320
    mov dx, [Y1]
    sub dx, [Y2]
    jle dy_negative
    neg dx
    neg bp
dy_negative:

    ; DI = offset, SI = sx, BP = sy, CX = dx, DX = dy, BX = err
    mov bx, cx
    add bx, dx              ; err = dx + dy

bres_loop:
    mov byte [di], 15    ; white pixel
    cmp di, [LINE_END]
    je line_done
    mov ax, bx
    add ax, ax              ; e2 = 2 * err

    ; if e2 > dy: err += dy, x += sx
    cmp ax, dx
    jle bres_check_y
    add bx, dx
    add di, si

bres_check_y:
    ; if e2 < dx: err += dx, y += sy
    cmp ax, cx
    jge bres_loop
    add bx, cx
    add di, bp
    jmp bres_loop

line_done:
    ; Check for keypress (non-blocking)
    mov ah, 0x01
    int 0x16
    jnz exit_program       ; Exit on any key

    ; Wait for VBlank - ensures smooth 60 FPS without tearing
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs325a:
    in al, dx
    test al, 8
    jnz .vs325a
.vs325b:
    in al, dx
    test al, 8
    jz .vs325b

    ; DOUBLE BUFFER FLIP: Copy back buffer to VGA memory
    ; Source: back buffer (DS is already set to this)
    xor si, si

    ; Dest: VGA memory
    mov ax, 0xA000
    mov es, ax
    xor di, di

    ; Copy 64000 bytes (320x200)
    mov cx, 32000          ; 64000 / 2 = 32000 words
    rep movsw

    ; Restore ES to back buffer for next frame
    push ds
    pop es

    jmp main_loop

exit_program:
    ; Read the key
    mov ah, 0x00
    int 0x16

    ; Restore text mode
    mov ax, 0x03
    int 0x10

    ret                     ; .COM exit: returns to the INT 20h at PSP:0000

; Move one coordinate by its velocity and bounce at 0 and at DX.
; SI = address of the position
move_axis:
    mov ax, [si]
    add ax, [si+VEL]
    jle .low
    cmp ax, dx
    jl .store
    mov ax, dx
    jmp .bounce
.low:
    xor ax, ax
.bounce:
    neg word [si+VEL]
.store:
    mov [si], ax
    ret
