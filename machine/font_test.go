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
