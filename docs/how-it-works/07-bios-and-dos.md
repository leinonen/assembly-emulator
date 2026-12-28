# 7. BIOS and DOS

[← Sound](06-sound.md) · [Contents](README.md#contents) · [The assembler →](08-assembler.md)

Programs rarely talk to all the hardware themselves. Two layers of ready-made
services help, both called with `int`:

```mermaid
flowchart TD
    P["Program"] -->|"int 21h: files, text, memory, exit"| DOS
    P -->|"int 10h, 16h, 1Ah: screen, keys, clock"| BIOS
    P -->|"in, out, video memory"| HW["Hardware"]
    DOS -->|console| BIOS
    DOS -->|files| HOST["Folder on the host"]
    BIOS --> HW
```

By convention `AH` holds the number of the wanted function. Results come back
in registers, and DOS reports errors by setting the carry flag.

## Services in Go, entrances in ROM

The services are written in Go, but programs must not notice. They read
vectors, replace them, and jump to the old handler when done. For that to work,
each vector has to point at real machine code.

So the BIOS puts small **stubs** in ROM at segment `F000`:

```nasm
; the stub for int 10h, at F000:0300
    db 0F1h, 10h     ; trap: call Go service 10h
    iret
```

`F1h` is a rarely used debugging opcode. When it runs *from the BIOS segment*,
the CPU reads one more byte and calls the Go function for that number. Anywhere
else it behaves as on a real 386.

```mermaid
sequenceDiagram
    participant P as Program
    participant C as CPU
    participant R as ROM stub
    participant G as Go service

    P->>C: int 10h
    C->>C: push FLAGS, CS, IP
    C->>R: jump to F000:0300
    R->>G: F1 10
    G->>G: read registers, do the work,<br/>write results
    G-->>R: return
    R->>P: iret
```

Hooks and chains work without any special support, since they are ordinary
jumps:

```mermaid
flowchart LR
    V["Vector 09h"] --> H["Program's handler"]
    H -->|"jmp far to the old vector"| S["ROM stub"]
    S --> G["Go service"]
```

### What is in the ROM

| Address | Contents |
|---|---|
| `F000:0100` | `int 08h`, the timer handler |
| `F000:0140` | `int 09h`, the keyboard handler |
| `F000:0200` + *n* × 16 | stub for service *n* |
| `F000:0800` + *n* × 16 | waiting stub for service *n* |
| `F000:A000` | 8×16 font |
| `F000:B000` | 8×8 font |
| `F000:E000` | a lone `iret`, for all unused vectors |
| `F000:FA6E` | first 128 characters of the 8×8 font, at the address used since the first IBM PC |
| `F000:FFF0` | reset entry |

`Install` in [`bios.go`](../../emulator/bios/bios.go) writes all of this, the
vector table and the BIOS data area, and then locks the ROM. The machine does
not boot: `machine.New` prepares this state directly, and the loader sets
`CS:IP` to the program.

## Services that wait

`int 16h` waits for a key. If the Go function simply waited, the virtual clock
would stop. No timer tick could fire, and the music would freeze.

Therefore a Go service never waits. The stub does, using ordinary
instructions:

```nasm
.again:
    db 0F1h, 16h     ; trap: is there a key?
    sti
    hlt              ; sleep until any interrupt
    jmp .again
    iret             ; the service jumps here when it is done
```

```mermaid
flowchart TD
    A["Trap: try the service"] --> B{"Can it finish?"}
    B -->|"yes: move IP past the loop"| E["iret to the program"]
    B -->|no| C["sti, hlt"]
    C --> D["Interrupt: timer, keyboard..."]
    D --> A
```

While the program waits, the timer, hooked interrupts and sound all continue.
The stubs for `int 15h` (timed wait) and `int 21h` (reading a character or a
line) work the same way.

## DOS

[`emulator/dos/`](../../emulator/dos) provides `int 20h` and `int 21h`:

- **Console output** goes through the BIOS teletype function to the emulated
  screen, and is copied to the host's standard output. That is why headless
  runs can print.
- **Memory** is a list of blocks. The program starts out owning one that spans
  everything up to 640 KB, less 1 KB.
- **Exit** stops the machine, and the exit code becomes that of `asm-emu`.

### Files

A program sees a drive, `C:`, that is really the folder it was started from:

```mermaid
flowchart LR
    N["C:\DATA\Logo.Bin"] --> D["Drop drive and<br/>leading slash"]
    D --> U{"Contains '..'?"}
    U -->|yes| X["Error"]
    U -->|no| J["Join with the<br/>program's folder"]
    J --> I["Match the file name,<br/>ignoring case"]
    I --> F["Host file"]
```

Programs can create, change and delete files in that folder. The path check
keeps names from climbing out of it, but symbolic links are followed, so treat
it as a convenience and not as protection against hostile programs.

### Not supported

`.EXE` files, starting other programs (`int 21h/4Bh`), creating or removing
directories, and disk access through `int 13h`. The [manual](../../MANUAL.md)
lists everything that is supported.

[← Sound](06-sound.md) · [Contents](README.md#contents) · [The assembler →](08-assembler.md)
