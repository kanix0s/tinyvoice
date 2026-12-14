package tinyvoice

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"strings"
)

// PCM wraps mono 16 kHz signed little-endian 16-bit samples in a WAV stream.
// The caller retains the sample buffer until transcription completes.
func PCM(samples []byte) (io.Reader, error) {
	if len(samples) == 0 || len(samples)%2 != 0 || uint64(len(samples)) > 1<<32-37 {
		return nil, errors.New("expected nonempty 16-bit PCM that fits in a WAV file")
	}
	header := []byte("RIFF....WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00........\x02\x00\x10\x00data....")
	put := binary.LittleEndian.PutUint32
	put(header[4:], 36+uint32(len(samples)))
	put(header[24:], 16000)
	put(header[28:], 32000)
	put(header[40:], uint32(len(samples)))
	return io.MultiReader(bytes.NewReader(header), bytes.NewReader(samples)), nil
}

// Recognizer decodes a complete audio stream into unformatted text.
type Recognizer interface {
	Transcribe(ctx context.Context, audio io.Reader, language string) (string, error)
}

// Whisper runs whisper.cpp locally. An empty Executable uses whisper-cli on PATH.
type Whisper struct{ Model, Executable string }

func (w Whisper) Transcribe(ctx context.Context, audio io.Reader, language string) (string, error) {
	if w.Model == "" {
		return "", errors.New("a whisper.cpp model path is required")
	}
	exe := w.Executable
	if exe == "" {
		exe = "whisper-cli"
	}
	lang, _, _ := strings.Cut(strings.ReplaceAll(strings.ToLower(language), "_", "-"), "-")
	if lang == "" {
		lang = "auto"
	}
	// With stdin as input, whisper.cpp also defaults the output name to "-".
	// Give it a non-dash base to keep segment printing enabled. Without an
	// output format flag no file is written.
	cmd := exec.CommandContext(ctx, exe, "-m", w.Model, "-l", lang, "-np", "-nt", "-of", "transcript", "-f", "-")
	cmd.Stdin = audio
	var diagnostics bytes.Buffer
	cmd.Stderr = &diagnostics
	data, err := cmd.Output()
	if ctx.Err() != nil {
		return "", ctx.Err()
	}
	if err != nil {
		return "", fmt.Errorf("%s: %w %s", exe, err, strings.TrimSpace(diagnostics.String()))
	}
	if lang != "en" && lang != "auto" && strings.Contains(diagnostics.String(), "model is not multilingual") {
		return "", errors.New("a multilingual whisper.cpp model is required for this language")
	}
	// Some whisper-cli versions skip unreadable inputs with exit status zero.
	text := strings.TrimSpace(string(data))
	if text == "" {
		if diagnostics.Len() != 0 {
			return "", fmt.Errorf("no transcript: %s", strings.TrimSpace(diagnostics.String()))
		}
		return "", errors.New("no transcript")
	}
	return strings.Join(strings.Fields(text), " "), nil
}

// Dictation accepts a local recognizer and an optional cleanup function.
type Dictation struct {
	Recognizer Recognizer
	Language   string
	Cleanup    func(context.Context, string) (string, error)
}

// Run returns the finalized text. On cleanup failure it returns the formatted
// original alongside the error so callers can still recover the dictation.
func (d Dictation) Run(ctx context.Context, audio io.Reader) (string, error) {
	result, err := d.Dictate(ctx, audio)
	return result.Text, err
}

// Result retains the original only for the caller's in-memory copy action.
type Result struct {
	Text     string `json:"text"`
	Original string `json:"original"`
	Fallback bool   `json:"fallback"`
}

// Dictate never delivers a canceled job, including cancellation during cleanup.
func (d Dictation) Dictate(ctx context.Context, audio io.Reader) (Result, error) {
	if d.Recognizer == nil || audio == nil {
		return Result{}, errors.New("recognizer and audio are required")
	}
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	raw, err := d.Recognizer.Transcribe(ctx, audio, d.Language)
	if ctx.Err() != nil {
		return Result{}, ctx.Err()
	}
	if err != nil {
		return Result{}, err
	}
	if strings.TrimSpace(raw) == "" {
		return Result{}, errors.New("empty transcript")
	}
	original := Normalize(raw, d.Language)
	result := Result{Text: original, Original: original}
	if d.Cleanup == nil {
		return result, nil
	}
	prepared := Prepare(raw, d.Language)
	cleaned, err := d.Cleanup(ctx, prepared)
	if ctx.Err() != nil {
		return Result{}, ctx.Err()
	}
	if err == nil && strings.TrimSpace(cleaned) == "" {
		err = errors.New("empty edit")
	}
	if err != nil {
		result.Fallback = true
		return result, &CleanupError{Err: err}
	}
	result.Text = Finalize(prepared, cleaned, d.Language)
	return result, nil
}
