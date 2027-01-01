; Ported to NASM syntax: assemble with `asm-emu asm` or run directly.
org 100h
bits 16

; DYNASTY loader - the intro of the group Dynasty, 19 April 1996.
;
; ORIGINAL AUTHORS - this file is a port of their work, not a new program:
;   Code:  Hetero and LKCC [SAC, Dynasty]
;   Music: Jozz [TRSI]
; All rights to the original code, art and music stay with the authors.
; The MIT License of this repository does not apply to this file or to the
; files in the directory examples/dynasty.
;
; There is no original source. This port comes from the disassembly of
; HT-DNS1.EXE, after its two protection layers unpacked it in the emulator:
; https://files.scene.org/view/demos/compilations/lost_found_and_more/cracktro/siedler_2_cracktro.zip
;
; The port has the same picture in each frame and sends the same samples to
; the PC speaker. These are the differences:
;   * It is one .COM file without packers and protection.
;   * It plays only through the PC speaker. The original can also use a Sound
;     Blaster, a Gravis Ultrasound or a DAC on the printer port.
;   * It does not examine the CPU and the display.
;   * The BIOS clock stays correct while the music plays.
; ESC returns to DOS. The option -fast removes the shadow of the stars.
;
; How the picture works (mode 0Dh, 320x200, four bit planes):
;   plane 0   the letters, and 1 in all other pixels
;   plane 1   the star shadow: the same picture, 8 lines lower
;   plane 2   the stars, 24 pictures of 1 bit for each pixel
;   plane 3   the letters with their black outline
; The palette gives the priority: colors 8-15 are text, 4-7 are stars and 2-3
; are shadow. Thus, each layer is only a copy to one plane.

; ---------------------------------------------------------------------------
NFRAMES     equ 24          ; pictures in the star animation
FRAMESIZE   equ 40*198      ; bytes in one picture
ROWS        equ 9           ; height of a letter
PAGEWAIT    equ 288         ; frames that a full page stays
TEXTTOP     equ 40*28       ; screen address of the first text line
FADELEN     equ 16*3        ; palette bytes that mode 0Dh uses

; Text control codes
NL          equ 1           ; new line
PAGE        equ 2           ; wait, then start again at the top

; Sound. The timer interrupt runs once for each output sample. The sample sets
; the width of one speaker pulse, so one pulse can have 64 widths.
DIVISOR     equ 64          ; 1193182/64 = 18643 samples in a second
TICK        equ 372         ; samples in one music tick (50 Hz)
RING        equ 2048        ; sample buffer between the mixer and the interrupt
VOLTABLE    equ RING        ; the volume table follows it in MixSeg
STEPBASE    equ 1556*256    ; STEPBASE/period = sample step, 6.10 fixed point
PAD         equ 764         ; bytes after each sample, so a tick can overrun
MINPERIOD   equ 28
MAXPERIOD   equ 6848

; Sample table, 8 bytes for each instrument
I_END       equ 0           ; dw  end of the sample
I_VOL       equ 2           ; db  volume 0-64
I_SEG       equ 4           ; dw  segment of the data
I_LOOP      equ 6           ; dw  loop length

; Music channel
C_END       equ 0           ; copies of the four sample values
C_VOL       equ 2
C_SEG       equ 4
C_LOOP      equ 6
C_POS       equ 8           ; dd  low word: position, high word: fraction
C_PERIOD    equ 12          ; dw  current period
C_BASE      equ 14          ; dw  period of the last note
C_OLD       equ 16          ; dw  period before this row
C_TICK      equ 18          ; dw  effect routine for the next tick
C_ARP1      equ 20          ; dw  arpeggio periods, or the step of a slide
C_ARP2      equ 22
C_SLIDE     equ 24          ; dw  step of effect 3
C_VIBDEPTH  equ 26          ; dw
C_VIBSPEED  equ 28          ; db
C_VIBPOS    equ 29          ; db
C_PARAM     equ 30          ; db  effect parameter of this row
CHANSIZE    equ 32

; ---------------------------------------------------------------------------
Main:
    cld
    mov eax, [82h]          ; the first option, after the space
    or eax, 20202020h       ; lower case
    cmp eax, '-fas'
    jne .slow
    mov byte [Fast], 1
