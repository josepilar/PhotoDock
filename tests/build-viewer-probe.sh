#!/bin/bash
# Run tools/build.sh first. Link the same viewer objects into an optional, offline UIKit check.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="${IOS_SDK:-$PWD/.build/iPhoneOS6.1.sdk}"
ld64="${LD64:-$PWD/.build/toolchain/bin/arm-apple-darwin11-ld}"
/usr/bin/clang -target armv7-apple-ios6.0 -isysroot "$sdk" -IApp -fobjc-arc -fblocks -Os -Wall -Werror \
    -c tests/ViewerUIProbe.m -o .build/ViewerUIProbe.o
"$ld64" -arch armv7 -iphoneos_version_min 6.0 -sdk_version 6.1 -no_data_const -no_fixup_chains \
    -syslibroot "$sdk" -pie -dead_strip -o .build/ViewerUIProbe \
    .build/{ViewerUIProbe,Picture,PhotoPage,Preview,FerryAPI,Thumbnails,ThumbnailPixels,TileStorage,Gallery,LocalPhotos,Server,Details,Settings,Account,Photos,Backup}.o .build/webp/libwebp.a \
    -framework UIKit -framework Security -framework SystemConfiguration -framework AssetsLibrary -framework ImageIO -framework CoreGraphics -framework Foundation \
    -framework CoreFoundation -framework QuartzCore -lobjc -lSystem
ldid -S -Hsha1 .build/ViewerUIProbe
