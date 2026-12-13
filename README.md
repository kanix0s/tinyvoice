# TinyVoice

TinyVoice is a local dictation tool for Apple Silicon Macs. Hold **Control + Option + Space** to record, then release to transcribe and paste. The menu bar app can optionally clean up speech with Apple Intelligence.

## Run the macOS app

Build with Go 1.22 or newer and Swift 6.4 command line tools with the macOS 27 SDK. Plain dictation runs on macOS 15 or newer. On-device cleanup requires macOS 27 and Apple Intelligence.

```sh
macos/TinyVoice/build.sh
macos/TinyVoice/model.sh
open build/TinyVoice.app
```

The first build downloads and verifies whisper.cpp. The optional model script downloads a small English model. You can also choose a local whisper.cpp model from the menu.

To build a drag-and-drop installer, see [Install from a DMG](macos/TinyVoice/README.md#install-from-a-dmg).

See the [macOS guide](macos/TinyVoice/README.md) for permissions, cleanup, shortcuts and verification.

## Use the Go core

The root Go package and [CLI](cmd/tinyvoice) use the standard library. The CLI can format text without a speech model.

```sh
go test ./...
go build -o build/tinyvoice ./cmd/tinyvoice
printf 'five euros rocket emoji\n' | build/tinyvoice -text
# €5 🚀
```

To transcribe a recording, use the bundled worker after building the app and downloading the model.

```sh
helpers=build/TinyVoice.app/Contents/Helpers
export TINYVOICE_MODEL="$PWD/build/Models/ggml-tiny.en-q5_1.bin"
"$helpers/tinyvoice-core" -whisper "$helpers/whisper-cli" -pcm testdata/speech-model-check.pcm
```

For a standalone CLI, put `whisper-cli` on PATH or specify `-whisper`. Omit the filename for stdin. Use `-pcm` only for raw 16 kHz mono signed 16-bit little-endian audio. The default language is English. With a multilingual model, use `-lang` for other languages or `auto` for detection.

Go callers can use `Dictation.Run` for text, `Dictation.Dictate` to retain the original alongside the cleaned text, or `Normalize` for formatting alone. English formatting uses the embedded [emoji catalog](resources/emoji-en.json) and is tested against [normalization fixtures](testdata/normalization.json).

## License and attribution

TinyVoice is derived from [FluidVoice](https://github.com/altic-dev/FluidVoice). The formatting rules, emoji catalog, regression fixtures and speech check sample originate from that project. See the [GPLv3 license](LICENSE). The macOS build includes the license for [whisper.cpp](https://github.com/ggml-org/whisper.cpp) with the app.
