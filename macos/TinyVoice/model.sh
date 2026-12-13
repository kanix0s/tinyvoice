#!/bin/bash
# Optional, explicit download for the local English speech check and first run.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --install ) ]]; then
    echo "Usage: $0 [--install]" >&2
    exit 2
fi
mkdir -p build/Models
model=build/Models/ggml-tiny.en-q5_1.bin
hash=c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b
if [[ ! -e "$model" ]]; then
    curl -fLsS https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en-q5_1.bin -o "$model.part"
    echo "$hash  $model.part" | shasum -a 256 -c -
    mv "$model.part" "$model"
fi
echo "$hash  $model" | shasum -a 256 -c -

if [[ ${1:-} == --install ]]; then
    directory="$HOME/Library/Application Support/TinyVoice/Models"
    destination="$directory/${model##*/}"
    mkdir -p "$directory"
    if [[ ! -e "$destination" ]]; then
        cp -n "$model" "$destination"
    fi
    echo "$hash  $destination" | shasum -a 256 -c -
fi
