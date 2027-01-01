; Spiky twister: a swaying column of organic spikes with a specular light.
; After spiky_twister.c from demofx, rebuilt for size and speed.
;
;  - The cross-section repeats every 1/7 turn, so each row needs only one
;    32-step radius profile: a sum of seven cos^3 bumps.
;  - Each row is drawn from the centre outwards, one flat run per step. Only
;    steps that reach a new extreme x are visible, so there is no z-buffer.
;  - The differences between neighbouring radii tilt the normal. Its two
;    angles index a 256x256 light map.
;  - The picture has 100 rows. The blit shows each one twice, and moves the
;    second copy halfway to the next row to keep the edges smooth.
;
; Press a key to quit.
org 100h
bits 16
cpu 386

STEP    equ 293                 ; 1/224 turn (32 steps in each of 7 lobes)
REACH   equ 64                  ; steps drawn on each side of the centre
COLUMNS equ 7

section .text
start:
    mov ax, 0x13
    int 0x10

    ; ---- palette: blue, then white highlights ----
    mov dx, 0x3C8
    xor ax, ax
    out dx, al
    inc dx
    xor cx, cx
.palette:
    mov bx, cx
    sub bx, 72
    jns .bright
    xor bx, bx
.bright:
    mov ax, cx
    shr ax, 2
    call .channel               ; red
    mov ax, cx
    shr ax, 3
    call .channel               ; green
    mov ax, cx
    call .channel               ; blue
    inc cl
    jnz .palette
    jmp .tables
.channel:
    add ax, bx
    cmp ax, 63
    jbe .dac
    mov al, 63
.dac:
    out dx, al
    ret

    ; ---- cosine: 4096 words. bump: 256 words of max(cos, 0)^3 ----
.tables:
    finit
    mov di, cosine
.cosine:
    mov [now], cx
    fild word [now]
    fmul dword [rad4096]
    fcos
    fmul dword [k32767]
    fistp word [di]
    inc di
    inc di
    inc cx
    cmp cx, 4096
    jne .cosine

    mov di, bump
    xor bx, bx
.bump:
    call cos
    test ax, ax
    jns .positive
    xor ax, ax
.positive:
    mov cx, ax
    imul cx
    mov ax, dx
    imul cx
    imul ax, dx, 3
    shr ax, 1
    stosw
    inc bh
    jnz .bump

    ; ---- light map: BL = angle around the column, BH = vertical tilt ----
    mov ax, cs
    add ah, 0x10
    mov fs, ax
    xor di, di
.light:
    mov ax, di
    mov bh, ah
    call cos
    mov cx, ax
    sub bh, 64
    call cos                    ; sine of the tilt
    mov bp, ax
    sar bp, 2
    mov ax, di
    mov bh, al
    add bh, 20                  ; the light comes from the left
    call cos
    imul cx
    add bp, dx                  ; BP = N.L, at most 18317
    jns .lit
    xor bp, bp
.lit:
    mov ax, bp
    shr ax, 2
    sub ax, bp
    sub ax, bp                  ; -1.75 * N.L. The sign goes away below
    mov cx, 5                   ; (N.L)^32 makes the highlight
.square:
    imul ax
    add ax, ax
    adc dx, dx
    mov ax, dx
    loop .square
    shr bp, 8
    mov al, ah
    xor ah, ah
    add ax, bp
    add al, 6                   ; ambient
    mov [fs:di], al
    inc di
    jnz .light

    mov [now], di
    mov ax, cs
    add ah, 0x20
    mov es, ax                  ; back buffer

; ----------------------------------------------------------------
main_loop:
    xor di, di
    xor eax, eax
    mov cx, 8080                ; one spare row above the picture
    rep stosd

    ; The steps are at rot + k*STEP. Find the one next to the centre line.
    mov ax, 536
    mul word [now]
    mov cx, 32*STEP
    div cx
    xchg ax, dx
    xor dx, dx
    mov cx, STEP
    div cx                      ; AX = steps, DX = angle of the centre step
    neg ax
    add ax, 96
    add ax, ax
    mov [first], ax

    mov si, -REACH*2
    mov bx, dx
    sub bx, REACH*STEP
.angle:
    mov [angles + si], bx
    push bx
    sub bh, 64
    call cos
    pop bx
    sar ax, 7
    mov [sines + si], ax
    add bx, STEP
    inc si
    inc si
    cmp si, REACH*2
    jle .angle

    mov word [y], -1
    call profile                ; the slope of row 0 needs the row above
.row:
    inc word [y]
    call profile

    ; centre = 160 + 56*cos(a) + 28*cos(b)
    imul bx, [now], 328
    imul ax, [y], 521
    add bx, ax
    call cos
    mov bp, ax
    sar bp, 1
    imul bx, [now], -209
    imul ax, [y], 271
    add bx, ax
    call cos
    sar ax, 2
    add ax, bp                  ; +-24575
    mov dx, 224
    imul dx                     ; +-84
    add dx, 320 + 160
    mov bx, [y]
    add bx, bx
    mov [centres + bx], dx
    mov [centres + bx + 2], dx  ; the last row has no next row
    imul bp, [y], 320
    add bp, dx