.slow:
    in al, 21h              ; no keyboard interrupt: the intro polls port 60h
    mov [IrqMask], al
    or al, 2
    out 21h, al

    mov ax, cs              ; memory after this segment
    add ax, 1000h
    mov [FrameSeg], ax      ; three segments with 8 pictures each
    add ax, 3000h
    mov [MixSeg], ax
    add ax, (RING+65*256)/16
    mov [SampleSeg], ax

    mov ah, 9
    mov dx, Banner
    int 21h
    mov cx, 130
.wait:
    call VSync
    loop .wait

    call UnpackFrames
    call InitSound

    ; Fade the text screen to white
    mov ax, 1201h           ; a mode change must not load a new palette
    mov bl, 31h
    int 10h
    mov dx, 3C7h
    xor al, al
    out dx, al
    mov dx, 3C9h
    mov di, SavedPal
    mov cx, 768
    rep insb
    mov si, SavedPal
    mov di, Pal
    mov cx, 768/4
    rep movsd
.towhite:
    mov si, White
    mov cx, 768
    call FadeStep
    pushf
    call VSync
    mov cx, 768
    call SetPal
    popf
    jnz .towhite

    ; Prepare the planes while all colors are white
    mov ax, 0Dh
    int 10h
    mov dx, 3DAh            ; attribute registers: color n = palette entry n
    in al, dx
    mov dx, 3C0h
    mov al, 15
.attr:
    out dx, al
    out dx, al
    dec al
    jnz .attr
    mov al, 20h
    out dx, al

    mov ax, 0A000h
    mov es, ax
    mov ah, 1
    call Plane
    or eax, -1
    xor di, di
    mov cx, 8000/4
    rep stosd
    mov ah, 8               ; a white line at the top and at the bottom
    call Plane
    or eax, -1
    xor di, di
    mov cx, 40/4
    rep stosd
    mov di, 199*40
    mov cx, 40/4
    rep stosd

    call StartSound

Loop1:                      ; one pass for each frame
    call DrawStars
    call TypeText
    cmp byte [Fader], 255
    je .loud
    add byte [Fader], 5
    mov al, [Fader]
    mov [MasterVol], al
.loud:
    call MixTick
    call MixTick
    call VSync
    cmp byte [Visible], 1
    je .keys
    mov si, Colors          ; fade in
    mov cx, FADELEN
    call FadeStep
    jnz .set
    mov byte [Visible], 1
.set:
    mov cx, FADELEN
    call SetPal
    jmp Loop1
.keys:
    in al, 60h
    cmp al, 1               ; ESC
    jne Loop1

FadeOut:                    ; picture to white, music to silence
    call DrawStars
    call TypeText
    call MixTick
    call MixTick
    call VSync
    mov si, White
    mov cx, FADELEN
    call FadeStep
    pushf
    cmp byte [Fader], 0
    je .silent
    sub byte [Fader], 5
    mov al, [Fader]
    mov [MasterVol], al
.silent:
    mov cx, FADELEN
    call SetPal
    popf
    jnz FadeOut

    call StopSound
    mov ax, 3
    int 10h
    mov ax, 1200h           ; normal palette loading again
    mov bl, 31h
    int 10h
    mov ah, 9
    mov dx, Credits
    int 21h
.fromwhite:
    call VSync
    mov si, SavedPal
    mov cx, 768
    call FadeStep
    pushf
    mov cx, FADELEN
    call SetPal
    popf
    jnz .fromwhite
    mov cx, 768
    call SetPal
    mov al, [IrqMask]
    out 21h, al
    mov ax, 4C00h
    int 21h

; ---------------------------------------------------------------------------
; Picture

VSync:
    mov dx, 3DAh
.end:
    in al, dx
    test al, 8
    jnz .end
.start:
    in al, dx
    test al, 8
    jz .start
    ret

Plane:                      ; AH = mask of the planes to write
    mov dx, 3C4h
    mov al, 2
    out dx, ax
    ret

SetPal:                     ; first CX bytes of Pal to the DAC
    mov dx, 3C8h
    xor al, al
    out dx, al
    inc dx
    mov si, Pal
    rep outsb
    ret

; Moves the first CX bytes of Pal one step nearer to the palette at SI.
; Returns NZ if a byte changed.
FadeStep:
    mov di, Pal
    xor ah, ah
