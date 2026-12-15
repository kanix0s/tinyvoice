# TinyVoice for macOS

This independent menu bar app uses the Go core, a CPU-only build of whisper.cpp and optional Apple Intelligence cleanup. It runs on Apple Silicon with macOS 15 or newer. The cleanup helper needs macOS 27 with the on-device Apple Intelligence model available. The app needs no server, developer account or third-party Swift packages.

## Build from the repository root

Use the macOS 27 SDK and Swift 6.4 command line tools, plus Go 1.22 or newer. The first build fetches and verifies whisper.cpp 1.7.6. The optional second command fetches and verifies a 31 MiB multilingual model. Both are cached under the ignored build directory.

```sh
macos/TinyVoice/build.sh
macos/TinyVoice/model.sh
open build/TinyVoice.app
```

The default build is ad hoc signed for local use. Set SIGN_IDENTITY to a signing identity for a stable local signature across rebuilds. The script checks the nested signatures and rejects bundles at or above 15 MiB. It does not notarize or install anything. To use your own whisper.cpp GGML .bin file, skip model.sh and choose it from the menu.

## Install from a DMG

From the repository root, run the following for a personal installation.

```sh
macos/TinyVoice/dmg.sh
macos/TinyVoice/model.sh --install
open build/TinyVoice.dmg
```

The first command rebuilds and verifies the app, packages it with an Applications shortcut and checks the disk image. The second installs the verified multilingual model in `~/Library/Application Support/TinyVoice/Models/` without overwriting an existing model. Skip it if you use your own model. The slim DMG contains the app and the shortcut. Use `macos/TinyVoice/dmg.sh --with-model` to create `build/TinyVoice-with-model.dmg` with the verified model bundled. You can skip the separate model install for that DMG.

Quit any running copy of TinyVoice. Drag **TinyVoice.app** onto **Applications**, eject the disk image and launch TinyVoice from Applications. If you previously selected a model in the build directory, choose the installed model from the menu before deleting that directory. Use Command-Shift-G in the file picker to enter the folder path above. This local package is ad hoc signed by default and isn't notarized for public distribution.

## Dictate

1. Click the microphone in the menu bar. Allow microphone access. For automatic paste, enable TinyVoice under System Settings → Privacy & Security → Accessibility. Reopen the app if macOS requests it.
2. Check **Clean up speech with Apple Intelligence** to enable on-device editing. It starts off. No dictation goes to a cloud provider. If the model is unavailable, takes longer than three seconds or makes an unexpected change, the menu reports that cleanup was skipped.
3. Focus a text field. Hold **Control + Option + Space** until recording starts, speak, then release. The icon turns red during capture and changes to a waveform during processing. Use the menu to change shortcut, microphone or model. Recordings stop after five minutes.
4. If the destination changed or can't be verified, use **Copy transcript**. Paste is attempted once via Command-V using your keyboard layout. The previous clipboard is restored only when the destination's accessible text confirms insertion within two seconds and you haven't copied something else. If confirmation is unavailable or delayed, the transcript stays on the clipboard. macOS cannot confirm every target accepted it. Use **Copy original** to recover the pre-cleanup text when edits were applied. **Discard transcript**, the next recording or quitting clears the in-memory result. Explicit copies remain on your clipboard.

### Shortcuts and toggle mode

Choose **Shortcut → Record Custom Shortcut…**, press a key with Control, Option or Command (Shift is optional), then click **Save**. Function keys also work on their own if macOS delivers them. Escape cancels. If registration fails, your previous shortcut stays active. One custom shortcut is saved alongside the presets.

Check **Toggle recording** to press once to start and again to stop and transcribe. You can also choose **Stop and transcribe** or **Cancel dictation** while recording. Uncheck the option to return to hold-to-talk. The app remembers the shortcut and mode between launches.

TinyVoice uses the multilingual `ggml-tiny-q5_1.bin` for every language by default. An explicit menu selection takes precedence. Otherwise, the app checks for the bundled model, then the model under `~/Library/Application Support/TinyVoice/Models/`, then `Models/` beside the app. Use **Dictation Language** to select the spoken language. The app remembers custom model selections separately for English and multilingual dictation. **Use Default Speech Model** clears the override for the current language group. Non-English dictation uses the speech model's transcript directly. English formatting and optional Apple Intelligence cleanup apply when **English** is selected. **Auto Detect (Experimental)** uses a multilingual model to identify one language per recording and returns the transcript directly. No history database, analytics, audio recordings on disk or listener is created by TinyVoice.

## Verify

```sh
go test -race ./...
go vet ./...
swiftc -parse-as-library macos/TinyVoice/App/Binding.swift tests/macos/ShortcutTests.swift -o build/shortcut-tests
build/shortcut-tests
swiftc -parse-as-library macos/TinyVoice/App/Delivery.swift tests/macos/DeliveryTests.swift -o build/delivery-tests
build/delivery-tests
build/TinyVoice.app/Contents/MacOS/TinyVoice --self-test "$PWD/build/Models/ggml-tiny-q5_1.bin" "$PWD/tests/testdata/speech-model-check.pcm"
python3 tests/macos/check.py
python3 tests/macos/check.py --apple
```

Append --cleanup to the app self-test to require Apple inference. The Python suite exercises the signed worker and simulated failures. Its --apple mode also requires Apple Intelligence and scores 60 synthetic cases using expected words, ignoring capitalization and most punctuation. Fifty are variations on ten templates. This checks regressions, not general recognition accuracy or real-world editing quality.

For live Accessibility checks, compile and run the dedicated UI harness below. It opens its own temporary window to check insertion receipts, unresponsive targets, focus changes and secure fields without touching the clipboard or typing into another app. The runner requires Accessibility permission; exit status 77 means permission was unavailable.

```sh
swiftc -parse-as-library macos/TinyVoice/App/Delivery.swift tests/macos/DeliveryUITests.swift -o build/delivery-ui-tests
build/delivery-ui-tests
```

For a release, manually verify microphone capture and release, cancellation, input removal, switching fields mid-dictation, secure fields, copy recovery and clipboard restoration in TextEdit, a browser and Terminal. Check which shortcuts conflict with other tools.

## Local verification on 13 December 2026

Measured on Apple Silicon, macOS 27.0, with the quantized tiny.en model. These are local observations, not guarantees across hardware or model updates.

| Check | Result |
| --- | --- |
| Signed app including the three helpers | 4,596 KiB, plus 31,416 KiB of separate speech weights |
| Physical footprint after 60 seconds idle | 12 MB reported by footprint, 0.0% CPU at sampling time |
| Cold Go build with empty cache | 1.88 seconds |
| Production Swift at initial verification | 605 lines including Apple helper |
| Plain worker latency | Median 346 ms, p95 349 ms for 30 runs of the same recording padded to five seconds |
| Apple cleanup | 55/60 expected word sequences, 5 original-text fallbacks, median 360 ms using synthetic transcripts |
| Failure handling | Missing, empty, invalid and timed-out edits fell back. Cancellation during recognition and cleanup yielded no text and reaped the child. |

The signed host passed the sample recording with and without cleanup. Timings exclude microphone startup, user interaction and paste. The memory snapshot was taken before dictation. Extended idle measurements, memory after repeated live jobs, cross-app delivery and real-world quality comparisons remain open.
