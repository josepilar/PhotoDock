#!/bin/bash
# Double-click on the Mac to reopen the local installer for thirty minutes.
set -e
cd "$(dirname "$0")"
if [[ ! -f dist/cydia/Packages ]]; then
    echo 'Build the package with tools/build.sh first.'
    exit 1
fi
exec /usr/bin/env python3 tools/serve.py --port 8087