.next:
    lodsb
    cmp [di], al
    je .same
    mov ah, 1
    ja .down
    inc byte [di]
    jmp .same
.down:
    dec byte [di]
.same:
    inc di
    loop .next
    test ah, ah
    ret

; Unpacks the 24 pictures. A control byte n of 0-127 has n+1 different bytes
; after it. A negative n has one byte after it, which occurs 1-n times.
UnpackFrames:
    push es
    mov es, [FrameSeg]
    xor bx, bx
.frame:
    mov si, [FrameSrc+bx]
    mov ax, bx              ; BX/2 modulo 8 is the position in the segment
    shr ax, 1
    and ax, 7
    imul di, ax, FRAMESIZE
    mov bp, di
    add bp, FRAMESIZE
.run:
    lodsb
    cbw
    mov cx, ax
    test ax, ax
    js .repeat
    inc cx
    rep movsb
    jmp .more
.repeat:
    neg cx
    inc cx
    lodsb
    rep stosb
.more:
    cmp di, bp
    jb .run
    add bx, 2
    test bx, 15
    jnz .frame
    mov ax, es
    add ax, 1000h
    mov es, ax
    cmp bx, NFRAMES*2
    jne .frame
    pop es
    ret

DrawStars:
    mov ax, 0A000h
    mov es, ax
    mov ax, [Frame]
    mov bx, ax
    and ax, 7
    imul bp, ax, FRAMESIZE
    and bx, 18h
    shl bx, 9               ; 8 pictures = 1000h paragraphs
    add bx, [FrameSeg]
    cmp byte [Fast], 1
    je .stars
    mov ah, 2
    call Plane
    mov si, bp
    mov di, 9*40
    mov cx, 190*40/4
    push ds
    mov ds, bx
    rep movsd
    pop ds
.stars:
    mov ah, 4
    call Plane
    mov si, bp
    mov di, 1*40
    mov cx, FRAMESIZE/4
    push ds
    mov ds, bx
    rep movsd
    pop ds
    inc word [Frame]
    cmp word [Frame], NFRAMES
    jb .done
    mov word [Frame], 0
.done:
    ret

; Writes the next character of the text, one for each frame. A new page writes
; over the old page, so the spaces in the text are necessary.
TypeText:
    cmp byte [Paused], 1
    jne .type
    inc word [PauseTime]
    cmp word [PauseTime], PAGEWAIT
    jne .done
    mov byte [Paused], 0
    mov word [PauseTime], 0
.done:
    ret
.type:
    mov bx, [TextPos]
    inc word [TextPos]
    mov al, [bx]
    cmp al, NL
    je .newline
    jb .restart
    cmp al, PAGE
    je .page
    mov di, Charset         ; the position in Charset is the glyph number
    mov cx, CHARS
    push es
    push ds
    pop es
    repne scasb
    pop es
    lea si, [di-Charset-1]
    cmp si, 40              ; the font has two rows of 40 glyphs
    jb .row1
    add si, (ROWS-1)*40
.row1:
    add si, Font
    mov ah, 8
    call Plane
    call .glyph
    add si, 2*ROWS*40       ; the second plane of the font
    mov ah, 1
    call Plane
    call .glyph
    inc word [CharPos]
    ret
.glyph:
    push si
    mov di, [CharPos]
    mov cx, ROWS
.line:
    movsb
    add si, 39
    add di, 39
    loop .line
    pop si
    ret
.newline:
    add word [LinePos], ROWS*40
    mov ax, [LinePos]
    mov [CharPos], ax
    ret
.page:
    mov ax, TEXTTOP
    mov [LinePos], ax
    mov [CharPos], ax
    mov byte [Paused], 1
    ret
.restart:
    mov word [TextPos], Text
    ret

; ---------------------------------------------------------------------------
; Music: a player for a ProTracker module with 4 channels

InitSound:
    push es
    mov es, [MixSeg]
    xor di, di              ; silence
    xor ax, ax
    mov cx, RING/2
    rep stosw
    xor bl, bl              ; volume table: sample * volume / 64 / 4 channels
.volume:
    xor bh, bh
