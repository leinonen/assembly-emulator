package machine

import (
	"bytes"
	"strings"
	"testing"
	"time"

	"assembly-emulator/emulator"
	emio "assembly-emulator/emulator/io"
)

func newTestMachine(out *bytes.Buffer) *Machine {
	return New(Options{Unlimited: true, Stdout: out, Root: ".", Clock: func() time.Time {
		return time.Date(1992, 1, 1, 12, 0, 0, 0, time.UTC)
	}})
}

// hello.com: mov ah,9 / mov dx,msg / int 21h / mov ax,4C00h / int 21h / msg db 'Hello$'
var helloCOM = []byte{
	0xB4, 0x09, // mov ah,9
	0xBA, 0x0D, 0x01, // mov dx,010Dh
	0xCD, 0x21, // int 21h
	0xB8, 0x00, 0x4C, // mov ax,4C00h
	0xCD, 0x21, // int 21h
	0x90,
	'H', 'e', 'l', 'l', 'o', ',', ' ', 'D', 'O', 'S', '!', 0x0D, 0x0A, '$',
}

func TestHelloCOM(t *testing.T) {
	var out bytes.Buffer
	m := newTestMachine(&out)
	if err := m.LoadCOM(helloCOM, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if !m.Exited() {
		t.Fatal("program did not exit")
	}
	if got := out.String(); got != "Hello, DOS!\n" {
		t.Errorf("stdout = %q", got)
	}
	// Text should also be on the B8000 screen.
	var sb strings.Builder
	for i := 0; i < 11; i++ {
		sb.WriteByte(m.VGA.Planes[0][i])
	}
	if sb.String() != "Hello, DOS!" {
		t.Errorf("text buffer = %q", sb.String())
	}
}

// Program hooks INT 1Ch, spins until the counter reaches 3, then exits.
var timerCOM = []byte{
	// mov ax,cs / mov ds,ax
	0x8C, 0xC8, 0x8E, 0xD8,
	// mov ax,251Ch / mov dx,isr / int 21h
	0xB8, 0x1C, 0x25, 0xBA, 0x1E, 0x01, 0xCD, 0x21,
	// sti
	0xFB,
	// loop: cmp byte [count],3 / jb loop
	0x80, 0x3E, 0x24, 0x01, 0x03, 0x72, 0xF9,
	// mov ax,4C00h / int 21h
	0xB8, 0x00, 0x4C, 0xCD, 0x21,
	0x90, 0x90, 0x90, 0x90, 0x90,
	// isr at 011E: inc byte [cs:count] / iret   (2E FE 06 24 01 CF)
	0x2E, 0xFE, 0x06, 0x24, 0x01, 0xCF,
	// count at 0124
	0x00,
}

func TestTimerInterruptHook(t *testing.T) {
	m := newTestMachine(nil)
	if err := m.LoadCOM(timerCOM, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if !m.Exited() {
		t.Fatal("program did not exit (timer never fired?)")
	}
	if n := m.Mem.Read8(0x8000 + 0x124); n < 3 {
		t.Errorf("count=%d", n)
	}
	ticks := m.Mem.Read32(0x46C)
	if ticks == 0 {
		t.Errorf("BIOS tick counter did not advance")
	}
	// 3 ticks at 18.2 Hz ≈ 0.165 s of virtual time.
	if secs := float64(m.CPU.Cycles) / 40e6; secs < 0.1 || secs > 0.3 {
		t.Errorf("virtual time %.3fs, want ~0.165", secs)
	}
}

// Program waits for a key with INT 16h and prints it.
var keyCOM = []byte{
	0xB4, 0x00, 0xCD, 0x16, // mov ah,0 / int 16h
	0x8A, 0xD0, // mov dl,al
	0xB4, 0x02, 0xCD, 0x21, // mov ah,2 / int 21h
	0xB8, 0x00, 0x4C, 0xCD, 0x21,
}

func TestKeyboardBlockingRead(t *testing.T) {
	var out bytes.Buffer
	m := newTestMachine(&out)
	if err := m.LoadCOM(keyCOM, ""); err != nil {
		t.Fatal(err)
	}
	// Run a while with no key: must idle, not exit.
	if err := m.RunCycles(2_000_000); err != nil {
		t.Fatal(err)
	}
	if m.Exited() {
		t.Fatal("exited without a key")
	}
	m.TypeKey(0x1E, false) // 'a'
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if out.String() != "a" {
		t.Errorf("stdout=%q", out.String())
	}
}

func TestVSyncPolling(t *testing.T) {
	// mov ax,13h / int 10h ; wait for vblank end then start, twice; exit
	code := []byte{
		0xB8, 0x13, 0x00, 0xCD, 0x10,
		0xBA, 0xDA, 0x03, // mov dx,3DAh
		0xB9, 0x02, 0x00, // mov cx,2
		// w1: in al,dx / test al,8 / jnz w1
		0xEC, 0xA8, 0x08, 0x75, 0xFB,
		// w2: in al,dx / test al,8 / jz w2
		0xEC, 0xA8, 0x08, 0x74, 0xFB,
		0xE2, 0xF4, // loop w1
		0xB8, 0x00, 0x4C, 0xCD, 0x21,
	}
	m := newTestMachine(nil)
	if err := m.LoadCOM(code, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if !m.Exited() {
		t.Fatal("did not exit")
	}
	frames := m.VGA.Frames
	if frames < 2 || frames > 3 {
		t.Errorf("frames=%d want 2-3", frames)
	}
	if m.VGA.Mode != 0x13 {
		t.Errorf("mode=%02X", m.VGA.Mode)
	}
}

func TestDefaultPalette13h(t *testing.T) {
	m := newTestMachine(nil)
	m.VGA.SetMode(0x13)
	// Well-known entries of the VGA default palette.
	want := map[int][3]uint8{
		0: {0, 0, 0}, 1: {0, 0, 42}, 15: {63, 63, 63}, 16: {0, 0, 0}, 31: {63, 63, 63},
		32: {0, 0, 63}, 40: {63, 0, 0}, 44: {63, 63, 0}, 48: {0, 63, 0}, 56: {31, 31, 63},
		104: {0, 0, 28}, 176: {0, 0, 16}, 255: {0, 0, 0},
	}
	for i, w := range want {
		if m.VGA.DAC[i] != w {
			t.Errorf("DAC[%d]=%v want %v", i, m.VGA.DAC[i], w)
		}
	}
}

func TestFileIO(t *testing.T) {
	dir := t.TempDir()
	// create "OUT.TXT", write "hi", close, exit
	code := []byte{
		0xB8, 0x00, 0x3C, 0x31, 0xC9, 0xBA, 0x20, 0x01, 0xCD, 0x21, // mov ax,3C00h / xor cx,cx / mov dx,name / int 21h
		0x89, 0xC3, // mov bx,ax
		0xB4, 0x40, 0xB9, 0x02, 0x00, 0xBA, 0x28, 0x01, 0xCD, 0x21, // write 2 bytes from 0128
		0xB4, 0x3E, 0xCD, 0x21, // close
		0xB8, 0x00, 0x4C, 0xCD, 0x21,
		0x90,
		'O', 'U', 'T', '.', 'T', 'X', 'T', 0, // at 0120
		'h', 'i', // at 0128
	}
	m := New(Options{Unlimited: true, Root: dir})
	if err := m.LoadCOM(code, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	data, err := readFile(dir + "/OUT.TXT")
	if err != nil || string(data) != "hi" {
		t.Errorf("file: %q %v", data, err)
	}
	_ = emulator.FlagCF
}

// A program that draws and exits before the first retrace must still leave
// its picture in the frame that the window shows.
func TestFinalFrameAfterQuickExit(t *testing.T) {
	m := newTestMachine(nil)
	m.RenderFrames = true
	if err := m.LoadCOM([]byte{
		0xB8, 0x13, 0x00, 0xCD, 0x10, // mov ax,13h / int 10h
		0x68, 0x00, 0xA0, 0x07, // push 0A000h / pop es
		0x26, 0xC6, 0x06, 0x00, 0x00, 0x0F, // mov byte [es:0],15
		0xC3, // ret
	}, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	var f emio.Frame
	m.Frame(&f)
	if f.W != 320 || f.H != 200 {
		t.Fatalf("frame is %dx%d, want 320x200", f.W, f.H)
	}
	if f.Pix[0] != 255 || f.Pix[4] != 0 {
		t.Errorf("first pixels = %v, want white then black", f.Pix[:8])
	}
}

// testEXE returns an MZ file whose code segment follows a data paragraph. The
// program reads the exit code through a relocated segment value.
func testEXE() []byte {
	module := make([]byte, 0x20)
	module[0] = 0x2A            // data segment 0000: exit code
	copy(module[0x10:], []byte{ // code segment 0001
		0xB8, 0x00, 0x00, // mov ax,0000 (relocated)
		0x8E, 0xD8, // mov ds,ax
		0xA0, 0x00, 0x00, // mov al,[0]
		0xB4, 0x4C, 0xCD, 0x21, // mov ah,4Ch / int 21h
	})
	h := make([]byte, 0x20)
	w := func(off int, v uint16) { h[off], h[off+1] = byte(v), byte(v>>8) }
	copy(h, "MZ")
	w(0x02, 0x40) // bytes in the last page
	w(0x04, 1)    // pages
	w(0x06, 1)    // relocations
	w(0x08, 2)    // header paragraphs
	w(0x0A, 0x10) // extra memory: minimum and maximum
	w(0x0C, 0x20)
	w(0x0E, 2) // SS:SP
	w(0x10, 0x100)
	w(0x16, 1)    // CS (IP = 0)
	w(0x18, 0x1C) // relocation table: 0001:0001
	w(0x1C, 1)
	w(0x1E, 1)
	return append(h, module...)
}

func TestLoadEXE(t *testing.T) {
	m := newTestMachine(nil)
	if err := m.Load(testEXE(), " x"); err != nil {
		t.Fatal(err)
	}
	c := m.CPU
	if c.DS() != 0x800 || c.ES() != 0x800 || c.CS() != 0x811 || c.IP() != 0 || c.SS() != 0x812 || c.SP() != 0x100 {
		t.Errorf("DS=%04X ES=%04X CS:IP=%04X:%04X SS:SP=%04X:%04X", c.DS(), c.ES(), c.CS(), c.IP(), c.SS(), c.SP())
	}
	// PSP (10h) + module (2) + maximum extra memory (20h) paragraphs.
	if top := m.Mem.Read16(0x8002); top != 0x832 {
		t.Errorf("end of program block %04X, want 0832", top)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if !m.Exited() || m.ExitCode() != 0x2A {
		t.Errorf("exited=%v code=%02X, want 2A", m.Exited(), m.ExitCode())
	}
}

func TestLoadEXEDamaged(t *testing.T) {
	for name, change := range map[string]func([]byte){
		"header size": func(b []byte) { b[8] = 0xFF },
		"relocations": func(b []byte) { b[7] = 0xFF },
		"memory":      func(b []byte) { b[0x0B] = 0xFF },
	} {
		image := testEXE()
		change(image)
		if err := newTestMachine(nil).Load(image, ""); err == nil {
			t.Errorf("%s: no error", name)
		}
	}
}

// INT 10h AH=12h BL=31h AL=1 keeps the palette through a mode change.
func TestKeepPalette(t *testing.T) {
	m := newTestMachine(nil)
	if err := m.LoadCOM([]byte{
		0xB8, 0x01, 0x12, 0xB3, 0x31, 0xCD, 0x10, // mov ax,1201h / mov bl,31h / int 10h
		0xBA, 0xC8, 0x03, 0xB0, 0x00, 0xEE, // mov dx,3C8h / mov al,0 / out dx,al
		0x42, 0xB0, 0x2A, 0xEE, 0xEE, 0xEE, // inc dx / mov al,2Ah / out dx,al (3 times)
		0xB8, 0x0D, 0x00, 0xCD, 0x10, // mov ax,0Dh / int 10h
		0xB8, 0x00, 0x4C, 0xCD, 0x21,
	}, ""); err != nil {
		t.Fatal(err)
	}
	if err := m.Run(); err != nil {
		t.Fatal(err)
	}
	if m.VGA.Mode != 0x0D || m.VGA.DAC[0] != [3]uint8{0x2A, 0x2A, 0x2A} {
		t.Errorf("mode %02Xh, color 0 = %v", m.VGA.Mode, m.VGA.DAC[0])
	}
}
