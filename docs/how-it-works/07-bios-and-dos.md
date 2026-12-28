# 7. BIOS and DOS

[← Sound](06-sound.md) · [Contents](README.md#contents) · [The assembler →](08-assembler.md)

Most programs do not control all the hardware directly. Two layers supply
services. Programs call both layers with `int`:

```mermaid
flowchart TD
    P["Program"] -->|"int 21h: files, text, memory, exit"| DOS
    P -->|"int 10h, 16h, 1Ah: screen, keys, clock"| BIOS
    P -->|"in, out, video memory"| HW["Hardware"]
    DOS -->|console| BIOS
    DOS -->|files| HOST["Folder on the host"]
    BIOS --> HW
```

By convention, `AH` contains the number of the function. The results are in
registers. DOS sets the carry flag to show an error.

## Services in Go, entrances in ROM

The services are Go code, but this must not be visible to programs. Programs
read vectors, replace them and jump to the old handler. Thus, each vector must
point to real machine code.

For this reason, the BIOS puts small **stubs** in ROM at segment `F000`:

```nasm
; the stub for int 10h, at F000:0300
    db 0F1h, 10h     ; trap: call Go service 10h
    iret
```

`F1h` is a debug opcode that programs rarely use. When the CPU executes it *from
the BIOS segment*, it reads one more byte and calls the Go function for that
number. In all other segments, it operates as on a real 386.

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

Hooks and chains are ordinary jumps. They need no special support:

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
| `F000:0800` + *n* × 16 | stub that waits, for service *n* |
| `F000:A000` | 8×16 font |
| `F000:B000` | 8×8 font |
| `F000:E000` | one `iret`, for all unused vectors |
| `F000:FA6E` | first 128 characters of the 8×8 font, at the same address as in the first IBM PC |
| `F000:FFF0` | reset entry |

`Install` in [`bios.go`](../../emulator/bios/bios.go) writes the ROM, the vector
table and the BIOS data area. Then it locks the ROM. The machine does not boot.
`machine.New` prepares this state directly, and the loader sets `CS:IP` to the
program.

## Services that wait

`int 16h` waits for a key. If the Go function waited, the virtual clock would
stop. Then there would be no timer ticks, and the music would stop.

Thus, a Go service never waits. The stub waits, with ordinary instructions:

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

While the program waits, the timer, the hooked interrupts and the sound
continue. The stubs for `int 15h` (timed wait) and `int 21h` (read a character
or a line) operate in the same way.

## DOS

[`emulator/dos/`](../../emulator/dos) supplies `int 20h` and `int 21h`:

- **Console output** goes through the BIOS teletype function to the emulated
  screen. DOS also copies it to the standard output of the host. Thus, headless
  runs can print.
- **Memory** is a list of blocks. At the start, the program owns one block that
  extends to 640 KB, minus 1 KB.
- **Exit** stops the machine. The exit code of the program becomes the exit code
  of `asm-emu`.

### Files

A program sees a drive, `C:`. This drive is the directory that contains the
program:

```mermaid
flowchart LR
    N["C:\DATA\Logo.Bin"] --> D["Drop drive and<br/>leading slash"]
    D --> U{"Contains '..'?"}
    U -->|yes| X["Error"]
    U -->|no| J["Join with the<br/>program's folder"]
    J --> I["Match the file name,<br/>ignoring case"]
    I --> F["Host file"]
```

Programs can create, change and delete files in that directory.

The path check prevents names that go out of the directory, but DOS follows
symbolic links. **Do not use this check as protection against hostile
programs.**

### Not supported

- `.EXE` files
- a call to start a different program (`int 21h/4Bh`)
- calls to create or remove directories
- disk access through `int 13h`.

For a list of all supported functions, refer to the [manual](../../MANUAL.md).

[← Sound](06-sound.md) · [Contents](README.md#contents) · [The assembler →](08-assembler.md)