.sample:
    mov al, bh
    imul bl
    sar ax, 6
    mov cl, 4
    idiv cl
    stosb
    inc bh
    jnz .sample
    inc bl
    cmp bl, 64
    jbe .volume

    mov si, Song+950+2+128+4 ; the samples start after the last pattern
    xor bl, bl
    mov di, Song+952
    mov cx, 128
.order:
    cmp bl, [di]
    jae .notmax
    mov bl, [di]
.notmax:
    inc di
    loop .order
    inc bl
    xor ah, ah
    mov al, bl
    shl ax, 10
    add si, ax

    mov bx, Song+20
    mov bp, Instruments
    mov dx, [SampleSeg]
.instrument:
    mov es, dx
    mov [bp+I_SEG], dx
    mov ax, [bx+22]         ; length, volume and loop length of the sample
    xchg al, ah
    shl ax, 1
    mov [bp+I_END], ax
    mov cx, ax
    mov al, [bx+25]
    mov [bp+I_VOL], al
    mov ax, [bx+28]
    xchg al, ah
    shl ax, 1
    mov [bp+I_LOOP], ax
    xor di, di
    mov ax, cx
    rep movsb
    mov cx, PAD
    push si
    cmp word [bp+I_LOOP], 2
    ja .looped
    test di, di             ; no loop: it continues in 32 bytes of silence
    jz .empty
    mov byte [es:di-1], 0
.empty:
    xor al, al
    rep stosb
    add word [bp+I_END], 32
    mov word [bp+I_LOOP], 32
    jmp .padded
.looped:
    mov si, di              ; repeat the loop after the end
    sub si, [bp+I_LOOP]
    rep es movsb
.padded:
    pop si
    add di, 15
    shr di, 4
    add dx, di
    add bx, 30
    add bp, 8
    cmp bx, Song+950
    jne .instrument
    pop es
    ret

StartSound:
    call MixTick
    mov word [RingRead], 0
    push es
    mov ax, 3508h
    int 21h
    mov [OldTimer], bx
    mov [OldTimer+2], es
    pop es
    cli
    mov al, 36h             ; channel 0: the sample rate
    out 43h, al
    mov al, DIVISOR
    out 40h, al
    xor al, al
    out 40h, al
    mov al, 90h             ; channel 2: one pulse for each byte
    out 43h, al
    in al, 61h
    or al, 3                ; connect channel 2 to the speaker
    out 61h, al
    mov ax, 2508h
    mov dx, Timer
    int 21h
    mov al, 0FEh            ; only the timer interrupt
    out 21h, al
    sti
    ret

StopSound:
    cli
    in al, 61h
    and al, 0FCh
    out 61h, al
    mov al, 36h
    out 43h, al
    xor al, al
    out 40h, al
    out 40h, al
    push ds
    lds dx, [OldTimer]
    mov ax, 2508h
    int 21h
    pop ds
    mov al, [IrqMask]
    or al, 2
    out 21h, al
    sti
    ret

Timer:                      ; IRQ 0, 18643 times in a second
    push ax
    push bx
    push ds
    mov ds, [cs:MixSeg]
    mov bx, [cs:RingRead]
    inc bx
    and bx, RING-1
    mov [cs:RingRead], bx
    mov bl, [bx]
    xor bh, bh
    mov al, [cs:PulseWidth+bx]
    out 42h, al
    pop ds
    pop bx
    dec word [cs:ClockCount]
    jz .clock
    mov al, 20h
    out 20h, al
    pop ax
    iret
.clock:                     ; the BIOS clock needs one of 1024 interrupts
    mov word [cs:ClockCount], 65536/DIVISOR
    pop ax
    jmp far [cs:OldTimer]

; Adds one music tick to the ring buffer, if there is space for it
MixTick:
    mov ax, [RingRead]
    mov bx, [RingWrite]
    lea bp, [bx+TICK]
    cmp bp, RING
    ja .wraps
    cmp ax, bx              ; is the interrupt in the part to overwrite?
    jb .mix
    cmp ax, bp
    ja .mix
.full:
    ret
.wraps:
    sub bp, RING
    cmp ax, bx
    ja .full
    cmp ax, bp
    jbe .full
.mix:
    dec byte [Ticks]
    jnz .samerow
    mov al, [Speed]
    mov [Ticks], al
    call NextRow