; %1 = 1: right side, -1: left side. BP = address of the centre pixel,
; DI = next pixel to draw, SI = step*2.
%macro SIDE 1
    mov di, bp
%if %1 > 0
    xor si, si
%else
    dec di
    std
    mov si, -2
%endif
    mov bx, [first]
%%step:
    mov ax, [radius + bx + si]
    imul word [sines + si]
    add dx, bp
    sub dx, di
%if %1 < 0
    neg dx
%endif
    jle %%hidden
    mov cx, dx
    mov bx, [normal + bx + si]
    add bl, [angles + si + 1]
    mov al, [fs:bx]
    rep stosb
    mov bx, [first]
%%hidden:
    add si, 2*%1
    cmp si, REACH*2*%1
    jne %%step
%endmacro
    SIDE 1
    SIDE -1
    cld

    cmp word [y], 99
    jne .row

    ; ---- vsync and blit ----
    inc word [now]
    mov dx, 0x3DA
.vs_a:
    in al, dx
    test al, 8
    jnz .vs_a
.vs_b:
    in al, dx
    test al, 8
    jz .vs_b
    push es
    push es
    push 0xA000
    pop es
    pop ds
    mov si, 320
    xor di, di
    mov bx, centres
.blit:
    mov cx, 80
    rep movsd
    mov ax, [cs:bx]
    inc bx
    inc bx
    sub ax, [cs:bx]
    sar ax, 1                   ; half the way to the next row
    push si
    lea si, [si - 320]
    add si, ax
    mov cx, 80
    rep movsd
    pop si
    cmp si, 320*101
    jne .blit
    push cs
    pop ds
    pop es

    mov ah, 1
    int 0x16
    jz main_loop
    xor ah, ah
    int 0x16
    mov ax, 3
    int 0x10
    ret                         ; .COM exit: returns to the INT 20h at PSP:0000

; ---- AX = cos(BX) * 32767. BX is a 16-bit angle and keeps its value ----
cos:
    push bx
    shr bx, 3
    and bl, 0xFE
    mov ax, [cosine + bx]
    pop bx
    ret

; ----------------------------------------------------------------
; Radii (8.8) and normals of row [y]. The radii of the row above are still
; in the buffer and give the vertical slope.
; ----------------------------------------------------------------
profile:
    push es
    push ds
    pop es
    mov di, sum
    mov eax, 24*256*0x10001     ; half of the base radius: it is added twice
    mov cx, 32
    rep stosd

    mov si, columns
.column:
    mov bx, [now]
    imul bx, bx, 149
    lodsw
    add bx, ax                  ; vertical phase
    lodsw
    imul ax, [y]
    add bx, ax
    lodsb
    cbw
    mov di, ax                  ; first step of the bump
    shr bx, 8
    add bx, bx
    mov cx, [bump + bx]
    test cx, cx
    jz .flat
%assign i 0
%rep 16
    mov ax, [bump + ((i*8 + 192) & 255)*2]
    imul cx
    add [sum + di + i*2], dx
%assign i i+1
%endrep
.flat:
    cmp si, columns + COLUMNS*5
    jne .column

    mov bp, [sum + 31*2]        ; previous radius
    add bp, [sum + 63*2]
    xor si, si
.step:
    mov ax, [sum + si]
    add ax, [sum + si + 64]
    mov dx, ax
    sub dx, [radius + si]
    shl dx, 4                   ; DH = tilt
    mov cx, bp
    mov bp, ax
    sub cx, ax
    sar cx, 4
    mov dl, cl                  ; DL = turn
    mov [radius + si], ax
    mov [normal + si], dx
    inc si
    inc si
    cmp si, 64
    jne .step

    mov si, radius              ; repeat both around the column
    mov di, radius + 64
    mov cx, 65
    rep movsd
    mov si, normal
    mov di, normal + 64
    mov cx, 65
    rep movsd
    pop es
    ret

section .data
rad4096 dd 0.00153398079
k32767  dd 32767.0
; vertical phase, phase per row, first step*2
%macro COL 3
    dw %1, %2
    db %3 * 2
%endmacro
columns:
    COL 0, 2621, 24
    COL 28162, 3015, 31
    COL 13559, 2097, 17
    COL 50066, 3408, 4
    COL 6258, 2359, 20
    COL 40678, 2884, 1
    COL 57367, 1835, 14

section .bss
now     resw 1
y       resw 1
first   resw 1
centres resw 101
sum     resw 64
        resw REACH
sines   resw REACH + 1
        resw REACH
angles  resw REACH + 1
radius  resw 32 + 130
normal  resw 32 + 130
bump    resw 256
cosine  resw 4096
