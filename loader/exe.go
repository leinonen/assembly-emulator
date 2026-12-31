package loader

import (
	"encoding/binary"
	"errors"

	"assembly-emulator/emulator"
)

const exeHeaderSize = 28

// IsEXE reports whether image starts with an MZ header. DOS decides this
// from the contents, not from the file name.
func IsEXE(image []byte) bool {
	return len(image) >= exeHeaderSize &&
		(image[0] == 'M' && image[1] == 'Z' || image[0] == 'Z' && image[1] == 'M')
}

// LoadEXE places the load module of an MZ executable at psp+10h, applies the
// relocations and sets up registers as DOS does: DS=ES=PSP, CS:IP and SS:SP
// from the header. The program can use the memory below the paragraph memTop.
// It returns the size in paragraphs of the block that starts at the PSP.
func LoadEXE(c *emulator.CPU, psp, memTop uint16, image []byte) (uint16, error) {
	if !IsEXE(image) {
		return 0, errors.New("not an MZ executable")
	}
	word := func(off int) uint16 { return binary.LittleEndian.Uint16(image[off:]) }

	// The page count includes the last page, which can be partly used.
	size := int(word(4)) * 512
	if last := int(word(2)); last != 0 {
		size += last - 512
	}
	header := int(word(8)) * 16
	if size > len(image) {
		size = len(image) // DOS loads what the file has
	}
	if header < exeHeaderSize || header > size {
		return 0, errors.New("EXE header is damaged")
	}
	module := image[header:size]

	base := psp + 0x10
	avail := int(memTop) - int(psp)
	paras := 0x10 + (len(module)+15)/16
	if paras+int(word(10)) > avail {
		return 0, errors.New("EXE needs more memory than DOS has")
	}
	block := min(paras+int(word(12)), avail)

	relocs, table := int(word(6)), int(word(24))
	if relocs > 0 && table+relocs*4 > len(image) {
		return 0, errors.New("EXE relocation table is damaged")
	}

	linear := uint32(base) << 4
	for i, b := range module {
		c.Mem.Write8(linear+uint32(i), b)
	}
	for i := 0; i < relocs; i++ {
		off, seg := word(table+i*4), word(table+i*4+2)
		addr := uint32(base+seg)<<4 + uint32(off)
		c.Mem.Write16(addr, c.Mem.Read16(addr)+base)
	}

	c.Regs = [8]uint32{}
	c.Segs[emulator.SegDS] = psp
	c.Segs[emulator.SegES] = psp
	c.Segs[emulator.SegSS] = base + word(14)
	c.SetSP(word(16))
	c.Segs[emulator.SegCS] = base + word(22)
	c.EIP = uint32(word(20))
	c.Flags = 0x0202 // IF set
	c.Halted = false
	return uint16(block), nil
}
