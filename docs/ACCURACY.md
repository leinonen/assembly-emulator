# CPU accuracy

The [SingleStepTests](https://github.com/SingleStepTests) suites validate the
CPU core. The data in these suites comes from a real Intel 8088 and a real
80386EX. Each opcode file contains thousands of random instructions. For each
instruction, the file gives the full register and memory state before and after.

To run the suites, use these commands:

```
# fast sample (300 tests per opcode file, ~1 minute)
go test ./tests/singlestep

# everything (~10 minutes)
SINGLESTEP_FULL=1 go test ./tests/singlestep
```

The tests look for the suites in `~/.cache/asm-emu/singlestep/{8088,80386}`.
Clone `SingleStepTests/8088` and `SingleStepTests/80386` into that directory. To
use a different location, set `SINGLESTEP_8088_DIR` or `SINGLESTEP_386_DIR`. If
the data is not there, Go skips the tests.

## Results

| Suite | Files | Status |
|-------|-------|--------|
| 8088 v2 (3.2 M instructions) | 324 | all pass |
| 80386 real mode (2.3 M instructions) | 941 | 933 pass, 8 excluded (refer to the known deviations) |

The tests ignore the undefined flag bits that the metadata of the suites gives.

## Modeled quirks

The hardware data shows some unusual behavior. The emulator does the same.

On the 8088:

- `PUSH SP` pushes the decremented value.
- A divide fault pushes the address of the next instruction.
- `IDIV` faults on a quotient of exactly -128 or -32768.
- A `REP` prefix on `IDIV` negates the quotient.
- The CPU does not mask shift counts.
- `D0-D3 /6` is `SETMO`, `0F` is `POP CS`, and `F1` is `LOCK`.
- `60-6F`, `C0/C1` and `C8/C9` are aliases of later opcodes.
- `AAA` and `AAS` adjust AL and AH as separate bytes.
- `DAA` and `DAS` use the 8086 gate logic for the high digit
  (`CF | b7·(b6 | b5 | b4·(¬AF ∧ low>9))`).

On the 386:

- Real mode has segment limit checks that raise `#GP` or `#SS`. The CPU pushes
  no error code. The registers go back to their values at the start of the
  instruction.
- `LOCK` raises `#UD` on a form that cannot have a lock, or on a register
  destination.
- A 32-bit control transfer to an offset above `FFFFh` raises `#GP`.
- `POPA` keeps the registers that it popped before a fault.
- `POPAD` loads the high half of ESP from the slot that it skips.
- 16-bit `SHLD` and `SHRD` with a count above 16 calculate
  `src<<(n-16) | src>>(32-n)`.
- An 8-bit shift by 16 or 24 gives the same CF as a shift by 8.
- The SIB "no index" rows scale the base register.
- `BT` with a bit offset in a register accesses memory in units of the operand
  size.
- A far pointer load wraps the second word in the segment.
- `o32 POP sreg` reads only 16 bits.
- `AAM 0` updates the flags before the fault.

## Known deviations (excluded test files)

| Opcode | Deviation |
|--------|-----------|
| `60` (`PUSHAD`) | Real hardware writes a part of the stack data before a `#SS` near the 64K wrap. The emulator does not (8 / 2500 tests). |
| `A5`, `AB` with `a32 rep` | A `REP MOVS/STOS` can overwrite its own instruction bytes. Real hardware then continues from the prefetch queue. The emulator has no prefetch queue (1 / 2500 each). |
| `F6 /7` (`IDIV r/m8`) | For some negative quotients that overflow, the 386 gives `AL=80h` and a truncated remainder, not `#DE` (9 / 5000). |
| `D4 00` (`AAM 0`) | For some AH values, PF is different in the flags image that the divide fault pushes (5 / 2500). |
| `E5`/`ED` (`IN eax`) | The 386EX test board reads `7FFFFFFF` from an open bus, but not each time. The result is nondeterministic. |

## Other simplifications

- There is no prefetch queue and no cycle-accurate timing. A small table gives a
  fixed cost for each instruction. The table only drives the virtual clock (PIT,
  vertical retrace, keyboard repeat).
- The CPU has real mode only. There is no protected mode, V86 mode or paging.
  The CPU accepts `MOV CR0` and `LMSW`, but they do not change the mode.
- The x87 calculates in IEEE double precision. It converts the 80-bit formats
  when it loads and stores them. It does not model denormals or exceptions. All
  exceptions are masked.
- A20 is on by default. Thus, programs can use the HMA, as with HIMEM.SYS.
- In `machine`, port I/O (`IN`/`OUT`/`INS`/`OUTS`) uses approximately 1 µs of
  virtual time (ISA wait states). In the test suites, the CPU operates without
  `machine`, and port I/O has no added cost.
- The CPU samples the trap flag before each instruction and traps after it. A
  `REP` instruction traps one time at its end, not after each iteration.
- The VGA renderer uses one palette for each scanline. A palette change in the
  middle of a line changes the full line.
- The renderer reads the video memory, the fonts and all other VGA registers at
  the start of the vertical retrace. Thus, a change to these in the middle of a
  frame does not split the picture.
- Text mode always shows 25 rows of 8×16 characters. The ninth pixel column of
  real VGA characters is not there.

## Sound

The OPL2 is a practical FM model with two operators. It is not a bit-exact
YM3812:

- Formulas give the log-sine and exponent tables. They are not copies of the
  chip ROMs. Thus, the low bits of the samples are different.
- Envelope rates agree with the times in the data sheet, not with the exact rate
  counter. At rate 4, the decay is 96 dB in 39.3 s and the attack is 2.83 s. The
  decay time becomes half after each four rate steps. The attack curve is an
  approximation.
- The envelopes and LFOs use the 48 kHz output rate. This is approximately 3.5%
  slower than the 49716 Hz of the chip. The pitch is exact.
- The model stores the rhythm mode bit (register BDh bit 5), but channels 6-8
  stay melodic. It ignores CSW/NTS (register 08h). The IRQ line has no
  connection.
- Timer flags change when the CPU next moves the clock. Thus, they can be up to
  1 ms late while the CPU is halted.
- The PC speaker is an ideal square wave through a one-pole low-pass filter. In
  PIT mode 0 (PWM playback), each output sample is the average of the pulses. The
  time resolution is one instruction.
