# TinyVoice

TinyVoice is a free, GPLv3-licensed menu bar app for offline dictation on Apple Silicon Macs. Hold **Control + Option + Space**, speak, then release to transcribe and paste into the focused app. TinyVoice runs whisper.cpp on your Mac and formats spoken numbers, currencies, and emoji. Optional on-device Apple Intelligence cleanup can polish the transcript. Dictation requires no account, API key, or subscription.

## How it compares

| App | Approximate Mac installer size | Cost and source | Dictation |
| --- | --- | --- | --- |
| **TinyVoice** | **2.1 MB DMG**, 4.5 MiB app on disk, plus a separate 32 MB speech model | Free and open source under [GPLv3](LICENSE) | Multilingual speech recognition runs on-device |
| **Wispr Flow** | [About 303 MB DMG](https://opennavo.com/apps/wispr-flow) | Proprietary, with a [free tier and paid plans](https://wisprflow.ai/pricing) | Dictation across Mac, Windows, iOS, and Android |
| **FluidVoice** | [About 80 MB DMG for v1.6.13](https://fluidvoice.org/download/), plus separate model downloads | Free and [open source under GPLv3](https://github.com/altic-dev/FluidVoice), the upstream project for TinyVoice | On-device dictation with a wider choice of speech models |
| **FlowVoice by Dots Lab** | Mac installer size unverified | [Free and open source](https://dotsstudio.io/lab/flowvoice/) | Uses hosted speech recognition and learns from corrections |

Installer sizes vary by release. TinyVoice figures come from a local build with the quantized `tiny.en` model. The DMG excludes the model.

## Build and install on macOS

Use an **Apple Silicon Mac** (M1 or later), **Go 1.22 or later**, and Apple command-line tools with **Swift 6.4 and the macOS 27 SDK**. The built app runs on **macOS 15 or later**. Optional cleanup requires macOS 27 and an available on-device Apple Intelligence model.

### Build and run from source

```sh
git clone https://github.com/kanix0s/tinyvoice.git
cd tinyvoice
macos/TinyVoice/build.sh
macos/TinyVoice/model.sh
open build/TinyVoice.app
```

The build downloads and verifies whisper.cpp. The model script downloads and verifies the English speech model. If you already have a compatible whisper.cpp GGML model, skip the model script and select your model from the TinyVoice menu.

### Install in Applications

From the repository root, build a DMG and install the English model into your user Library.

```sh
macos/TinyVoice/dmg.sh
macos/TinyVoice/model.sh --install
open build/TinyVoice.dmg
```

Quit any running copy of TinyVoice, drag **TinyVoice.app** into **Applications**, eject the disk image, and launch the installed app. If you previously selected a model from the build directory, use the menu to select the installed copy in `~/Library/Application Support/TinyVoice/Models/`. The local build is ad hoc signed by default.

Allow **Microphone** access when prompted. For automatic paste, enable TinyVoice under **System Settings → Privacy & Security → Accessibility**. Focus a text field, hold **Control + Option + Space** while speaking, then release. See the [macOS guide](macos/TinyVoice/README.md) for shortcut customization, cleanup, and verification.

### Install with Homebrew

The [local cask](Casks/tinyvoice.rb) installs the DMG you build from this checkout. From the repository root, stage the cask and the verified DMG in a local Homebrew tap.

```sh
macos/TinyVoice/dmg.sh
tinyvoice_tap="$(brew --repository kanix0s/tinyvoice)"
mkdir -p "$tinyvoice_tap/Casks" "$tinyvoice_tap/build"
cp Casks/tinyvoice.rb "$tinyvoice_tap/Casks/"
cp build/TinyVoice.dmg "$tinyvoice_tap/build/"
brew trust --cask kanix0s/tinyvoice/tinyvoice
brew install --cask kanix0s/tinyvoice/tinyvoice
macos/TinyVoice/model.sh --install
```

Launch **TinyVoice** from Applications and grant the permissions described above. For a later local build, repeat the build and copy steps, run `brew fetch --force --cask kanix0s/tinyvoice/tinyvoice` to refresh Homebrew’s cache, then run `brew reinstall --cask kanix0s/tinyvoice/tinyvoice`.

### Dictate in another language

Run `macos/TinyVoice/model.sh --multilingual` for the app in the build directory, or `macos/TinyVoice/model.sh --multilingual --install` for the app in Applications. This downloads a separate 32 MB model that works across languages. Choose French, German, Italian, Japanese, Mandarin Chinese, Portuguese, or Spanish from **Dictation Language**. Switch back to English to use the English model and English text formatting. Optional Apple Intelligence cleanup is available for English dictation.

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
