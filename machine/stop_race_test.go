package machine

import (
	"testing"
	"time"
)

// Stop is called from the window goroutine while the machine runs. Once Run
// has returned, the machine's state may be read. Run with -race.
func TestStopFromAnotherGoroutine(t *testing.T) {
	m := newTestMachine(nil)
	if err := m.LoadCOM([]byte{0xEB, 0xFE}, ""); err != nil { // jmp $
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { done <- m.Run() }()
	time.Sleep(10 * time.Millisecond)
	m.Stop()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("machine kept running after Stop")
	}
	if m.Exited() || m.ExitCode() != 0 {
		t.Errorf("exited=%v code=%d, want a stopped program", m.Exited(), m.ExitCode())
	}
}
