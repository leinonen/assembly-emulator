# Part 1 — The basics

This part has five short programs. They print text, use loops, do arithmetic and
read keys. The last program uses the preprocessor, so that you do not have to
write the same code two times.

## 1. Hello, DOS

```nasm
; lesson01.asm - the smallest useful DOS program
org 100h                    ; a .COM image is loaded at offset 100h
bits 16                     ; 16-bit real mode

start:
    mov ah, 09h             ; DOS function 09h = print a '$'-terminated string
    mov dx, msg             ; DS:DX must point at the text
    int 21h                 ; ask DOS to do it

    mov ax, 4C00h           ; function 4Ch = exit, AL = exit code 0
    int 21h

msg: db 'Hello, world!', 13, 10, '$'
```

```
./asm-emu run -headless lesson01.asm
```

This is the function of each part:

- **`org 100h`**: DOS loads a `.COM` program at offset `100h` in its segment. The
  first `100h` bytes are the PSP, a block of data for DOS. Without `org 100h`,
  each address in your program is wrong by 256.
- **`start:`** is a label. A label is a name for an address. The CPU starts at
  the first byte of the file. Thus, the first instruction is the entry point.
- **`mov ah, 09h`** puts the value `09h` into the register `AH`. `mov` makes a
  copy. It does not erase the source.
- **`int 21h`** is a software interrupt. It gives control to DOS. DOS reads `AH`
  to find the service that you want. A DOS program uses this method to do work
  outside its own memory.
- **`db`** means "define bytes". The assembler writes those bytes into the
  program at that location. `13, 10` are CR and LF. Function `09h` needs the `$`
  at the end of the text.

A `.COM` program is a *flat binary*. It contains only the bytes, with no headers
and no relocations. At the start, `CS`, `DS`, `ES` and `SS` contain the same
segment. Thus, code, data and stack are in one 64 KB block. For this reason, the
listings can use `msg` and do not have to set a segment.

## 2. Registers, flags and loops

The 386 in real mode has eight 16-bit general registers. Four of them have byte
halves:

| 16-bit | Halves | Usual function |
|--------|--------|-----------------|
| `AX` | `AH`, `AL` | accumulator: arithmetic, I/O, DOS call numbers |
| `BX` | `BH`, `BL` | base: a memory pointer (`[bx]`), `xlat` base |
| `CX` | `CH`, `CL` | counter: `loop`, `rep`, shift counts |
| `DX` | `DH`, `DL` | data: I/O port number, high half of a product |
| `SI` | — | source index (`lodsb`, `movsb`) |
| `DI` | — | destination index (`stosb`, `movsb`) |
| `BP` | — | base pointer (stack frames). You can use it freely in a `.COM`. |
| `SP` | — | stack pointer. Do not use it for other data. |

Each register also has a 32-bit form (`EAX`, `ESI`, ...) that you can use in your
programs. The segment registers are `CS DS ES SS FS GS`. They select the 64 KB
window of memory for an address.

Instructions also set *flags*: `ZF` (the result is zero), `CF` (carry or
borrow), `SF` (sign) and `OF` (signed overflow). Conditional jumps read those
flags. `cmp a, b` is a subtraction that keeps only the flags and discards the
result.

```nasm
; lesson02.asm - print the alphabet
org 100h
bits 16

start:
    mov cx, 26              ; LOOP counts CX down to zero
    mov dl, 'A'             ; DOS function 02h prints the character in DL
.next:
    mov ah, 02h
    int 21h
    inc dl                  ; next letter
    loop .next              ; CX = CX - 1; jump if CX is not zero

    mov ah, 09h
    mov dx, crlf
    int 21h
    ret                     ; a .COM may also exit with RET

crlf: db 13, 10, '$'
```

This program has two new items:

- **`.next` is a local label.** A label that starts with a dot belongs to the
  last ordinary label above it. Thus, `.next` in this program is `start.next`.
  Each procedure can have its own `.loop`, and the names do not conflict.
- **`ret` exits.** DOS pushes a zero on your stack before your program starts.
  Offset 0 of the PSP contains an `int 20h`. Thus, `ret` goes to that
  instruction, and the program stops. `mov ax, 4C00h` / `int 21h` is a better
  method, because it can return an exit code. But `ret` is only one byte, and
  small intros frequently use it.

These are the important jump and loop instructions:

| Instruction | Meaning |
|-------------|---------|
| `jmp label` | always jump |
| `je`/`jz`, `jne`/`jnz` | jump if equal / not equal (`ZF`) |
| `jb`, `jae`, `ja`, `jbe` | **unsigned** below / above-or-equal / above / below-or-equal |
| `jl`, `jge`, `jg`, `jle` | **signed** less / greater-or-equal / greater / less-or-equal |
| `loop label` | decrease `CX` by 1, and jump if it is not zero |
| `jcxz label` | jump if `CX` is already zero |

Beginners frequently confuse the signed and unsigned jumps. Screen coordinates
are unsigned. Use `jb`/`jae` for them. A value that can be negative is signed.
Examples are a speed or a rotated coordinate. Use `jl`/`jge` for them.

## 3. Memory, the stack and procedures

A memory address has the form `[segment:offset]`. In a `.COM` program, `DS`
already points to your data. Thus, `[label]` is sufficient. Square brackets mean
*the contents of*. `mov ax, msg` loads the address. `mov ax, [msg]` loads the two
bytes at that address.

The stack grows down from the top of your segment. `push` puts a word on the
stack, and `pop` removes one. `call` pushes the return address, and `ret` pops
it. Thus, procedures have a low cost. The stack is also a good tool to reverse a
sequence. A program must do this to print a decimal number:

