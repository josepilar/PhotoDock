#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/webp"
mkdir -p "$out"
export IOS_SDK="${IOS_SDK:-$PWD/.build/iPhoneOS6.1.sdk}"
cd .build/libwebp-1.6.0
for f in src/dec/*.c src/dsp/{alpha_processing,cpu,dec,dec_clip_tables,filters,lossless,rescaler,upsampling,yuv}.c \
    src/dsp/{alpha_processing,dec,filters,lossless,rescaler,upsampling,yuv}_neon.c \
    src/utils/{bit_reader_utils,color_cache_utils,filters_utils,huffman_utils,palette,quant_levels_dec_utils,random_utils,rescaler_utils,thread_utils,utils}.c; do
    obj="$out/$(basename "$f" .c).o"
    if [[ ! -f "$obj" || "$f" -nt "$obj" ]]; then
        /usr/bin/clang -target armv7-apple-ios6.0 -isysroot "$IOS_SDK" -I. -Os -DNDEBUG -c "$f" -o "$obj"
    fi
done
/usr/bin/libtool -static -o "$out/libwebp.a" "$out"/*.o
