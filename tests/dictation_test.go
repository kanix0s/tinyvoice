package tests

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/kanix0s/tinyvoice"
)

type transcript string

func (s transcript) Transcribe(context.Context, io.Reader, string) (string, error) {
	return string(s), nil
}

func TestDictation(t *testing.T) {
	failed := errors.New("offline")
	d := tinyvoice.Dictation{Recognizer: transcript("five euros literal fire emoji"), Language: "en-GB"}
	for _, tc := range []struct {
		clean   string
		failure error
		want    string
	}{
		{"€5 🔥", nil, "€5 fire emoji"},
		{"Only five euros literal fire emoji", nil, "Only €5 fire emoji"},
		{"", failed, "€5 fire emoji"},
	} {
		d.Cleanup = func(_ context.Context, s string) (string, error) {
			if s != "€5 literal fire emoji" {
				t.Fatalf("cleanup received %q", s)
			}
			return tc.clean, tc.failure
		}
		got, err := d.Run(context.Background(), strings.NewReader(""))
		if got != tc.want || !errors.Is(err, tc.failure) {
			t.Errorf("got %q, %v", got, err)
		}
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := d.Run(ctx, strings.NewReader("")); !errors.Is(err, context.Canceled) {
		t.Error(err)
	}
}

func TestPCM(t *testing.T) {
	for _, bad := range [][]byte{nil, {1}} {
		if _, err := tinyvoice.PCM(bad); err == nil {
			t.Error("accepted invalid samples")
		}
	}
	samples := []byte{1, 2, 3, 4}
	stream, err := tinyvoice.PCM(samples)
	if err != nil {
		t.Fatal(err)
	}
	wav, err := io.ReadAll(stream)
	if err != nil {
		t.Fatal(err)
	}
	if len(wav) != 48 || string(wav[:4]) != "RIFF" || wav[4] != 40 || string(wav[8:12]) != "WAVE" || wav[40] != 4 || !bytes.Equal(samples, wav[44:]) {
		t.Errorf("bad WAV: %x", wav)
	}
}

// Set TINYVOICE_TEST_MODEL to run the bundled speech recognition check.
func TestLocalWhisper(t *testing.T) {
	model := os.Getenv("TINYVOICE_TEST_MODEL")
	if model == "" {
		t.Skip("no test model configured")
	}
	if !filepath.IsAbs(model) {
		model = filepath.Join("..", model)
	}
	samples, err := os.ReadFile("testdata/speech-model-check.pcm")
	if err != nil {
		t.Fatal(err)
	}
	audio, err := tinyvoice.PCM(samples)
	if err != nil {
		t.Fatal(err)
	}
	d := tinyvoice.Dictation{Recognizer: tinyvoice.Whisper{Model: model}, Language: "en"}
	got, err := d.Run(context.Background(), audio)
	if err != nil {
		t.Fatal(err)
	}
	count := 0
	for _, word := range strings.Fields("quick brown fox jumps over lazy dog near quiet") {
		if strings.Contains(strings.ToLower(got), word) {
			count++
		}
	}
	if count < 5 {
		t.Fatalf("unexpected transcript: %q", got)
	}
	if _, err = d.Run(context.Background(), strings.NewReader("not audio")); err == nil {
		t.Error("accepted invalid audio")
	}
}