```nasm
; lesson03.asm - print numbers in decimal
org 100h
bits 16

start:
    mov ax, 12345
    call print_u16
    mov ax, 7
    call print_u16
    mov ax, 65535
    call print_u16
    mov ax, 4C00h
    int 21h

; print_u16: print AX as unsigned decimal, followed by CR/LF.
print_u16:
    mov bx, 10
    xor cx, cx              ; XOR with itself is the shortest way to zero
.split:
    xor dx, dx              ; DIV divides DX:AX, so clear the high half
    div bx                  ; AX = AX/10, DX = AX mod 10
    push dx                 ; stash the digit; the stack reverses them
    inc cx
    test ax, ax             ; TEST is AND without storing - here: is AX zero?
    jnz .split
.emit:
    pop dx
    add dl, '0'             ; 0..9 -> '0'..'9'
    mov ah, 02h
    int 21h
    loop .emit              ; one iteration per digit we pushed

    mov ah, 09h
    mov dx, crlf
    int 21h
    ret

crlf: db 13, 10, '$'
```

Remember these points:

- **`div` uses two registers for the dividend.** `div bx` divides the 32-bit
  value `DX:AX` by `BX`. Always clear `DX` first. If you do not, the result is
  wrong. If the quotient is too large for 16 bits, a divide error (`INT 0`)
  occurs.
- **`xor reg, reg` and `test reg, reg`** are the usual instructions to set a
  register to zero and to compare it with zero. They are shorter than
  `mov reg, 0` and `cmp reg, 0`.
- **Procedures have no calling convention in these programs.** You select the
  register for each parameter. Always write this data in a comment above the
  label. You will quickly forget it.

These are the methods to reserve and initialize memory:

```nasm
count:   dw 0                   ; one word (2 bytes), initialised
table:   db 1, 2, 3, 4          ; four bytes
text:    db 'hi', 0             ; bytes from a string
zeros:   times 256 db 0         ; 256 zero bytes
buffer:  resb 1024              ; 1024 bytes reserved, not stored in the file
LEN      equ $-text             ; $ is "here"; equ makes a constant
```

## 4. Reading the keyboard

DOS can read keys (`int 21h`, `AH=01h`). But demos use the BIOS keyboard
services, because these can *look for* a key and not wait:

| Call | Effect |
|------|--------|
| `AH=00h`, `int 16h` | Waits for a key. `AL` = ASCII, `AH` = scancode. |
| `AH=01h`, `int 16h` | Looks for a key. If there is no key, `ZF=1`. If there is a key, `AL` and `AH` are as above. |

```nasm
; lesson04.asm - echo keys until ESC
org 100h
bits 16

start:
    mov ah, 09h
    mov dx, prompt
    int 21h
.loop:
    mov ah, 00h             ; wait for a key
    int 16h
    cmp al, 27              ; 27 = ESC
    je .done
    cmp al, 13              ; Enter: echo a CR/LF pair
    jne .print
    mov ah, 09h
    mov dx, crlf
    int 21h
    jmp .loop
.print:
    mov dl, al
    mov ah, 02h
    int 21h
    jmp .loop
.done:
    mov ah, 09h
    mov dx, bye
    int 21h
    ret

prompt: db 'Type something (ESC quits):', 13, 10, '$'
bye:    db 13, 10, 'bye!', 13, 10, '$'
crlf:   db 13, 10, '$'
```

From lesson 8, the listings use the form that does not wait:

```nasm
    mov ah, 01h
    int 16h
    jz .no_key              ; nothing pressed - carry on with the frame
    xor ah, ah
    int 16h                 ; take the key out of the buffer
    cmp al, 27
    je .quit
.no_key:
```

## 5. Macros and the preprocessor

The assembler first runs a NASM-compatible preprocessor. It adds no bytes of its
own to the program, and it decreases the quantity of code that you write.

```nasm
; lesson05.asm - constants, macros and repetition
org 100h
bits 16

%define GREETING 'compile-time'    ; plain text substitution
%assign LINES 3                    ; a preprocessor variable

%macro puts 1                      ; one parameter, referred to as %1
    mov dx, %1
    mov ah, 09h
    int 21h
%endmacro

%macro countdown 1                 ; a macro that expands a loop
    mov cx, %1
%%again:                           ; %% = a label unique to each expansion
    push cx
    mov dl, '*'
    mov ah, 02h
    int 21h
    pop cx
    loop %%again
%endmacro

start:
%rep LINES                         ; assemble the body LINES times
    puts msg
%endrep
    countdown 10
    puts crlf
    ret

msg:  db 'hello from ', GREETING, 13, 10, '$'
crlf: db 13, 10, '$'
```

These are the features that you will use most:

| Feature | Use |
|---------|-----|
| `NAME equ expr` | a constant: `VGA_SEG equ 0A000h` |
| `%define NAME body` | text substitution, with optional parameters |
| `%macro name n` … `%endmacro` | a code template: `%1`..`%9` are the arguments, `%%label` is a local label |
| `%rep n` … `%endrep` | repeat code when you assemble |
| `%if` / `%ifdef` / `%else` / `%endif` | conditional assembly |
| `%include "file.inc"` | include a different source file |
| `times n item` | repeat one instruction or data item |

Constants are important. Almost all graphics programs contain
`mov ax, 0A000h`. If you write `VGA_SEG equ 0A000h` and then `mov ax, VGA_SEG`,
the code shows the *reason* for the number.

---

[Contents](README.md) · [Part 2 — Pixels →](02-pixels.md)
