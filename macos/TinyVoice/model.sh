#!/bin/bash
# Optional, explicit download for local English or multilingual dictation.
set -euo pipefail
cd "$(dirname "$0")/../.."
install=false
english=false
for option in "$@"; do
    case "$option" in
        --install) install=true ;;
        --multilingual) english=false ;;
        --english) english=true ;;
        *) echo "Usage: $0 [--install] [--english]" >&2; exit 2 ;;
    esac
done
mkdir -p build/Models
model=build/Models/ggml-tiny.en-q5_1.bin
hash=c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b
if ! $english; then
    model=build/Models/ggml-tiny-q5_1.bin
    hash=818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7
fi
if [[ ! -e "$model" ]]; then
    curl -fLsS https://huggingface.co/ggerganov/whisper.cpp/resolve/main/${model##*/} -o "$model.part"
    echo "$hash  $model.part" | shasum -a 256 -c -
    mv "$model.part" "$model"
fi
echo "$hash  $model" | shasum -a 256 -c -

if $install; then
    directory="$HOME/Library/Application Support/TinyVoice/Models"
    destination="$directory/${model##*/}"
    mkdir -p "$directory"
    if [[ ! -e "$destination" ]]; then
        cp -n "$model" "$destination"
    fi
    echo "$hash  $destination" | shasum -a 256 -c -
fi
