package io

import "testing"

const testHz = 40_000_000

// atLine returns a VGA in the given mode with the beam at the start of a
// scanline.
func atLine(mode uint8, line uint64) *VGA {
	v := NewVGA(testHz)
	v.SetMode(mode)
	v.Advance(line * v.lineLen)
	return v
}

func render(v *VGA) *Frame {
	var f Frame
	v.Render(&f, false, 0, 0, 0)
	return &f
}

func (f *Frame) red(x, y int) uint8 { return f.Pix[(y*f.W+x)*4] }

// A palette change while the beam draws must split the picture there.
func TestPaletteSplitsPicture(t *testing.T) {
	for _, tc := range []struct {
		mode  uint8
		split int // first row with the new colour
	}{{0x03, 100}, {0x13, 50}, {0x12, 120}} {
		v := atLine(tc.mode, 100)
		v.SetDAC(0, 63, 0, 0)
		f := render(v)
		if got := f.red(0, tc.split-1); got != 0 {
			t.Errorf("mode %02Xh: row %d already changed", tc.mode, tc.split-1)
		}
		if got := f.red(0, tc.split); got != 255 {
			t.Errorf("mode %02Xh: row %d red = %d, want 255", tc.mode, tc.split, got)
		}
	}
}

func TestPaletteInHBlankShowsOnNextLine(t *testing.T) {
	v := atLine(0x03, 100)
	v.Advance(v.lineLen * 9 / 10)
	for _, b := range []uint8{63, 0, 0} {
		v.Out8(0x3C9, b)
	}
	f := render(v)
	if f.red(0, 100) != 0 || f.red(0, 101) != 255 {
		t.Errorf("red at rows 100, 101 = %d, %d, want 0, 255", f.red(0, 100), f.red(0, 101))
	}
}

// Changes from an earlier frame and from the retrace cover the full picture.
func TestPaletteAcrossRetrace(t *testing.T) {
	v := atLine(0x03, 100)
	v.SetDAC(0, 63, 0, 0)
	v.Advance(v.CyclesToVBlank())
	if f := render(v); f.red(0, 0) != 255 {
		t.Error("change from the previous frame is missing at the top")
	}
	v.SetDAC(0, 0, 0, 0)
	if f := render(v); f.red(0, 0) != 0 {
		t.Error("change in the retrace is missing at the top")
	}
	if len(v.dacLog) != 0 {
		t.Errorf("%d log entries after the retrace", len(v.dacLog))
	}
}

func TestPlanarWriteAfterModeSet(t *testing.T) {
	v := NewVGA(testHz)
	v.SetMode(0x12)
	v.Write(0xA0000, 0xA5)
	for p := range v.Planes {
		if v.Planes[p][0] != 0xA5 {
			t.Errorf("plane %d = %02X, want A5", p, v.Planes[p][0])
		}
	}
}

func TestFontBlocks(t *testing.T) {
	v := NewVGA(testHz)
	solid := make([]byte, 16)
	for i := range solid {
		solid[i] = 0xFF
	}
	for block := uint8(1); block < 8; block++ {
		v.SetMode(3)
		v.LoadFont(block, 'A', 16, solid)
		v.Planes[0][0], v.Planes[1][0] = 'A', 0x0F // attribute bit 3 set: map A
		v.Planes[0][1], v.Planes[1][1] = 'A', 0x07 // map B
		v.Out8(0x3C4, 3)
		v.Out8(0x3C5, block&3<<2|block&4<<3)
		f := render(v)
		if f.red(0, 0) != 255 {
			t.Errorf("block %d: map A does not show the loaded glyph", block)
		}
		if f.red(8, 0) != 0 {
			t.Errorf("block %d: map B does not show the ROM glyph", block)
		}
	}
	// A short glyph clears the rows below it.
	v.SetMode(3)
	v.LoadFont(0, 0xDB, 8, solid[:8])
	v.Planes[0][0], v.Planes[1][0] = 0xDB, 0x0F
	if f := render(v); f.red(0, 7) != 255 || f.red(0, 8) != 0 {
		t.Error("8-row glyph is not followed by blank rows")
	}
}
