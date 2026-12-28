package io

import "testing"

// Key events come from the host's window goroutine, so they may only queue
// bytes; the PIC belongs to the machine goroutine, which raises IRQ 1 when
// it advances the clock.
func TestKeyEventsLeavePICToMachine(t *testing.T) {
	pic := NewPIC()
	k := NewKeyboard(pic, 1_000_000)
	k.KeyDown(0x1E, false)
	k.KeyUp(0x1E, false)
	if v := pic.Pending(); v != -1 {
		t.Fatalf("host key event raised vector %02Xh directly", v)
	}
	for _, want := range []uint8{0x1E, 0x9E} {
		k.Advance(1)
		if v := pic.Pending(); v != 0x09 {
			t.Fatalf("pending vector = %d, want 9", v)
		}
		pic.Acknowledge(0x09)
		if got := k.In8(0x60); got != want {
			t.Fatalf("scancode = %02X, want %02X", got, want)
		}
		pic.Out8(0x20, 0x20)
	}
	k.Advance(1)
	if v := pic.Pending(); v != -1 {
		t.Fatalf("unexpected vector %02Xh after the queue emptied", v)
	}
}

func TestTypematicRepeat(t *testing.T) {
	k := NewKeyboard(NewPIC(), 1200)
	read := func() []uint8 {
		var out []uint8
		for k.HasPending() {
			k.Advance(0)
			out = append(out, k.In8(0x60))
		}
		return out
	}
	k.KeyDown(0x48, true) // up arrow: E0 48
	if got := read(); string(got) != "\xE0\x48" {
		t.Fatalf("make = % X", got)
	}
	k.Advance(300) // 250 ms
	if got := read(); string(got) != "\xE0\x48" {
		t.Fatalf("first repeat = % X", got)
	}
	k.Advance(40) // 1/30 s
	if got := read(); string(got) != "\xE0\x48" {
		t.Fatalf("second repeat = % X", got)
	}
	k.KeyUp(0x48, true)
	if got := read(); string(got) != "\xE0\xC8" {
		t.Fatalf("break = % X", got)
	}
	k.Advance(5000)
	if k.HasPending() {
		t.Fatal("key repeats after release")
	}
}
