package graphics

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"

	"assembly-emulator/assembler"
	"assembly-emulator/machine"
)

// recordAfter records three pictures of a program that waits and then draws
// one pixel.
func recordAfter(t *testing.T, outer string) []byte {
	t.Helper()
	image, err := assembler.Assemble([]byte(`org 100h
mov ax,13h
int 10h
mov dl,`+outer+`
wait_more: xor cx,cx
loop $
dec dl
jnz wait_more
push 0A000h
pop es
mov byte [es:0],15
jmp $`), assembler.Options{})
	if err != nil {
		t.Fatal(err)
	}
	m := machine.New(machine.Options{Root: t.TempDir()})
	if err := m.LoadCOM(image, ""); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "out.gif")
	if err := RecordGIF(m, path, 3); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

func TestRecordGIFSkipsBlankStart(t *testing.T) {
	if !bytes.Equal(recordAfter(t, "1"), recordAfter(t, "40")) {
		t.Error("the recording does not start at the first picture that is not blank")
	}
}