.samerow:
    push es
    mov es, [MixSeg]
    mov di, [RingWrite]
    mov cx, TICK/4
.clear:
    mov word [es:di], 0
    add di, 4
    and di, RING-1
    loop .clear

    mov di, Channels
.channel:
    push di
    call [di+C_TICK]        ; the effect changes the period or the volume
    call MixChannel
    pop di
    add di, CHANSIZE
    cmp di, Channels+4*CHANSIZE
    jne .channel

    mov di, [RingWrite]     ; two samples were mixed for each four
    mov cx, TICK/4
.double:
    mov ax, [es:di]
    mov [es:di], ah
    mov [es:di+1], ah
    mov ah, al
    mov [es:di+2], ax
    add di, 4
    and di, RING-1
    loop .double
    mov [RingWrite], di
    pop es
    ret

MixChannel:                 ; DI = channel
    xor edx, edx            ; EDX = step: integer in DX, fraction above it
    mov bx, [di+C_PERIOD]
    cmp bx, 11
    jb .step
    mov dx, STEPBASE >> 16
    mov ax, STEPBASE & 0FFFFh
    div bx
    movzx edx, ax
    ror edx, 10
.step:
    mov esi, [di+C_POS]
.wrap:
    cmp si, [di+C_END]
    jbe .inside
    sub si, [di+C_LOOP]
    jmp .wrap
.inside:
    mov al, [MasterVol]
    mul byte [di+C_VOL]
    mov bh, ah
    add bh, VOLTABLE >> 8
    xor bl, bl
    push di
    push ds
    push es
    mov es, [di+C_SEG]
    mov di, [RingWrite]
    mov cx, TICK/4
    pop ds                  ; DS = MixSeg: ring buffer and volume table
.next:
    add esi, edx            ; the carry of the fraction goes to the integer
    mov al, [es:si]
    adc esi, edx
    xlatb
    mov ah, al
    mov al, [es:si]
    adc si, 0
    xlatb
    add [di], ax            ; two samples at the same time
    add di, 4
    and di, RING-1
    dec cx
    jnz .next
    mov ax, ds
    mov es, ax
    pop ds
    pop di
    mov [di+C_POS], esi
    ret

NextRow:
    cmp word [Row], 64*16
    jb .inpattern
    mov word [Row], 0
    inc word [Order]
    mov al, [Order]
    cmp al, [Song+950]      ; song length
    jb .inpattern
    mov word [Order], 0
.inpattern:
    mov bx, [Order]
    movzx si, byte [Song+952+bx]
    shl si, 10
    add si, [Row]
    add si, Song+1084
    add word [Row], 16
    mov di, Channels
.channel:
    mov bl, [si]            ; instrument number, in two parts
    and bl, 0F0h
    mov al, [si+2]
    shr al, 4
    or bl, al
    jz .noinstrument
    xor bh, bh
    shl bx, 3
    mov eax, [Instruments-8+bx]
    mov [di], eax
    mov eax, [Instruments-8+bx+4]
    mov [di+4], eax
.noinstrument:
    mov al, [si+3]
    mov [di+C_PARAM], al
    mov bl, [si+2]          ; effect
    and bx, 15
    shl bx, 1
    mov ax, [Effects+bx]
    mov [di+C_TICK], ax
    mov ax, [di+C_PERIOD]
    mov [di+C_OLD], ax
    mov ax, [si]            ; note
    xchg al, ah
    and ax, 0FFFh
    jz .nonote
    mov dword [di+C_POS], 0
    mov [di+C_BASE], ax
    mov [di+C_PERIOD], ax
.nonote:
    add si, 4
    add di, CHANSIZE
    cmp di, Channels+4*CHANSIZE
    jne .channel
    ret

; The first tick of a row calls a routine from this table, with DI = channel.
; The routine puts the routine for the other ticks in C_TICK. The table has
; only the effects that the song uses.
Effects:
    dw Arpeggio, SlideUp, SlideDown, SlideToNote, Vibrato
    times 5 dw NoEffect
    dw VolumeDown, NoEffect, SetVolume, NoEffect, FineSlideUp, SetSpeed

NoEffect:
    mov word [di+C_TICK], Nothing
Nothing:
    ret

