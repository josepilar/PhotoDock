#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export IOS_SDK="${IOS_SDK:-$PWD/.build/iPhoneOS6.1.sdk}"
ld64="${LD64:-$PWD/.build/toolchain/bin/arm-apple-darwin11-ld}"
app="$PWD/.build/Payload/PhotoFerry.app"
mkdir -p "$app" dist
if [[ ! -f .build/webp/libwebp.a || tools/webp.sh -nt .build/webp/libwebp.a ]]; then tools/webp.sh; fi
if [[ ! -x .build/artwork || tools/Artwork.swift -nt .build/artwork ]]; then
    /usr/bin/swiftc tools/Artwork.swift -o .build/artwork
fi
master="$PWD/Artwork/PhotoDock.png"
(cd "$app"; ../../artwork "$master")
cp App/Info.plist "$app/"
cp LICENSE "$app/PhotoDock-License.txt"
cp .build/libwebp-1.6.0/COPYING "$app/WebP-License.txt"
cp .build/libwebp-1.6.0/PATENTS "$app/WebP-Patents.txt"
plutil -lint "$app/Info.plist"
objects=()
for src in App/*.m; do
    obj=".build/$(basename "$src" .m).o"
    /usr/bin/clang -target armv7-apple-ios6.0 -isysroot "$IOS_SDK" -I.build/libwebp-1.6.0/src \
        -fobjc-arc -fblocks -Os -Wall -Wextra -Wno-unused-parameter -Werror -c "$src" -o "$obj"
    objects+=("$obj")
done
"$ld64" -arch armv7 -iphoneos_version_min 6.0 -sdk_version 6.1 -no_data_const -no_fixup_chains \
    -syslibroot "$IOS_SDK" -pie -dead_strip -o "$app/PhotoFerry" "${objects[@]}" .build/webp/libwebp.a \
    -framework UIKit -framework AssetsLibrary -framework ImageIO -framework CoreGraphics \
    -framework Foundation -framework CoreFoundation -framework SystemConfiguration -framework Security \
    -framework QuartzCore -lobjc -lSystem
ldid -S -Hsha1 "$app/PhotoFerry"
rm -f dist/PhotoDock.ipa
(cd .build && /usr/bin/zip -qrX ../dist/PhotoDock.ipa Payload)
file "$app/PhotoFerry"
otool -l "$app/PhotoFerry" | grep -A3 LC_VERSION_MIN_IPHONEOS
ls -lh dist/PhotoDock.ipa
python3 tools/package.py
