; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Classic Fire Effect - Double Buffered (Demoscene Style)
section .text
    ; Set VGA Mode 13h
    mov ax, 0x13
    int 0x10

    ; Set up fire palette (256 colors) - smooth black → red → orange → yellow → white
    mov dx, 0x3C8
    xor al, al
    out dx, al
    inc dx                ; DX = 0x3C9

    ; Colors 0-63: Black to red (red: 0 → 63)
    mov cx, 64
    xor bx, bx            ; Runs on through all ramps: the DAC keeps 6 bits
pal_black_to_red:
    mov al, bl            ; Red: 0-63
    out dx, al
    xor al, al
    out dx, al            ; Green = 0
    out dx, al            ; Blue = 0
    inc bx
    loop pal_black_to_red

    ; Colors 64-127: Red to orange (red=63, green: 0 → 63)
    mov cx, 64
pal_red_to_orange:
    mov al, 63
    out dx, al            ; Red = 63
    mov al, bl            ; Green: 0-63
    out dx, al
    xor al, al
    out dx, al            ; Blue = 0
    inc bx
    loop pal_red_to_orange

    ; Colors 128-191: Orange to yellow (red=63, green=63, blue: 0 → 63)
    mov cx, 64
pal_orange_to_yellow:
    mov al, 63
    out dx, al            ; Red = 63
    out dx, al            ; Green = 63
    mov al, bl            ; Blue: 0-63
    out dx, al
    inc bx
    loop pal_orange_to_yellow

    ; Colors 192-255: Yellow to white (all at 63, stay bright)
    mov al, 63
    mov cx, 64*3
pal_yellow_to_white:
    out dx, al
    loop pal_yellow_to_white

    ; Set DS and ES to back buffer segment for rendering (0x7000)
    ; This is our off-screen buffer in regular RAM (64000 bytes)
    mov ax, 0x7000
    mov ds, ax
    mov es, ax

    ; PRNG seed
    mov bp, 0x5678

    ; Clear screen
    xor di, di
    mov cx, 32000
    xor ax, ax
    rep stosw

; Main loop
main_loop:
    ; Step 1: Fill bottom TWO lines with random hot pixels and black specks
    ; Lines 198 and 199 are adjacent, so one loop fills both
    mov di, 63360
    mov cx, 640
fill_source:
    ; PRNG
    mov ax, bp
    shl ax, 7
    xor bp, ax
    mov ax, bp
    shr ax, 9
    xor bp, ax
    mov ax, bp

    ; High intensity for fire source (192-255)
    or al, 0xC0

    ; Black speck if the top two random bits are both set (1 in 4)
    cmp ah, 0xC0
    jb write_source
    xor al, al

write_source:
    stosb
    loop fill_source

    ; Step 2: Classic fire propagation with 4-point averaging
    ; Process from line 197 down to 0 (lines 198-199 are the heat source)
    ; Each line has pixels x = 1 to 318: the edges are skipped
    mov di, 197*320 + 1
    xor dx, dx            ; DH = 0: DX is the zero-extended pixel in DL

propagate_lines:
    mov cx, 318

propagate_pixels:
    ; Average 4 pixels: [x-1,y+1], [x,y+1], [x+1,y+1], [x,y+2]
    movzx ax, byte [di+319]
    mov dl, [di+320]
    add ax, dx
    mov dl, [di+321]
    add ax, dx
    mov dl, [di+640]
    add ax, dx

    ; Divide by 4
    shr ax, 2

    ; Apply decay (cool down by 1)
    jz write_pixel
    dec ax

write_pixel:
    stosb
    loop propagate_pixels

    ; From x = 319 to x = 1 of the line above; borrows after line 0
    sub di, 638
    jnc propagate_lines

check_key:
    ; Check for ESC key (non-blocking check)
    mov ah, 0x01
    int 0x16
    jz do_flip      ; No key pressed, continue

    mov ah, 0x00
    int 0x16
    cmp al, 0x1B
    je exit_program

do_flip:
    ; Wait for VBlank - this will block until next frame
    ; Ensures smooth 60 FPS animation without tearing
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs222a:
    in al, dx
    test al, 8
    jnz .vs222a
.vs222b:
    in al, dx
    test al, 8
    jz .vs222b

    ; DOUBLE BUFFER FLIP: Copy complete back buffer to VGA memory
    ; This is the classic demoscene technique - atomic page flip!
    ; Source: back buffer (DS is already set to this)
    xor si, si

    ; Dest: VGA memory
    mov ax, 0xA000
    mov es, ax
    xor di, di

    ; Copy 64000 bytes (320x200)
    mov cx, 32000          ; 64000 / 2 = 32000 words
    rep movsw

    ; Restore ES to back buffer for next frame rendering
    push ds
    pop es

    jmp main_loop

exit_program:
    ret                         ; .COM exit: returns to the INT 20h at PSP:0000
