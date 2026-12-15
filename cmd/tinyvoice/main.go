package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"syscall"

	"github.com/kanix0s/tinyvoice"
)

const (
	maxTextInputBytes = 65536
	maxPCMInputBytes  = 300 * 16000 * 2
)

func readInput(input io.Reader, limit int64) ([]byte, error) {
	data, err := io.ReadAll(io.LimitReader(input, limit+1))
	if err != nil {
		return nil, err
	}
	if int64(len(data)) > limit {
		return nil, fmt.Errorf("input exceeds %d-byte limit", limit)
	}
	return data, nil
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "tinyvoice:", err)
		os.Exit(1)
	}
}

func run() error {
	cleanup := flag.String("cleanup", "", "local cleanup executable")
	structured := flag.Bool("json", false, "return text, original and fallback status")
	model := flag.String("model", os.Getenv("TINYVOICE_MODEL"), "whisper.cpp model file")
	exe := flag.String("whisper", "whisper-cli", "path to whisper-cli")
	language := flag.String("lang", "en", "language code or auto")
	text := flag.Bool("text", false, "format existing text without speech recognition")
	pcm := flag.Bool("pcm", false, "read raw 16 kHz mono signed 16-bit little-endian PCM")
	flag.Usage = func() { fmt.Fprintln(os.Stderr, "Usage: tinyvoice [flags] [file|-]"); flag.PrintDefaults() }
	flag.Parse()
	if flag.NArg() > 1 || *text && (*pcm || *structured || *cleanup != "") {
		flag.Usage()
		return errors.New("invalid arguments")
	}
	var input io.Reader = os.Stdin
	if path := flag.Arg(0); path != "" && path != "-" {
		file, err := os.Open(path)
		if err != nil {
			return err
		}
		defer file.Close()
		input = file
	}
	if *text || *pcm {
		limit := int64(maxTextInputBytes)
		if *pcm {
			limit = maxPCMInputBytes
		}
		data, err := readInput(input, limit)
		if err != nil {
			return err
		}
		if *text {
			_, err = fmt.Print(tinyvoice.Normalize(string(data), *language))
			return err
		}
		input, err = tinyvoice.PCM(data)
		if err != nil {
			return err
		}
	}
	d := tinyvoice.Dictation{Recognizer: tinyvoice.Whisper{Model: *model, Executable: *exe}, Language: *language}
	if *cleanup != "" {
		d.Cleanup = tinyvoice.LocalCleanup(*cleanup)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	result, err := d.Dictate(ctx, input)
	var warning *tinyvoice.CleanupError
	if err != nil && !errors.As(err, &warning) {
		return err
	}
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if *structured {
		return json.NewEncoder(os.Stdout).Encode(result)
	}
	if warning != nil {
		fmt.Fprintln(os.Stderr, "Cleanup unavailable. Using original transcript.")
	}
	_, err = fmt.Println(result.Text)
	return err
}
