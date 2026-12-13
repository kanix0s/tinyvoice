#!/bin/bash
# CPU-only, arm64 standalone build. No Homebrew libraries or Metal assets.
set -euo pipefail
cache="$1"
archive="$cache/whisper-1.7.6.tar.gz"
hash=166140e9a6d8a36f787a2bd77f8f44dd64874f12dd8359ff7c1f4f9acb86202e
if [[ ! -f "$archive" ]]; then
    curl -fLsS https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.7.6 -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "$hash  $archive" | shasum -a 256 -c -
key=$( (cat "$0"; clang --version; echo "$hash") | shasum | cut -d' ' -f1)
if [[ ! -x "$cache/$key/whisper-cli" ]]; then
    work=$(mktemp -d "$cache/compile.XXXXXX")
    cd "$work"
    tar -xzf "$archive" --strip-components 1
    printf '%s\n' ggml/src/*.{c,cpp} ggml/src/ggml-cpu/*.{c,cpp} \
        ggml/src/ggml-cpu/arch/arm/*.{c,cpp} src/whisper.cpp \
        examples/{common,common-ggml,common-whisper,grammar-parser,cli/cli}.cpp |
    xargs -P 6 -n 1 sh -c '
        case "$1" in *.cpp) flags=-std=c++17;; esac
        clang -O2 -mcpu=apple-m1 -mmacosx-version-min=15.0 -DGGML_USE_CPU -DGGML_USE_CPU_REPACK \
            -DGGML_VERSION=\"local\" -DGGML_COMMIT=\"local\" -DWHISPER_VERSION=\"1.7.6\" \
            -Iexamples -Iggml/include -Iggml/src -Iggml/src/ggml-cpu -Iinclude $flags \
            -c "$1" -o "$(echo "$1"|tr / _).o"' _
    clang++ -mmacosx-version-min=15.0 -Wl,-dead_strip *.o -o whisper-cli
    strip -x whisper-cli
    mv "$work" "$cache/$key"
fi
cp "$cache/$key/whisper-cli" "$cache/whisper-cli"
cp "$cache/$key/LICENSE" "$cache/whisper-LICENSE"
