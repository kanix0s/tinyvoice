#!/bin/bash
# Build a local drag-to-Applications disk image. Speech models stay per user.
set -euo pipefail
cd "$(dirname "$0")/../.."
macos/TinyVoice/build.sh

stage=$(mktemp -d "$PWD/build/dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image"
ditto build/TinyVoice.app "$stage/image/TinyVoice.app"
ln -s /Applications "$stage/image/Applications"
codesign --verify --deep --strict "$stage/image/TinyVoice.app"
hdiutil create -volname TinyVoice -srcfolder "$stage/image" -fs HFS+ \
    -format UDZO "$stage/TinyVoice.dmg"
hdiutil verify "$stage/TinyVoice.dmg"
mv -f "$stage/TinyVoice.dmg" build/TinyVoice.dmg
echo "Built $PWD/build/TinyVoice.dmg"
