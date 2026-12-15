package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type endlessReader struct {
	read int64
}

func (r *endlessReader) Read(p []byte) (int, error) {
	clear(p)
	r.read += int64(len(p))
	return len(p), nil
}

type failingReader struct {
	err error
}

func (r failingReader) Read([]byte) (int, error) {
	return 0, r.err
}

func TestReadInputLimits(t *testing.T) {
	for _, tc := range []struct {
		name  string
		limit int64
	}{
		{"text", maxTextInputBytes},
		{"pcm", maxPCMInputBytes},
	} {
		t.Run(tc.name, func(t *testing.T) {
			for _, extra := range []int64{0, 1} {
				t.Run(fmt.Sprintf("extra_%d", extra), func(t *testing.T) {
					source := &endlessReader{}
					data, err := readInput(io.LimitReader(source, tc.limit+extra), tc.limit)
					if extra == 0 {
						if err != nil || int64(len(data)) != tc.limit {
							t.Fatalf("readInput returned %d bytes, %v; want %d bytes", len(data), err, tc.limit)
						}
					} else {
						want := fmt.Sprintf("input exceeds %d-byte limit", tc.limit)
						if err == nil || err.Error() != want || data != nil {
							t.Fatalf("readInput returned %d bytes, %v; want %q and no data", len(data), err, want)
						}
					}
					if source.read != tc.limit+extra {
						t.Errorf("consumed %d bytes, want %d", source.read, tc.limit+extra)
					}
				})
			}
		})
	}
}

func TestReadInputEndless(t *testing.T) {
	const limit = 64
	source := &endlessReader{}
	data, err := readInput(source, limit)
	if err == nil || data != nil {
		t.Fatalf("readInput returned %d bytes, %v; want oversized-input error", len(data), err)
	}
	if source.read != limit+1 {
		t.Errorf("consumed %d bytes, want %d", source.read, limit+1)
	}
}

func TestReadInputError(t *testing.T) {
	want := errors.New("input failed")
	for _, prefix := range []string{"", "partial input"} {
		t.Run(prefix, func(t *testing.T) {
			input := io.MultiReader(strings.NewReader(prefix), failingReader{want})
			data, err := readInput(input, 64)
			if !errors.Is(err, want) || data != nil {
				t.Fatalf("readInput returned %q, %v; want no data and %v", data, err, want)
			}
		})
	}
}

func TestRunText(t *testing.T) {
	boundary := strings.Repeat("x", maxTextInputBytes)
	for _, tc := range []struct {
		name, input, want string
	}{
		{"empty", "", ""},
		{"normal", "It costs five euros.", "It costs €5."},
		{"limit", boundary, boundary},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := runCLI(t, tc.input, "-text", "-lang", "en")
			if err != nil {
				t.Fatal(err)
			}
			if got != tc.want {
				t.Errorf("output differs: got %d bytes, want %d bytes", len(got), len(tc.want))
			}
		})
	}
}

func TestRunOversizedInput(t *testing.T) {
	for _, tc := range []struct {
		name, input, mode string
		limit             int
	}{
		{"text", strings.Repeat("x", maxTextInputBytes+1), "-text", maxTextInputBytes},
		{"text_utf8", strings.Repeat("é", maxTextInputBytes/2+1), "-text", maxTextInputBytes},
		{"pcm", strings.Repeat("\x00", maxPCMInputBytes+1), "-pcm", maxPCMInputBytes},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := runCLI(t, tc.input, tc.mode)
			want := fmt.Sprintf("input exceeds %d-byte limit", tc.limit)
			if err == nil || err.Error() != want || got != "" {
				t.Fatalf("run returned %q, %v; want no output and %q", got, err, want)
			}
		})
	}
}

func TestRunValidPCM(t *testing.T) {
	for _, size := range []int{2, maxPCMInputBytes} {
		t.Run(fmt.Sprintf("bytes_%d", size), func(t *testing.T) {
			missingExecutable := filepath.Join(t.TempDir(), "missing-whisper")
			got, err := runCLI(t, strings.Repeat("\x00", size),
				"-pcm", "-model", "unused", "-whisper", missingExecutable)
			if !errors.Is(err, os.ErrNotExist) || got != "" {
				t.Fatalf("run returned %q, %v; want missing executable error after PCM validation", got, err)
			}
		})
	}
}

func TestRunInvalidPCM(t *testing.T) {
	for _, input := range []string{"", "\x00", "\x00\x00\x00"} {
		t.Run(fmt.Sprintf("bytes_%d", len(input)), func(t *testing.T) {
			got, err := runCLI(t, input, "-pcm")
			if err == nil || !strings.Contains(err.Error(), "nonempty 16-bit PCM") || got != "" {
				t.Fatalf("run returned %q, %v; want PCM validation error and no output", got, err)
			}
		})
	}
}

func TestRunInvalidArguments(t *testing.T) {
	for _, args := range [][]string{
		{"-text", "-pcm"},
		{"-text", "-json"},
		{"-text", "-cleanup", "unused"},
		{"first", "second"},
	} {
		t.Run(strings.Join(args, "_"), func(t *testing.T) {
			got, err := runCLI(t, "", args...)
			if err == nil || err.Error() != "invalid arguments" || got != "" {
				t.Fatalf("run returned %q, %v; want invalid arguments and no output", got, err)
			}
		})
	}
}

func runCLI(t *testing.T, input string, args ...string) (string, error) {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "input")
	if err := os.WriteFile(path, []byte(input), 0600); err != nil {
		t.Fatal(err)
	}
	stdout, err := os.Create(filepath.Join(dir, "stdout"))
	if err != nil {
		t.Fatal(err)
	}
	defer stdout.Close()
	stderr, err := os.Create(filepath.Join(dir, "stderr"))
	if err != nil {
		t.Fatal(err)
	}
	defer stderr.Close()
	oldArgs, oldFlags, oldUsage := os.Args, flag.CommandLine, flag.Usage
	oldStdout, oldStderr := os.Stdout, os.Stderr
	defer func() {
		os.Args, flag.CommandLine, flag.Usage = oldArgs, oldFlags, oldUsage
		os.Stdout, os.Stderr = oldStdout, oldStderr
	}()
	os.Args = append(append([]string{"tinyvoice"}, args...), path)
	flag.CommandLine = flag.NewFlagSet("tinyvoice", flag.ContinueOnError)
	flag.CommandLine.SetOutput(stderr)
	os.Stdout, os.Stderr = stdout, stderr
	runErr := run()
	output, err := os.ReadFile(stdout.Name())
	if err != nil {
		t.Fatal(err)
	}
	return string(output), runErr
}
