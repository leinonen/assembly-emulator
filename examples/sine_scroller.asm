; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Sine Scroller Demo
; Text scrolling along a sine wave with actual character rendering
; Uses CP437 font data for readable text

section .data
; Sine lookup table (256 entries, values 0-255)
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

; Scroll message
scroll_msg:
    db "  HELLO WORLD!  THIS IS A SINE SCROLLER...  SCROLLING TEXT ON A WAVE...  USING BIOS ROM FONT! ", 0

section .text
; BIOS font is at F000:A000 (linear address 0xFA000)
FONT_SEG equ 0xF000
FONT_OFF equ 0xA000

; Scroll reset threshold (supports up to 128 character messages)
; -1024 pixels = 128 chars * 8 pixels/char = 0xFC00
SCROLL_RESET equ 0xFC00

start:
    ; Switch to VGA mode 13h
    mov ax, 0x13
    int 0x10

    mov ax, FONT_SEG
    mov fs, ax              ; FS = BIOS font
    mov ax, 0x7000
    mov es, ax              ; ES = back buffer (0x7000)
    mov gs, ax              ; GS = source segment for the blit

    ; BP = scroll_x position
    mov bp, 320

main_loop:
    ; Clear back buffer (blue background)
    xor di, di
    mov ax, 0x0101          ; Blue color (palette index 1)
    mov cx, 32000
    rep stosw

    ; Draw scrolling text characters
    mov si, scroll_msg
    mov bx, bp              ; BX = X of the current pixel column

draw_char_loop:
    lodsb                   ; AL = current character
    test al, al
    jz frame_done

    ; Skip spaces, and characters completely off-screen (X < -7 or X >= 320)
    cmp al, 32
    je skip_char
    lea cx, [bx+7]
    cmp cx, 320+7           ; unsigned, so one compare checks both edges
    jae skip_char

    ; Get font data for this character from BIOS ROM
    ; Font offset = char_code * 16 (BIOS font has all 256 chars)
    push si
    movzx si, al
    shl si, 4
    add si, FONT_OFF        ; FS:SI = font data

    ; Draw 8 columns: all pixels of a column have the same wave offset
    mov dl, 0x80            ; DL = column mask, leftmost pixel first

char_col_loop:
    cmp bx, 320
    jae next_col            ; unsigned: also skips negative X

    ; Y = 84 + (sine[X/2] - 128) * 40 / 128, rounded toward zero
    mov di, bx
    shr di, 1
    mov al, [sine_table+di]
    sub al, 128             ; AL = sine - 128 (now -128 to +127)
    mov ah, 5
    imul ah
    mov cl, 16
    idiv cl                 ; AL = (sine - 128) * 5 / 16
    cbw
    imul di, ax, 320
    lea di, [bx+di+84*320]  ; ES:DI = top pixel of this column

    mov cx, 16
char_row_loop:
    test [fs:si], dl
    jz skip_pixel
    mov byte [es:di], 15    ; White pixel
skip_pixel:
    inc si                  ; Next font row
    add di, 320             ; Next screen row
    loop char_row_loop
    sub si, 16              ; Back to the first font row

next_col:
    inc bx                  ; Next X
    shr dl, 1
    jnz char_col_loop

    pop si
    jmp draw_char_loop      ; BX is already at the next character

skip_char:
    add bx, 8
    jmp draw_char_loop

frame_done:
    ; Update scroll position
    sub bp, 2

    ; Check for wrap (supports up to 128 character messages)
    cmp bp, SCROLL_RESET
    jge no_reset
    mov bp, 320
no_reset:

    ; Wait for VBlank
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs293a:
    in al, dx
    test al, 8
    jnz .vs293a
.vs293b:
    in al, dx
    test al, 8
    jz .vs293b

    ; DOUBLE BUFFER FLIP: Copy back buffer to VGA memory
    push es
    mov ax, 0xA000
    mov es, ax
    xor si, si
    xor di, di

    ; Copy 64000 bytes (320x200)
    mov cx, 32000           ; 64000 / 2 = 32000 words
    rep gs movsw
    pop es

    ; Check for key press
    mov ah, 0x01
    int 0x16
    jz main_loop

    ; Exit
    xor ax, ax
    int 0x16

    mov ax, 0x03
    int 0x10
    ret                     ; .COM exit: returns to the INT 20h at PSP:0000