SetVolume:
    mov al, [di+C_PARAM]
    cmp al, 64
    jbe .ok
    mov al, 64
.ok:
    mov [di+C_VOL], al
    jmp NoEffect

VolumeDown:                 ; A0x, the song does not use the form Ax0
    mov word [di+C_TICK], .tick
    ret
.tick:
    mov al, [di+C_VOL]
    sub al, [di+C_PARAM]
    jge .ok
    xor al, al
.ok:
    mov [di+C_VOL], al
    ret

SetSpeed:
    mov al, [di+C_PARAM]
    mov [Speed], al         ; from the next row
    jmp NoEffect

FineSlideUp:                ; E1x, the only E effect in the song
    mov al, [di+C_PARAM]
    and ax, 15
    mov bx, [di+C_PERIOD]
    sub bx, ax
    cmp bx, MINPERIOD
    jae .ok
    mov bx, MINPERIOD
.ok:
    mov [di+C_PERIOD], bx
    jmp NoEffect

Arpeggio:                   ; three notes in turn: a fast chord
    cmp byte [di+C_PARAM], 0
    je NoEffect
    mov cx, [di+C_BASE]
    mov bx, Periods-2
.find:
    add bx, 2
    cmp cx, [bx]
    jb .find
    sub cx, [bx]
    neg cx
    movzx si, byte [di+C_PARAM]
    mov ax, si
    and si, 15
    shl si, 1
    mov dx, [bx+si]
    add dx, cx
    mov [di+C_ARP1], dx
    mov si, ax
    shr si, 4
    shl si, 1
    mov dx, [bx+si]
    add dx, cx
    mov [di+C_ARP2], dx
    mov word [di+C_TICK], .tick
    ret
.tick:
    mov ax, [di+C_PERIOD]
    xchg ax, [di+C_ARP1]
    xchg ax, [di+C_ARP2]
    mov [di+C_PERIOD], ax
    ret

SlideUp:
    movzx ax, byte [di+C_PARAM]
    mov [di+C_ARP1], ax
    mov word [di+C_TICK], .tick
    ret
.tick:
    mov ax, [di+C_PERIOD]
    sub ax, [di+C_ARP1]
    jb .limit
    cmp ax, MINPERIOD
    jae .ok
.limit:
    mov ax, MINPERIOD
    mov word [di+C_TICK], Nothing
.ok:
    mov [di+C_PERIOD], ax
    ret

SlideDown:
    movzx ax, byte [di+C_PARAM]
    mov [di+C_ARP1], ax
    mov word [di+C_TICK], .tick
    ret
.tick:
    mov ax, [di+C_PERIOD]
    add ax, [di+C_ARP1]
    cmp ax, MAXPERIOD-64
    jbe .ok
    mov ax, MAXPERIOD-64
    mov word [di+C_TICK], Nothing
.ok:
    mov [di+C_PERIOD], ax
    ret

SlideToNote:                ; from the old period to the new note
    mov dx, [di+C_OLD]
    mov [di+C_PERIOD], dx
    movzx ax, byte [di+C_PARAM]
    test al, al
    jz .same                ; no parameter: continue with the old step
    mov [di+C_SLIDE], ax
.same:
    mov word [di+C_TICK], .down
    cmp dx, [di+C_BASE]
    jb .ret
    mov word [di+C_TICK], .up
.ret:
    ret
.up:
    mov ax, [di+C_PERIOD]
    sub ax, [di+C_SLIDE]
    jb .there
    cmp ax, [di+C_BASE]
    jae .set
.there:
    mov ax, [di+C_BASE]
    mov word [di+C_TICK], Nothing
.set:
    mov [di+C_PERIOD], ax
    ret
.down:
    mov ax, [di+C_PERIOD]
    add ax, [di+C_SLIDE]
    cmp ax, [di+C_BASE]
    jbe .set
    jmp .there

Vibrato:
    mov al, [di+C_PARAM]
    test al, al
    jz .same                ; no parameter: continue with the old values
    mov ah, al
    and al, 0Fh
    shr ah, 2
    and ah, 3Ch
    mov [di+C_VIBSPEED], ah
    xor ah, ah
    mov [di+C_VIBDEPTH], ax
    mov [di+C_VIBPOS], ah
