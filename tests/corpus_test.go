// Package tests runs every example and (when available) a corpus of
// real-world DOS programs on the emulator headlessly.
package tests

import (
	"hash/fnv"
	"os"
	"path/filepath"
	"testing"
	"time"

	"assembly-emulator/assembler"
	emio "assembly-emulator/emulator/io"
	"assembly-emulator/font"
	"assembly-emulator/machine"
)

func fixedClock() time.Time { return time.Date(1995, 6, 1, 12, 0, 0, 0, time.UTC) }

// runProgram runs a .COM image for about a second of virtual time, records
// the video mode and whether the screen has content, then presses ESC
// (make+break) so key-driven demos exit, and runs to completion or the
// instruction limit.
type runResult struct {
	m        *machine.Machine
	mode     uint8
	nonblank bool
}

func runProgram(t *testing.T, image []byte, maxInsns uint64) runResult {
	t.Helper()
	m := machine.New(machine.Options{Unlimited: true, Root: t.TempDir(), Clock: fixedClock, MaxInsns: maxInsns})
	if err := m.LoadCOM(image, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.RunCycles(m.Opts.CPUHz); err != nil { // ~1 s virtual
		t.Fatalf("run: %v", err)
	}
	r := runResult{m: m, mode: m.VGA.Mode}
	for p := 0; p < 4 && !r.nonblank; p++ {
		for _, b := range m.VGA.Planes[p][:16000] {
			if b != 0 {
				r.nonblank = true
				break
			}
		}
	}
	if !m.Exited() {
		m.TypeKey(0x01, false) // ESC
		if err := m.Run(); err != nil {
			t.Fatalf("run: %v", err)
		}
	}
	return r
}

func TestExamples(t *testing.T) {
	files, _ := filepath.Glob("../examples/*.asm")
	if len(files) == 0 {
		t.Skip("no examples")
	}
	for _, f := range files {
		f := f
		t.Run(filepath.Base(f), func(t *testing.T) {
			t.Parallel()
			src, err := os.ReadFile(f)
			if err != nil {
				t.Fatal(err)
			}
			bin, err := assembler.Assemble(src, assembler.Options{Filename: f})
			if err != nil {
				t.Fatalf("assemble: %v", err)
			}
			r := runProgram(t, bin, 20_000_000)
			mode := uint8(0x13)
			if filepath.Base(f) == "dynasty.asm" {
				mode = 0x03 // it shows a text screen first, then mode 0Dh
			}
			if r.mode != mode {
				t.Errorf("expected mode %02Xh, got %02Xh", mode, r.mode)
			}
			if !r.nonblank {
				t.Errorf("screen is blank")
			}
		})
	}
}

// TestCorpus assembles and runs real-world programs from $ASM_EMU_CORPUS_DIR
// (see README): each entry is a directory containing .asm and/or .com files.
func TestCorpus(t *testing.T) {
	dir := os.Getenv("ASM_EMU_CORPUS_DIR")
	if dir == "" {
		home, _ := os.UserHomeDir()
		dir = filepath.Join(home, ".cache", "asm-emu", "corpus")
	}
	programs := []struct {
		asm, com string
		checkBin bool // shipped .com must match our assembly
		mode     uint8
	}{
		{"fire-asm/fire.asm", "fire-asm/fire.com", true, 0x13},
		{"memories/fx2.asm", "memories/fx2.com", true, 0x13},
		{"memories/memories-test.asm", "", false, 0x13},
		{"", "blobz/blobz.com", false, 0x13},
		{"", "squid1/squid1.com", false, 0x03},
	}
	found := false
	for _, p := range programs {
		name := p.asm
		if name == "" {
			name = p.com
		}
		t.Run(name, func(t *testing.T) {
			var image []byte
			if p.asm != "" {
				src, err := os.ReadFile(filepath.Join(dir, p.asm))
				if err != nil {
					t.Skipf("corpus file missing: %v", err)
				}
				found = true
				bin, err := assembler.Assemble(src, assembler.Options{Filename: p.asm})
				if err != nil {
					t.Fatalf("assemble: %v", err)
				}
				if p.checkBin {
					want, err := os.ReadFile(filepath.Join(dir, p.com))
					if err == nil && string(want) != string(bin) {
						t.Errorf("assembled output differs from shipped %s", p.com)
					}
				}
				image = bin
			} else {
				b, err := os.ReadFile(filepath.Join(dir, p.com))
				if err != nil {
					t.Skipf("corpus file missing: %v", err)
				}
				found = true
				image = b
			}
			r := runProgram(t, image, 30_000_000)
			if r.mode != p.mode {
				t.Errorf("mode %02Xh after 1s", r.mode)
			}
			if !r.nonblank {
				t.Errorf("screen is blank")
			}
		})
	}
	if !found {
		t.Skip("corpus not available")
	}
}

// TestSquid1 checks the SQUID1 BBS intro (cld & The Doctor, 1994): raster
// bars from a palette change on each scanline, a reprogrammed text font,
// AdLib music and a main loop that keeps up with the retrace.
func TestSquid1(t *testing.T) {
	dir := os.Getenv("ASM_EMU_CORPUS_DIR")
	if dir == "" {
		home, _ := os.UserHomeDir()
		dir = filepath.Join(home, ".cache", "asm-emu", "corpus")
	}
	image, err := os.ReadFile(filepath.Join(dir, "squid1", "squid1.com"))
	if err != nil {
		t.Skipf("corpus file missing: %v", err)
	}
	m := machine.New(machine.Options{Unlimited: true, Root: t.TempDir(), Clock: fixedClock, MaxInsns: 30_000_000})
	if err := m.LoadCOM(image, ""); err != nil {
		t.Fatal(err)
	}
	m.RenderFrames = true
	run := func(cycles uint64) {
		t.Helper()
		if err := m.RunCycles(cycles); err != nil {
			t.Fatal(err)
		}
	}
	run(m.Opts.CPUHz)

	const angle = 0x8000 + 0x89C // the intro increments it once per frame
	a0, f0 := m.Mem.Read8(angle), m.VGA.Frames
	run(m.Opts.CPUHz)
	if steps, frames := uint64(m.Mem.Read8(angle)-a0), m.VGA.Frames-f0; steps+1 < frames || steps > frames+1 {
		t.Errorf("main loop ran %d times in %d frames", steps, frames)
	}

	var f emio.Frame
	m.Frame(&f)
	colors := map[[3]byte]bool{}
	for y := 0; y < f.H; y++ {
		p := f.Pix[y*f.W*4:] // column 0 is background
		colors[[3]byte{p[0], p[1], p[2]}] = true
	}
	if len(colors) < 30 {
		t.Errorf("%d background colors, want at least 30", len(colors))
	}
	if string(m.VGA.Planes[2]['P'*32:][:16]) == string(font.CP437Font['P'][:]) {
		t.Error("text font was not reprogrammed")
	}
	if m.OPL.KeyOns == 0 {
		t.Error("no AdLib notes")
	}

	m.TypeKey(0x01, false) // ESC
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if !m.Exited() {
		t.Error("ESC did not end the intro")
	}
}

// pollTap calls a function at each read of the keyboard data port.
type pollTap struct {
	*emio.Keyboard
	poll func()
}

func (p pollTap) In8(port uint16) uint8 {
	p.poll()
	return p.Keyboard.In8(port)
}

// TestUWLoaderPort hashes the video memory and the palette for the first 600
// passes of the main loop of examples/uwloader.asm, which reads port 60h once
// per pass. The expected hash is from frames that were identical to those of
// the original UWLOADER.EXE. Then it checks that ESC ends the program.
func TestUWLoaderPort(t *testing.T) {
	t.Parallel()
	const (
		src    = "../examples/uwloader.asm"
		frames = 600
		want   = uint64(0x8e4ff55653786957)
	)
	text, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	image, err := assembler.Assemble(text, assembler.Options{Filename: src})
	if err != nil {
		t.Fatal(err)
	}
	m := machine.New(machine.Options{Unlimited: true, Root: t.TempDir(), Clock: fixedClock, MaxInsns: 400_000_000})
	h, n := fnv.New64a(), 0
	m.Bus.Map(0x60, 0x60, pollTap{m.KBD, func() {
		if n++; n > frames {
			return
		}
		for p := range m.VGA.Planes {
			h.Write(m.VGA.Planes[p][:])
		}
		for _, rgb := range m.VGA.DAC {
			h.Write(rgb[:])
		}
		if n == frames {
			m.KeyDown(0x01, false) // hold ESC: the program polls once per frame
		}
	}})
	if err := m.LoadCOM(image, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if got := h.Sum64(); n < frames || got != want {
		t.Errorf("hash of %d frames = %#x, want %#x", min(n, frames), got, want)
	}
	if !m.Exited() {
		t.Error("ESC did not end the intro")
	}
}

// pulseTap calls a function for each byte written to PIT channel 2.
type pulseTap struct {
	*emio.PIT
	pulse func(uint8)
}

func (p pulseTap) Out8(port uint16, v uint8) {
	p.pulse(v)
	p.PIT.Out8(port, v)
}

// dynastyHashes runs a version of the Dynasty intro. It hashes the visible
// video memory and the palette for the first frames of the main loop that poll
// port 60h, and the first speaker pulses. Then it checks that ESC ends the
// intro.
func dynastyHashes(t *testing.T, image []byte) (video, sound uint64) {
	t.Helper()
	const frames, pulses = 500, 100_000
	m := machine.New(machine.Options{Unlimited: true, Root: t.TempDir(), Clock: fixedClock, MaxInsns: 100_000_000})
	hv, hs, nv, ns := fnv.New64a(), fnv.New64a(), 0, 0
	m.Bus.Map(0x42, 0x42, pulseTap{m.PIT, func(v uint8) {
		if ns++; ns <= pulses {
			hs.Write([]byte{v})
		}
	}})
	m.Bus.Map(0x60, 0x60, pollTap{m.KBD, func() {
		if nv++; nv > frames {
			return
		}
		for p := range m.VGA.Planes {
			hv.Write(m.VGA.Planes[p][:8000])
		}
		for _, rgb := range m.VGA.DAC[:16] {
			hv.Write(rgb[:])
		}
		if nv == frames {
			m.KeyDown(0x01, false)
		}
	}})
	if err := m.Load(image, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if nv < frames || ns < pulses {
		t.Errorf("only %d frames and %d pulses", nv, ns)
	}
	if !m.Exited() {
		t.Error("ESC did not end the intro")
	}
	return hv.Sum64(), hs.Sum64()
}

// The hashes of the original intro, which the port must also give.
const (
	dynastyVideo = uint64(0xa01b322782763e47)
	dynastySound = uint64(0x9d9e650bf021e7a4)
)

func checkDynasty(t *testing.T, image []byte) {
	t.Helper()
	video, sound := dynastyHashes(t, image)
	if video != dynastyVideo {
		t.Errorf("video hash = %#x, want %#x", video, dynastyVideo)
	}
	if sound != dynastySound {
		t.Errorf("sound hash = %#x, want %#x", sound, dynastySound)
	}
}

func TestDynastyPort(t *testing.T) {
	t.Parallel()
	const src = "../examples/dynasty.asm"
	text, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	image, err := assembler.Assemble(text, assembler.Options{Filename: src})
	if err != nil {
		t.Fatal(err)
	}
	checkDynasty(t, image)
}

// TestDynastyOriginal runs the original .EXE, whose protection single-steps
// its own code with the trap flag.
func TestDynastyOriginal(t *testing.T) {
	t.Parallel()
	dir := os.Getenv("ASM_EMU_CORPUS_DIR")
	if dir == "" {
		home, _ := os.UserHomeDir()
		dir = filepath.Join(home, ".cache", "asm-emu", "corpus")
	}
	image, err := os.ReadFile(filepath.Join(dir, "dynasty", "ht-dns1.exe"))
	if err != nil {
		t.Skipf("corpus file missing: %v", err)
	}
	checkDynasty(t, image)
}
