#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
python3 tests/check_devices.py
/usr/bin/clang -fobjc-arc -fblocks -IApp -Wall -Werror -Wno-deprecated-declarations -framework Foundation App/Server.m App/FerryAPI.m tests/APIProbe.m -o .build/APIProbe
python3 tests/mock.py
webp="$(brew --prefix webp)"
/usr/bin/clang -fobjc-arc -fblocks -IApp -Wall -Werror -Wno-deprecated-declarations \
    -I"$webp/include" -L"$webp/lib" -lwebp -framework Foundation -framework CoreGraphics -framework ImageIO \
    App/Server.m App/FerryAPI.m App/Gallery.m App/Thumbnails.m App/TileStorage.m App/ThumbnailPixels.m tests/TileProbe.m -o .build/TileProbe
.build/TileProbe
/usr/bin/clang -fobjc-arc -fblocks -IApp -Wall -Werror \
    -I"$webp/include" -L"$webp/lib" -lwebp -framework Foundation -framework CoreGraphics -framework ImageIO \
    App/Preview.m App/TileStorage.m tests/PreviewProbe.m -o .build/PreviewProbe
.build/PreviewProbe
/usr/bin/clang -fobjc-arc -fblocks -IApp -Wall -Werror -Wno-deprecated-declarations -framework Foundation \
    App/Server.m App/Gallery.m tests/GalleryProbe.m -o .build/GalleryProbe
.build/GalleryProbe
