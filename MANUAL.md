# asm-emu manual

1. [Assembler](#assembler)
2. [Instruction set](#instruction-set)
3. [Machine](#machine)
4. [BIOS services](#bios-services)
5. [DOS services](#dos-services)
6. [I/O ports](#io-ports)
7. [Timing](#timing)
8. [Testing](#testing)

This manual is a reference. For a step-by-step introduction, read
[docs/tutorial](docs/tutorial).

## Assembler

`asm-emu asm file.asm [-o out.com] [-l out.lst]` assembles NASM syntax to a flat
binary. `asm-emu run file.asm` assembles in memory and runs the result as a
`.COM` program. The output is 16-bit code (`bits 16`). Use `org 100h` for DOS
programs.

### Syntax

- **Comments** start with `;`. A `\` at the end of a line continues the line.
- **Labels**: Write `name:` or `name` at the start of a line. A local label
  starts with `.` and belongs to the previous non-local label. For example,
  `.loop` after `main:` is `main.loop`. In a macro, use `%%name` for a local
  label.
- **Numbers**: `255`, `0FFh`, `0xFF`, `$FF`, `0b1111_1111`, `11111111b`,
  `377o`/`377q`, `255d`. Character constants are `'A'` and `'AB'`
  (little-endian).
- **Strings**: `'...'` and `"..."` are literal. `` `...` `` processes C escapes
  (`\n`, `\r`, `\t`, `\xHH`, ...). The assembler converts non-ASCII characters
  to CP437. Thus, `db '═══'` is correct.
- **Expressions** use the NASM precedence: `||` `^^` `&&`, comparisons (`= == !=
  <> < > <= >=`), `|`, `^`, `&`, `<< >>`, `+ -`, `* / // % %%`, unary `- + ~
  ! seg`, `?:`. `$` is the current address. `$$` is the start of the section.
  You can use labels in all expressions (`len equ $-msg`, `dw table+2`).

### Directives

| Directive | Meaning |
|-----------|---------|
| `org addr` | Sets the load address of the first byte. Use `100h` for `.COM`. |
| `bits 16` / `cpu 386` / `use16` | Accepted. The assembler makes only 16-bit code. |
| `section name [align=n]` (`segment` too) | The assembler writes `.text` first and then the other sections in the order of their definition. `.bss` reserves space after them and writes no bytes. Each section starts at a multiple of 4, but `.text` has no alignment. `align=n` changes this. Names are case-sensitive. |
| `db dw dd dq dt` | Defines data, for example `db 'text', 13, 10, '$'`. `dd 1.5`/`dq 1.5`/`dt 1.5` accept floats. |
| `resb resw resd resq` | Reserves space that contains zeros (`buf resb 256`). |
| `times n item` | Repeats an instruction or a data item (`times 510-($-$$) db 0`). |
| `align n[, item]` | Adds bytes until the address is a multiple of `n`. The default is `nop`. You can give a different item. The section also starts at a multiple of `n` or more. `alignb` adds zeros. |
| `incbin "file"[, skip[, len]]` | Includes a binary file. |
| `name equ expr` | Defines a constant. |
| `global`, `extern`, `default`, `absolute` | Accepted and ignored. |

### Preprocessor

- **Definitions**: `%define`/`%idefine`/`%xdefine`, `%undef`, `%assign`,
  `%strlen`. Definitions can have parameters: `%define SQ(x) ((x)*(x))`.
- **Macros**: `%macro name nparams[+]` ... `%endmacro`. In a macro, you can use
  `%1`..`%9`, `%0`, `%{1:-1}`, `%%local` and `%+`.
- **Repetition**: `%rep n` ... `%endrep`, `%exitrep`.
- **Conditions**: `%if expr` / `%elif` / `%else` / `%endif`, `%ifdef`,
  `%ifndef`, `%ifidn`, `%ifidni`, `%ifmacro`, `%ifnum`, `%ifstr`, `%ifempty`.
- **Files**: `%include "file"`. The assembler looks for the file in the
  directory of the file that includes it.
- **Messages**: `%error`, `%warning`.
- **Ignored**: `%push`, `%pop`, `%line`, `%pragma`.

### Operands

- **Registers**: `al ah ax eax ... sp bp si di esp ebp esi edi`, `es cs ss ds
  fs gs`, `st0`..`st7` (also `st(i)`), `cr0 cr2 cr3 cr4`, `dr0`-`dr7`.
- **Memory**: `[expr]`, `[bx+si+disp]`, `[bp-4]`, `[label+di]`, `[es:di]`,
  `es:[di]`, `[eax+ebx*4+8]`, `[ebx*4]`. `[byte bx+disp]` forces an 8-bit
  displacement.
- **Sizes**: Put `byte word dword qword tword` before the operand. The assembler
  accepts and ignores `ptr`. A size is necessary if the only operands are memory
  and an immediate (`mov word [bx], 1`).
- **Jumps**: `jmp short l`, `jmp near l`, `jmp far [m]`, `jmp seg:off`, `call
  far [m]`. For `jmp` and conditional jumps, the assembler uses the short form
  if the target is in range. If not, it uses the near form.
  `jmp strict near l` always uses the near form.
- **Prefixes**: `rep repe repz repne repnz lock`, `o16 o32 a16 a32`. You can
  also put a segment override before the mnemonic (`es lodsb`).

## Instruction set

The CPU executes all 386 real-mode instructions and the x87 instructions:

- **8086/8088**: `mov push pop xchg xlat lea lds les lahf sahf pushf popf`,
  `add adc sub sbb inc dec neg cmp mul imul div idiv aaa aas aam aad daa das
  cbw cwd`, `and or xor not test shl sal shr sar rol ror rcl rcr`, `jmp jcc
  jcxz loop loope loopne call ret retf int int3 into iret`, `movsb/w cmpsb/w
  scasb/w lodsb/w stosb/w` with `rep/repe/repne`, `in out`, `clc stc cmc
  cld std cli sti hlt wait nop`, undocumented `salc`.
- **186/286**: `push imm`, `imul r, r/m, imm`, shifts by immediate, `enter
  leave pusha popa bound insb/w outsb/w`.
- **386**: 32-bit registers and operand/address-size prefixes, `pushad popad
  pushfd popfd iretd cwde cdq movzx movsx setcc bt bts btr btc bsf bsr shld
  shrd`, `push/pop fs/gs`, `lfs lgs lss`, `jecxz`, `movsd cmpsd stosd lodsd
  scasd insd outsd`.
- **486 and Pentium**: `cmpxchg xadd bswap cmovcc rdtsc cpuid`. DOS programs
  frequently look for these instructions.
- **x87**: `fld fst fstp fild fist fistp fisttp fbld fbstp fxch ffree
  fincstp fdecstp`, `fadd fsub fsubr fmul fdiv fdivr` (+`p` and integer
  forms), `fcom fcomp fcompp fucom fucomp fucompp fcomi fcomip fucomi fucomip
  ficom ficomp ftst fxam`, `fchs fabs fsqrt frndint fscale fprem fprem1
  fxtract f2xm1 fyl2x fyl2xp1 fsin fcos fsincos fptan fpatan`, `fld1 fldz
  fldpi fldl2e fldl2t fldlg2 fldln2`, `fldcw fnstcw fstcw fnstsw fstsw
  fldenv fnstenv fstenv fnsave fsave frstor fninit finit fnclex fclex fnop
  fwait fcmovcc`.

The CPU sends faults through the interrupt vector table, as real hardware does:

| Fault | Interrupt | Cause |
|-------|-----------|-------|
| `#DE` | INT 0 | division error |
| `#BR` | INT 5 | `bound` check failure |
| `#UD` | INT 6 | invalid opcode |
| `#SS` | INT 12 | stack access past the 64K segment limit |
| `#GP` | INT 13 | other access past the 64K segment limit |

## Machine

| Item | Value |
|------|-------|
| CPU | 386 real mode, default 40 MHz virtual clock, A20 enabled |
| Memory | 1 MB conventional + 64 KB HMA. The IVT is at 0000:0000, the BIOS data area at 0040:0000 and the ROM at F000:0000. |
| Program load | The PSP is at segment 0800h. It has `int 20h` at offset 0, the top of memory at 2 and the command tail at 80h. The image is at PSP:0100. `CS=DS=ES=SS=PSP`. `SP=FFFEh`, and the stack contains a 0. Free memory continues to 9FC0h. |
| Video | VGA modes 00-03 (text), 04-06 (CGA), 07 (mono text), 0D/0E/10/12 (planar 16-color), 13h (320x200x256). The sequencer and CRTC registers give unchained "Mode X". The text framebuffer is at B800:0000. |
| Keyboard | 8042 at ports 60h/64h, with make and break codes from scancode set 1 and typematic repeat. INT 9 fills the 16-key BIOS buffer. |
| Timer | 8254 PIT at 1.193182 MHz. Channel 0 raises IRQ 0 (INT 8, default 18.2 Hz). Channel 2 drives the speaker. |
| Sound | AdLib OPL2 (YM3812) at ports 388h/389h (also 228h/229h). PC speaker from PIT channel 2 and port 61h. The mixer sends 48 kHz audio to the window or to `-wav`. |
| Exit | `int 20h`, `int 21h/4Ch`, `int 21h/00h`, or `ret` with the initial 0 on the stack (goes to PSP:0000, which contains `int 20h`) |

## BIOS services

### INT 10h (video)

| AH | Service |
|----|---------|
| 00 | set mode (bit 7 keeps the memory contents) |
| 01 | set cursor shape |
| 02 / 03 | set / get cursor position |
| 05 | select page |
| 06 / 07 | scroll up / down |
| 08 | read character and attribute |
| 09 / 0A | write character with / without attribute |
| 0B | CGA palette and border |
| 0C / 0D | write / read pixel |
| 0E | teletype output with scroll, in text and graphics modes |
| 0F | get mode |
| 10h | palette (refer to the subsequent table) |
| 11h | fonts (refer to the subsequent table) |
| 12h | EGA data (BL=10h), default palette loading on or off (BL=31h) |
| 13h | write string |
| 1Ah | display combination (VGA color) |

These are the palette functions of AH=10h:

| AL | Function |
|----|----------|
| 00/01/02/03/07/08/09 | attribute registers |
| 10 | set one DAC entry (BX = index, DH/CH/CL = R/G/B) |
| 12 | set a DAC block (ES:DX) |
| 13 | color select |
| 15 / 17 | read the DAC |
| 18 / 19 | PEL mask |
| 1A | color select state |
| 1B | gray scale |

These are the font functions of AH=11h:

| AL | Function |
|----|----------|
| 00 / 10 | load characters from ES:BP (CX = count, DX = first, BH = height, BL = block) |
| 03 | select the font blocks |
| 04 / 14 | load the 8x16 ROM font |
| 01 / 11 / 02 / 12 | set the character height in the BIOS data area only |
| 20 / 21 | set the INT 1Fh / INT 43h pointer to ES:BP |
| 23 / 24 | set INT 43h to the 8x8 / 8x16 ROM font |
| 30 | font data: 8x8 at F000:B000, 8x16 at F000:A000 and the INT 1Fh/43h pointers |

### Other BIOS interrupts

| Interrupt | Service |
|-----------|---------|
| INT 11h | equipment list |
| INT 12h | memory size: 640 KB |
| INT 13h | no drives (CF=1) |
| INT 14h / 17h | no serial port / no printer |
| INT 15h | 24h A20 control, 86h wait (CX:DX µs), 88h no extended memory, C0h not supported |
| INT 16h | 00/10 read key (halts the CPU until a key is available), 01/11 check for a key (ZF), 02/12 shift flags, 05 push key |
| INT 1Ah | 00/01 tick count (0040:006C, midnight flag), 02/04 RTC time/date (BCD) |
| INT 2Fh | nothing installed |
| INT 33h | no mouse (AX=0) |

You can hook interrupts as on a PC. Change the vector with `int 21h/25h`, or
write to the IVT. INT 8 (timer) calls INT 1Ch. INT 9 reads port 60h and sends an
EOI to the PIC. A handler can chain to the BIOS handler.

## DOS services

**INT 20h** stops the program. **INT 21h** has these functions:

| AH | Function |
|----|----------|
| 00 | stop the program |
| 01/07/08 | read a character and wait for it (01 echoes) |
| 02 | write a character |
| 06 | direct console I/O (DL=FFh polls and sets ZF) |
| 09 | write a `$`-string |
| 0A | buffered line input |
| 0B | input status |
| 0C | flush the input and read |
| 0E/19 | set/get drive (C:) |
| 1A/2F | set/get DTA |
| 25/35 | set/get interrupt vector |
| 26 | create PSP |
| 2A/2C | get date/time (host clock) |
| 2B/2D | set date/time (accepted) |
| 30 | version 5.00 |
| 33 | break flag |
| 34 | InDOS flag |
| 36 | disk space |
| 37 | switch character |
| 38 | country (US) |
| 3C | create file |
| 3D | open file (also the devices `CON`, `NUL` and `PRN`) |
| 3E | close file |
| 3F/40 | read/write (handles 1 and 2 write to the screen and to stdout) |
| 41 | delete file |
| 42 | seek |
| 43 | attributes |
| 44 | ioctl (00/01/06/07/08) |
| 45/46 | duplicate handle |
| 47 | get current directory |
| 48/49/4A | allocate/free/resize memory |
| 4C | exit with code |
| 4D | get return code |
| 4E/4F | find first/next (DTA layout) |
| 50/51/62 | PSP |
| 56 | rename file |
| 57 | file date |

DOS finds file names in the directory of the program and ignores case. It
accepts `\` and `/`.

## I/O ports

| Ports | Device |
|-------|--------|
| 20h/21h, A0h/A1h | 8259 PIC (mask, EOI, ICW init) |
| 40h-43h | 8254 PIT (all read/write modes, latch, read-back) |
| 60h, 64h | keyboard controller (scancodes, A20 via output port) |
| 61h | speaker gate and data bits (audible), channel 2 output, refresh toggle bit |
| 70h/71h | CMOS RTC |
| 92h | fast A20 gate |
| 3C0h/3C1h | attribute controller (flip-flop reset by reading 3DAh) |
| 3C2h/3CCh | misc output |
| 3C4h/3C5h | sequencer (map mask, memory mode / chain-4 for Mode X) |
| 3C6h-3C9h | DAC: PEL mask, read/write index, data (6-bit, auto-increment, readable) |
| 3CEh/3CFh | graphics controller (set/reset, read map, write modes 0-3, bit mask, memory map) |
| 3D4h/3D5h (3B4h/3B5h) | CRTC (start address, cursor position/shape, offset, line compare, vertical display end) |
| 3DAh (3BAh) | input status 1: bit 3 = vertical retrace, bit 0 = display disabled (horizontal or vertical blanking) |
| 388h/389h, 228h/229h | AdLib OPL2: index/status and data (timers, status bits 5-7, the standard detection sequence) |

A port with no device reads as `FFh`. Each port access uses approximately 1 µs
of virtual time (ISA wait states). AdLib code frequently reads port 388h N times
to make a delay. Because of the port cost, that delay has the correct length.

The usual loop to wait for the retrace operates as on hardware:

```nasm
    mov dx, 3DAh
.w1: in al, dx
    test al, 8
    jnz .w1          ; wait until not in retrace
.w2: in al, dx
    test al, 8
    jz .w2           ; wait for the retrace to begin
```

## Timing

Each instruction moves a virtual cycle counter forward. A simple instruction
uses approximately 2 to 4 cycles. Multiply, divide and string repetitions use
more.

The PIT, the CRT and the keyboard repeat all use this counter. The CRT makes 70
frames each second, and each frame has 449 lines. The vertical retrace is the
last 8% of each frame. The horizontal blank is the last 20% of each line.

A palette change shows from the line that the beam draws. A change in the
horizontal blank shows from the next line. Thus, a program can make raster bars.

The mixer also uses this counter and makes 48 000 samples for each virtual
second. Thus, headless runs, GIF files and `-wav` files are deterministic.
There is one exception: the time of day comes from the host. This includes the
first tick count of INT 1Ah. A program that reads the time can give different
results.

To get the same results each time, set the environment variable `DOS_TIME`. Its
value is the time in seconds since 1970 UTC. The program then sees this time, and
the time does not change while the program runs. The timer tick continues.

The window keeps the counter at the speed that `-speed` sets, in real time.
`hlt` moves the counter to the next timer event, retrace or OPL2 timer event.

## Testing

- `go test ./...` runs the unit tests for the CPU, the FPU, the assembler and
  the machine. It also runs the examples and a fast sample of the
  SingleStepTests CPU suites.
- `SINGLESTEP_FULL=1 go test ./tests/singlestep` runs all tests in the 8088 and
  80386 suites. For the results and the known deviations, refer to
  `docs/ACCURACY.md`.
- `go test ./tests -run TestCorpus` assembles and runs real programs from
  `~/.cache/asm-emu/corpus` (or `$ASM_EMU_CORPUS_DIR`). The programs are
  `fire-asm`, `memories` and `blobz`. For `fire-asm` and `memories`,
  the output must be byte-identical to the `.COM` files that the authors made
  with NASM.
- The `dynasty` tests compare `examples/dynasty.asm` with the original intro. To
  run the original also, get
  [siedler_2_cracktro.zip](https://files.scene.org/view/demos/compilations/lost_found_and_more/cracktro/siedler_2_cracktro.zip).
  Put `HT-DNS1.EXE` in the corpus directory as
  `dynasty/ht-dns1.exe`.
