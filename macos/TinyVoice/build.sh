#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
src=macos/TinyVoice
cache="$PWD/build/tinyvoice-cache"
[[ $(uname -m) == arm64 ]] || { echo 'Requires Apple Silicon'; exit 1; }
mkdir -p "$cache"
export GOCACHE="${GOCACHE:-$cache/go-build}" GOPATH="${GOPATH:-$cache/go}" CGO_ENABLED=0
bash "$src/whisper.sh" "$cache"
stage=$(mktemp -d "$cache/package.XXXXXX")
contents="$stage/TinyVoice.app/Contents"
mkdir -p "$contents"/{MacOS,Helpers,Resources}
cp "$src/Info.plist" "$contents"
cp LICENSE "$cache/whisper-LICENSE" "$contents/Resources/"
cp "$cache/whisper-cli" "$contents/Helpers/"
go build -trimpath -ldflags='-s -w' -o "$contents/Helpers/tinyvoice-core" ./cmd/tinyvoice
swift=(-Osize -whole-module-optimization -parse-as-library -module-cache-path "$cache/swift" -swift-version 5)
swiftc "${swift[@]}" -target arm64-apple-macosx27.0 "$src/Cleanup/main.swift" -o "$contents/Helpers/apple-cleanup"
swiftc "${swift[@]}" -target arm64-apple-macosx15.0 "$src"/App/*.swift -o "$contents/MacOS/TinyVoice"
for tool in "$contents"/Helpers/* "$stage/TinyVoice.app"; do
    codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$tool"
done
codesign --verify --deep --strict "$stage/TinyVoice.app"
size=$(du -sk "$stage/TinyVoice.app" | cut -f1)
echo "Signed TinyVoice.app: $size KiB"
(( size < 15360 )) || { echo 'Over the 15 MiB budget'; exit 1; }
if [[ -e build/TinyVoice.app ]]; then mv build/TinyVoice.app "$stage/previous.app"; fi
mv "$stage/TinyVoice.app" build/
# Only the previous generated bundle in this private staging folder remains.
if [[ -d "$stage/previous.app" ]]; then rm -rf "$stage/previous.app"; fi
rmdir "$stage"
echo "Built $PWD/build/TinyVoice.app"
