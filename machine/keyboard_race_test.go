package machine

import "testing"

// Keys arrive from another goroutine while the timer interrupt is running
// flat out. Run with -race to check that the devices are not shared.
func TestKeysFromAnotherGoroutine(t *testing.T) {
	code := []byte{
		0xB0, 0x36, 0xE6, 0x43, // mov al,36h / out 43h,al
		0xB0, 0x40, 0xE6, 0x40, // mov al,40h / out 40h,al
		0xB0, 0x00, 0xE6, 0x40, // mov al,0 / out 40h,al   (fast timer)
		0xB9, 0xC8, 0x00, // mov cx,200
		0x30, 0xE4, 0xCD, 0x16, // l: xor ah,ah / int 16h
		0xE2, 0xFA, // loop l
		0xB8, 0x00, 0x4C, 0xCD, 0x21, // mov ax,4C00h / int 21h
	}
	m := newTestMachine(nil)
	m.Opts.MaxInsns = 50_000_000
	if err := m.LoadCOM(code, ""); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- m.Run() }()
	for {
		select {
		case err := <-done:
			if err != nil {
				t.Fatal(err)
			}
			if !m.Exited() {
				t.Fatal("program stopped receiving keys")
			}
			return
		default:
			if !m.KBD.HasPending() {
				m.TypeKey(0x1E, false)
			}
		}
	}
}
