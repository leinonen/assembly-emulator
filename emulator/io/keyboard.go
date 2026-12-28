package io

import "sync"

// Keyboard models the 8042 keyboard controller data/status ports with a
// thread-safe scancode queue. Host code queues scancode-set-1 make/break
// codes; each byte raises IRQ1 once the previous byte has been read.
type Keyboard struct {
	mu      sync.Mutex
	queue   []uint8
	pic     *PIC
	current uint8
	full    bool // output buffer full (byte waiting in 60h)
	cmd     uint8
	a20     *bool
	// Typematic repeat driven by the emulator clock.
	repeatCode  uint8
	repeatDelay int64 // cycles until next repeat, <0 = none
	cpuHz       uint64
}

func NewKeyboard(pic *PIC, cpuHz uint64) *Keyboard {
	return &Keyboard{pic: pic, cpuHz: cpuHz, repeatDelay: -1}
}

// SetA20 hooks the A20 gate for the 8042 output-port command.
func (k *Keyboard) SetA20(flag *bool) { k.a20 = flag }

// enqueue appends a make or break code; k.mu must be held.
func (k *Keyboard) enqueue(code uint8, extended bool) {
	if extended {
		k.queue = append(k.queue, 0xE0)
	}
	k.queue = append(k.queue, code)
}

// KeyDown / KeyUp queue make/break codes and manage typematic repeat. They
// may be called from any goroutine, so they never touch the PIC: the machine
// goroutine delivers the bytes and raises IRQ1 from Advance.
func (k *Keyboard) KeyDown(code uint8, extended bool) {
	k.mu.Lock()
	defer k.mu.Unlock()
	k.enqueue(code, extended)
	k.repeatCode = code
	if extended {
		k.repeatCode |= 0x80 // marker, cleared when emitting
	}
	k.repeatDelay = int64(k.cpuHz / 4) // 250 ms initial delay
}

func (k *Keyboard) KeyUp(code uint8, extended bool) {
	k.mu.Lock()
	defer k.mu.Unlock()
	rc := k.repeatCode
	if extended {
		rc &^= 0x80
	}
	if rc == code {
		k.repeatDelay = -1
	}
	k.enqueue(code|0x80, extended)
}

// Advance drives typematic repeat (30 Hz) and delivers queued bytes.
func (k *Keyboard) Advance(cycles uint64) {
	k.mu.Lock()
	defer k.mu.Unlock()
	if k.repeatDelay >= 0 {
		k.repeatDelay -= int64(cycles)
		if k.repeatDelay <= 0 {
			k.repeatDelay = int64(k.cpuHz / 30)
			k.enqueue(k.repeatCode&0x7F, k.repeatCode&0x80 != 0)
		}
	}
	k.pump()
}

// pump moves the next queued byte into the output buffer and raises IRQ1.
// It runs on the machine goroutine only, with k.mu held.
func (k *Keyboard) pump() {
	if k.full || len(k.queue) == 0 {
		return
	}
	k.current = k.queue[0]
	k.queue = k.queue[1:]
	k.full = true
	k.pic.Raise(1)
}

func (k *Keyboard) In8(port uint16) uint8 {
	switch port {
	case 0x60:
		k.mu.Lock()
		v := k.current
		k.full = false
		k.pump()
		k.mu.Unlock()
		return v
	case 0x64:
		k.mu.Lock()
		defer k.mu.Unlock()
		var s uint8 = 0x10 // keyboard enabled
		if k.full {
			s |= 0x01
		}
		return s
	}
	return 0xFF
}

func (k *Keyboard) Out8(port uint16, v uint8) {
	switch port {
	case 0x64:
		k.cmd = v
		switch v {
		case 0xD0: // read output port
			k.mu.Lock()
			out := uint8(0x01)
			if k.a20 != nil && *k.a20 {
				out |= 0x02
			}
			k.current = out
			k.full = true
			k.mu.Unlock()
		}
	case 0x60:
		switch k.cmd {
		case 0xD1: // write output port
			if k.a20 != nil {
				*k.a20 = v&0x02 != 0
			}
			k.cmd = 0
		default:
			// Keyboard commands (set LEDs, typematic, ...) get an ACK.
			k.cmd = 0
			k.mu.Lock()
			k.enqueue(0xFA, false)
			k.pump()
			k.mu.Unlock()
		}
	}
}

// HasPending reports whether a byte is waiting or queued (for tests).
func (k *Keyboard) HasPending() bool {
	k.mu.Lock()
	defer k.mu.Unlock()
	return k.full || len(k.queue) > 0
}
