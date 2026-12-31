#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi
tmp="${BUILD_DIR:-$PWD/.build/native}"
mkdir -p "$tmp/Cache"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14" -O -module-cache-path "$tmp/Cache" \
  Sources/DotFrame/{Art,TextSource,Media,Export,Studio}.swift Tests/Smoke.swift -o "$tmp/DotFrameTests"
"$tmp/DotFrameTests" "$tmp/Artifacts"