.same:
    mov word [di+C_TICK], .tick
    ret
.tick:
    mov bl, [di+C_VIBPOS]
    shr bl, 2
    and bx, 1Fh
    movzx ax, byte [Sine+bx]
    mul word [di+C_VIBDEPTH]
    shr ax, 6
    cmp byte [di+C_VIBPOS], 0
    jg .positive
    neg ax
.positive:
    add ax, [di+C_BASE]
    mov [di+C_PERIOD], ax
    mov al, [di+C_VIBSPEED]
    add [di+C_VIBPOS], al
    ret

; ---------------------------------------------------------------------------
Banner:
    times 8 db 13, 10
    db 'warping to DYNASTY loader ...', 13, 10, 13, 10
    db 'PROCESSOR    : 80386 +', 13, 10
    db 'DISPLAY      : VGA COLOR DETECTED', 13, 10
    db 'SOUND DEVICE : INTERNAL SPEAKER', 13, 10
    db 'TRY "-FAST" OPTION ON SLOW MACHINES ...', 13, 10, '$'

Credits:
    db '          ', 0C4h, 0CDh, ' Credits: ', 0CDh, 0C4h, 13, 10
    db 'Coding: Hetero, Lkcc~Sac~Dynasty', 13, 10
    db 'Music : Jozz, Trsi              ', 13, 10, '$'

; The last two glyphs of the font are a block and a diamond. The text uses
; the characters # and * for them. The font also has its own # and * glyphs,
; but the text does not use them. Here, 0 is in their positions.
Charset:
    db ' ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890+-/', 0, '?!.', 0
    db ",';:=@()[]_%><#*"
CHARS       equ $ - Charset

; 40 characters for each line. A page has 19 lines at most.
Text:
    db "####  ## ## ##  ##  ###   ########### ##", NL
    db "## ## ## ## ### ## ## ## ##    ##  ## ##", NL
    db "## ##  #### ## ### #####  ###  ##   ####", NL
    db "## ##    ## ##  ## ## ##    ## ##     ##", NL
    db "####  ####  ##  ## ## ## ####  ##  #### ", NL
    db "                                        ", NL
    db "    PROUDLY PRESENTS ON 04-19-1996 :    ", NL
    db "                                        ", NL
    db "     # SIEDLER 2    (C) BLUE BYTE #     ", NL
    db "           VENI - VIDI - VICI           ", NL
    db "                                        ", NL
    db "         * SUPPLIED BY SLASH            ", NL
    db "                                        ", NL
    db "         * CRACKED  BY N/A              ", NL
    db "                                        ", NL
    db "         * PACKAGED BY SLASH            ", NL
    db PAGE

    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "            GROUP GREETINGS TO          ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "             # S.A.C # LKCC #           ", NL
    db "                                        ", NL
    db "        # BACKLASH # CNC # KRYN #       ", NL
    db "                                        ", NL
    db "    # HYBRID # DYNAMIX # DOD # PWA #    ", NL
    db "                                        ", NL
    db "             AND THE REST...            ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db PAGE

    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "             INTRO CREDITS:             ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "CODING ....... HETERO / LKCC+SAC+DYNASTY", NL
    db "                                        ", NL
    db "MUSIC ...................... JOZZ / TRSI", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db "                                        ", NL
    db PAGE

    db 0

; 16 colors: background, shadow (2-3), stars (4-7), outline and letters (8-15)
Colors:
    db  5,  5, 22,   5,  5, 22,  16, 16, 40,  16, 16, 40
    times 4 db 32, 32, 60
    times 4 db 0, 0, 0,  63, 63, 63

