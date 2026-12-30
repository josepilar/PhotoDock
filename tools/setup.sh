#!/bin/bash
# Local toolchain for running the classic armv7 linker alongside current Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
cd .build
if [[ ! -x toolchain/bin/arm-apple-darwin11-ld ]]; then
    rev=904de2a71d4da6a9b30d2efaf912a10ddc7d9ddb
    curl -fsSL --retry 3 "https://codeload.github.com/tpoechtrager/cctools-port/tar.gz/$rev" -o ld.tar.gz
    mkdir -p cctools-src
    tar xzf ld.tar.gz --strip-components=1 -C cctools-src
    prefix="$PWD/toolchain"
    export CC=/usr/bin/clang CXX=/usr/bin/clang++
    export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
    (cd cctools-src/cctools
     ./configure --prefix="$prefix" --target=arm-apple-darwin11 --without-libtapi
     gmake -j8 && gmake install)
fi
if [[ ! -d libwebp-1.6.0 ]]; then
    curl -fsSL --retry 3 https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz -o webp.tar.gz
    echo 'e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564  webp.tar.gz' | shasum -a 256 -c -
    tar xzf webp.tar.gz
fi
if [[ ! -d "${IOS_SDK:-iPhoneOS6.1.sdk}" ]]; then
    echo 'Set IOS_SDK to your iPhoneOS6.1.sdk from Xcode 4.6.x.' >&2
    exit 1
fi
