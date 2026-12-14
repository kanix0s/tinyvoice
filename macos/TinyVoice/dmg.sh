#!/bin/bash
# Build a local drag-to-Applications disk image, optionally with the default model.
set -euo pipefail
cd "$(dirname "$0")/../.."
output=TinyVoice.dmg
case "$#:${1:-}" in
    0:) ;;
    1:--with-model) output=TinyVoice-with-model.dmg ;;
    *) echo "Usage: $0 [--with-model]" >&2; exit 2 ;;
esac
macos/TinyVoice/build.sh

stage=$(mktemp -d "$PWD/build/dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image"
ditto build/TinyVoice.app "$stage/image/TinyVoice.app"
if [[ "$output" == TinyVoice-with-model.dmg ]]; then
    macos/TinyVoice/model.sh
    app="$stage/image/TinyVoice.app"
    cp build/Models/ggml-tiny-q5_1.bin macos/TinyVoice/whisper-model-LICENSE "$app/Contents/Resources/"
    codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$app"
fi
ln -s /Applications "$stage/image/Applications"
codesign --verify --deep --strict "$stage/image/TinyVoice.app"
hdiutil create -volname TinyVoice -srcfolder "$stage/image" -fs HFS+ \
    -format UDZO "$stage/TinyVoice.dmg"
hdiutil verify "$stage/TinyVoice.dmg"
mv -f "$stage/TinyVoice.dmg" build/"$output"
echo "Built $PWD/build/$output"
