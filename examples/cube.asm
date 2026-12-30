; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; Rotating 3D Wireframe Cube
; 8 vertices, 12 edges, X and Y axis rotation, perspective projection
; Double-buffered animation with VSync

section .data
; 8 cube vertices: (vx, vy, vz) as signed words, range -64..64
cube_verts:
    dw -64, -64, -64
    dw  64, -64, -64
    dw  64,  64, -64
    dw -64,  64, -64
    dw -64, -64,  64
    dw  64, -64,  64
    dw  64,  64,  64
    dw -64,  64,  64

; 12 edges: pairs of vertex numbers, times 4 to index screen_verts
cube_edges:
    db 0*4, 1*4,  1*4, 2*4,  2*4, 3*4,  3*4, 0*4
    db 4*4, 5*4,  5*4, 6*4,  6*4, 7*4,  7*4, 4*4
    db 0*4, 4*4,  1*4, 5*4,  2*4, 6*4,  3*4, 7*4
cube_edges_end:

; Constants
val_127:   dw 127
val_128:   dw 128

; Rotation angles (0..255)
angle_x:   db 0
angle_y:   db 0

; Per-frame trig values (signed, -127..127)
sin_x_val: dw 0
cos_x_val: dw 0
sin_y_val: dw 0
cos_y_val: dw 0

; Projected 2D screen coordinates: 8 * (sx, sy) words = 32 bytes
screen_verts:
    times 8 dw 0, 0

; Offset of the last pixel of the current line
line_end:  dw 0

; Signed sine lookup table (256 bytes: value = sin(i*2pi/256)*127)
sine_table:
    times 256 db 0

section .text
start:
    mov ax, 0x13
    int 0x10

    ; Build sine_table[i] = round(sin(i*2pi/256)*127) using x87 FPU
    finit
    fldpi
    fidiv word [val_128]    ; step = pi/128 = 2pi/256
    fldz                    ; ST0=0 (angle), ST1=step
    mov di, sine_table
    mov cx, 256
bst_loop:
    fld st0                 ; ST0=angle, ST1=angle, ST2=step
    fsin
    fimul word [val_127]
    fistp word [di]         ; the next entry overwrites the high byte
    inc di
    fadd st1                ; angle += step
    loop bst_loop

    mov ax, 0x7000
    mov es, ax
    mov fs, ax              ; source segment for the blit

main_loop:
    ; Clear back buffer
    xor di, di
    xor ax, ax
    mov cx, 32000
    rep stosw

    ; Advance rotation angles (the bytes wrap at 256)
    add byte [angle_y], 2
    inc byte [angle_x]

    ; Sine and cosine of both angles
    mov bx, sine_table      ; XLAT base
    mov al, [angle_y]
    xlat
    cbw
    mov [sin_y_val], ax
    mov al, [angle_y]
    add al, 64
    xlat
    cbw
    mov [cos_y_val], ax
    mov al, [angle_x]
    xlat
    cbw
    mov [sin_x_val], ax
    mov al, [angle_x]
    add al, 64
    xlat
    cbw
    mov [cos_x_val], ax

    ; Transform all 8 vertices: Y rotation, X rotation, perspective projection
    ; Fills screen_verts with (sx, sy) pairs
    mov si, cube_verts
    mov di, screen_verts

tv_loop:
    ; Y rotation: rvx = (vx*cos_y - vz*sin_y) >> 7
    mov cx, [si]
    imul cx, [cos_y_val]
    mov ax, [si+4]
    imul ax, [sin_y_val]
    sub cx, ax
    sar cx, 7               ; CX = rvx

    ; Y rotation: rvz = (vx*sin_y + vz*cos_y) >> 7
    mov bx, [si]
    imul bx, [sin_y_val]
    mov ax, [si+4]
    imul ax, [cos_y_val]
    add bx, ax
    sar bx, 7               ; BX = rvz

    ; X rotation: rvy = (vy*cos_x - rvz*sin_x) >> 7
    mov bp, [si+2]
    imul bp, [cos_x_val]
    mov ax, bx
    imul ax, [sin_x_val]
    sub bp, ax
    sar bp, 7               ; BP = rvy

    ; X rotation: rvz2 = (vy*sin_x + rvz*cos_x) >> 7
    mov ax, [si+2]
    imul ax, [sin_x_val]
    imul bx, [cos_x_val]
    add bx, ax
    sar bx, 7               ; BX = rvz2

    ; Perspective: depth = rvz2 + 400 (keeps all projections within screen bounds)
    add bx, 400

    ; sx = 160 + rvx*200/depth
    imul ax, cx, 200
    cwd
    idiv bx
    add ax, 160
    mov [di], ax

    ; sy = 100 + rvy*200/depth
    imul ax, bp, 200
    cwd
    idiv bx
    add ax, 100
    mov [di+2], ax

    add si, 6
    add di, 4
    cmp si, cube_edges      ; the edges follow the last vertex
    jne tv_loop

    ; Draw all 12 edges with Bresenham's line algorithm, on pixel offsets
    ; (SI = cube_edges here)
de_loop:
    lodsw                   ; AL = vertex A, AH = vertex B
    push si
    movzx bx, al
    movzx si, ah
    add bx, screen_verts    ; BX -> A = (x0, y0)
    add si, screen_verts    ; SI -> B = (x1, y1)

    imul ax, [si+2], 320
    add ax, [si]
    mov [line_end], ax
    imul di, [bx+2], 320
    add di, [bx]

    ; dy = -abs(y1 - y0), sy = y0 < y1 ? 320 : -320
    mov bp, 320
    mov dx, [bx+2]
    sub dx, [si+2]
    jle bres_dy_neg
    neg dx
    neg bp
bres_dy_neg:

    ; dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1
    mov cx, [si]
    mov si, 1
    sub cx, [bx]
    jge bres_dx_pos
    neg cx
    neg si
bres_dx_pos:

    ; DI = offset, SI = sx, BP = sy, CX = dx, DX = dy, BX = err
    mov bx, cx
    add bx, dx              ; err = dx + dy

bres_loop:
    mov byte [es:di], 15    ; white pixel
    cmp di, [line_end]
    je bres_done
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

bres_done:
    pop si
    cmp si, cube_edges_end
    jne de_loop

    ; VBlank sync
    mov dx, 0x3DA
    ; wait for the current vertical retrace to end, then for the next one to start
.vs111a:
    in al, dx
    test al, 8
    jnz .vs111a
.vs111b:
    in al, dx
    test al, 8
    jz .vs111b

    ; Blit back buffer to VGA
    xor si, si
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 32000
    rep fs movsw

    mov ax, 0x7000
    mov es, ax

    ; Check ESC
    mov ah, 1
    int 0x16
    jz main_loop

    xor ah, ah
    int 0x16
    cmp al, 27
    jne main_loop

    mov ax, 0x03
    int 0x10
    ret                     ; .COM exit: returns to the INT 20h at PSP:0000
