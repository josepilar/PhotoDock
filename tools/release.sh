#!/bin/bash
# Stage only the public installers and the files needed to serve the local feed.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)
if [[ ${GITHUB_REF_TYPE:-} == tag && ${GITHUB_REF_NAME:-} != "v$version" ]]; then
    echo "Expected tag v$version to match App/Info.plist." >&2
    exit 1
fi

deb=$(sed -n 's|^Filename: \./||p' dist/cydia/Packages)
[[ "$deb" == local.photoferry.legacy_*_iphoneos-arm.deb && "$deb" != */* ]]
mkdir -p dist/release
cp dist/PhotoDock.ipa dist/release/PhotoDock.ipa
cp "dist/cydia/$deb" dist/release/PhotoDock.deb
# A previous version's DEB may still be in dist/cydia on a developer's Mac.
rm -f dist/release/PhotoDock-Cydia.zip
/usr/bin/zip -qX dist/release/PhotoDock-Cydia.zip \
    'Start PhotoDock Source.command' tools/serve.py tools/pair.py tools/devices.py \
    dist/cydia/{CydiaIcon.png,Release,Packages,Packages.gz,Packages.bz2} "dist/cydia/$deb"