; The width of the pulse for each sample value. The curve is not a line: it
; makes quiet samples louder, because a speaker pulse has only 64 widths.
PulseWidth:
    db 32, 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17
    db 17, 16, 16, 15, 15, 14, 14, 13, 13, 13, 12, 12, 12, 12, 11, 11
    db 11, 11, 10, 10, 10, 10, 10,  9,  9,  9,  9,  9,  9,  9,  9,  9
    db  8,  8,  8,  8,  8,  8,  8,  8,  8,  8,  8,  8,  7,  7,  7,  7
    db  7,  7,  7,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  6,  5,  5
    db  5,  5,  5,  5,  5,  5,  5,  5,  4,  4,  4,  4,  4,  4,  4,  4
    db  4,  4,  3,  3,  3,  3,  3,  3,  3,  3,  3,  3,  2,  2,  2,  2
    db  2,  2,  2,  2,  2,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1
    db 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 63, 63, 63, 63, 63, 63
    db 63, 63, 63, 63, 63, 63, 62, 62, 62, 62, 62, 62, 62, 62, 62, 62
    db 61, 61, 61, 61, 61, 61, 61, 61, 61, 60, 60, 60, 60, 60, 60, 60
    db 60, 60, 60, 59, 59, 59, 59, 59, 59, 59, 59, 59, 59, 58, 58, 58
    db 58, 58, 58, 58, 58, 58, 58, 57, 57, 57, 57, 57, 57, 57, 57, 57
    db 57, 56, 56, 56, 56, 56, 56, 56, 56, 55, 55, 55, 55, 55, 54, 54
    db 54, 54, 53, 53, 53, 53, 52, 52, 52, 51, 51, 50, 50, 49, 49, 48
    db 48, 47, 46, 45, 44, 43, 42, 41, 40, 39, 38, 37, 36, 35, 34, 33

Sine:                       ; half a sine wave, 32 steps
    db 0, 24, 49, 74, 97, 120, 141, 161, 180, 197, 212, 224, 235, 244, 250, 253
    db 255, 253, 250, 244, 235, 224, 212, 197, 180, 161, 141, 120, 97, 74, 49, 24

Periods:                    ; 12 half tones for each line, C to B
    dw 6848, 6464, 6096, 5760, 5424, 5120, 4832, 4560, 4304, 4064, 3840, 3624
    dw 3424, 3232, 3048, 2880, 2712, 2560, 2416, 2280, 2152, 2032, 1920, 1812
    dw 1712, 1616, 1524, 1440, 1356, 1280, 1208, 1140, 1082, 1016,  960,  906
    dw  604,  570,  538,  508,  480,  453,  428,  404,  381,  360,  339,  320
    dw  302,  285,  269,  254,  240,  226,  214,  202,  190,  180,  170,  160
    dw  151,  143,  135,  127,  120,  113,  107,  101,   95,   90,   85,   80
    dw   75,   71,   67,   63,   60,   56,   53,   50,   47,   45,   42,   40
    dw 37, 35, 33, 31, 30, 28
    times 16 dw 28

FrameSrc:                   ; packed pictures
    dw Stars+    0, Stars+ 1410, Stars+ 2768, Stars+ 4070, Stars+ 5334, Stars+ 6558
    dw Stars+ 7732, Stars+ 8846, Stars+ 9930, Stars+10974, Stars+11976, Stars+12954
    dw Stars+13946, Stars+14958, Stars+15992, Stars+17278, Stars+18658, Stars+20072
    dw Stars+21476, Stars+22874, Stars+24262, Stars+25748, Stars+27268, Stars+28790

Stars:
    incbin "dynasty/stars.rle"
Font:                       ; 2 planes, each 80 glyphs of 8x9 pixels
    incbin "dynasty/font.bin"
Song:
    incbin "dynasty/song.mod"

; ---------------------------------------------------------------------------
Fast        db 0            ; 1 = no shadow
IrqMask     db 0
Visible     db 0            ; 1 = the fade in is complete
Fader       db 0            ; volume that follows the picture
MasterVol   db 255
Paused      db 0
PauseTime   dw 0
TextPos     dw Text
LinePos     dw TEXTTOP
CharPos     dw TEXTTOP
Frame       dw 0
Speed       db 6            ; ticks in a row
Ticks       db 1            ; ticks before the next row
Order       dw 0
Row         dw 0            ; byte position in the pattern
RingRead    dw RING
RingWrite   dw 0
ClockCount  dw 65536/DIVISOR
Channels:
%rep 4
    dw 33, 0, 0, 32         ; no sample
    times 5 dw 0
    dw Nothing
    times 6 dw 0
%endrep
White:
    times 768 db 63

section .bss
FrameSeg    resw 1
MixSeg      resw 1
SampleSeg   resw 1
OldTimer    resd 1
Instruments resb 31*8
Pal         resb 768
SavedPal    resb 768
