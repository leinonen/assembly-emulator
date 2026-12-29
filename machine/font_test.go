package machine

import (
	"bytes"
	"testing"

	"assembly-emulator/emulator"
	"assembly-emulator/font"
)

// Every pointer a program can get to the 8x8 ROM font must lead to intact
// glyphs that do not run past the end of the segment.
func TestROMFont8x8(t *testing.T) {
	m := newTestMachine(nil)
	check := func(name string, seg, off uint16, first, count int) {
		t.Helper()
		if int(off)+count*8 > 0x10000 {
			t.Errorf("%s: %04X:%04X runs past the segment end", name, seg, off)
			return
		}
		for i := 0; i < count; i++ {
			var want, got [8]byte
			for y := range want {
				want[y] = font.CP437Font[first+i][y*2]
				got[y] = m.Mem.Read8(emulator.Linear(seg, uint32(off)+uint32(i*8+y)))
			}
			if got != want {
				t.Errorf("%s: char %02Xh = % X, want % X", name, first+i, got, want)
				return
			}
		}
	}
	check("fixed address", 0xF000, 0xFA6E, 0, 128)
	check("INT 1Fh", m.Mem.Read16(0x1F*4+2), m.Mem.Read16(0x1F*4), 128, 128)

	// mov ax,1130h / mov bh,N / int 10h / hlt
	fontInfo := func(bh byte) (seg, off uint16) {
		code := []byte{0xB8, 0x30, 0x11, 0xB7, bh, 0xCD, 0x10, 0xF4}
		if err := m.LoadCOM(code, ""); err != nil {
			t.Fatal(err)
		}
		for i := 0; i < 100 && !m.CPU.Halted; i++ {
			if err := m.Step(); err != nil {
				t.Fatal(err)
			}
		}
		if !m.CPU.Halted {
			t.Fatal("program did not reach hlt")
		}
		return m.CPU.ES(), m.CPU.BP()
	}
	seg, off := fontInfo(3)
	check("INT 10h/1130h BH=3", seg, off, 0, 256)
	seg, off = fontInfo(4)
	check("INT 10h/1130h BH=4", seg, off, 128, 128)

	var reset [5]byte
	for i := range reset {
		reset[i] = m.Mem.Read8(0xFFFF0 + uint32(i))
	}
	if !bytes.Equal(reset[:], []byte{0xEA, 0x00, 0x00, 0x00, 0xF0}) {
		t.Errorf("reset entry = % X", reset)
	}
}

// INT 10h AH=11h must change the glyphs on the text screen and the INT 43h
// vector, and a mode set must bring the ROM font back.
func TestLoadTextFont(t *testing.T) {
	m := newTestMachine(nil)
	run := func(code []byte) {
		t.Helper()
		if err := m.LoadCOM(code, ""); err != nil {
			t.Fatal(err)
		}
		for i := 0; i < 1000 && !m.CPU.Halted; i++ {
			if err := m.Step(); err != nil {
				t.Fatal(err)
			}
		}
		if !m.CPU.Halted {
			t.Fatal("program did not reach hlt")
		}
	}
	glyph := func(ch int) (g [16]byte) {
		copy(g[:], m.VGA.Planes[2][ch*32:])
		return g
	}

	m.Mem.Write16(0x43*4, 0)
	code := []byte{
		0xB8, 0x24, 0x11, 0xB3, 0x08, 0xCD, 0x10, // mov ax,1124h / mov bl,8 / int 10h
		0xB8, 0x00, 0x11, 0xBB, 0x00, 0x10, // mov ax,1100h / mov bx,1000h
		0xB9, 0x01, 0x00, 0xBA, 0x41, 0x00, // mov cx,1 / mov dx,'A'
		0xBD, 0x19, 0x01, 0xCD, 0x10, 0xF4, // mov bp,glyph / int 10h / hlt
	}
	want := [16]byte{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
	run(append(code, want[:]...))
	if got := glyph('A'); got != want {
		t.Errorf("loaded glyph = % X", got)
	}
	if got := glyph('B'); got != font.CP437Font['B'] {
		t.Errorf("next glyph changed: % X", got)
	}
	if seg, off := m.Mem.Read16(0x43*4+2), m.Mem.Read16(0x43*4); seg != 0xF000 || off != 0xA000 {
		t.Errorf("INT 43h = %04X:%04X, want F000:A000", seg, off)
	}
	if rows := m.Mem.Read8(0x484); rows != 24 {
		t.Errorf("BDA rows-1 = %d, want 24", rows)
	}

	run([]byte{0xB8, 0x03, 0x00, 0xCD, 0x10, 0xF4}) // mov ax,3 / int 10h / hlt
	if got := glyph('A'); got != font.CP437Font['A'] {
		t.Errorf("glyph after mode set = % X", got)
	}
}
