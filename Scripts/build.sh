#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi
case "${1:-}" in
    "") archs=("$(uname -m)") ;;
    --universal) archs=(arm64 x86_64) ;;
    *) echo "Usage: $0 [--universal]" >&2; exit 2 ;;
esac
tmp="${BUILD_DIR:-$PWD/.build/native}"
app="$PWD/DotFrame.app/Contents"
mkdir -p "$tmp/Cache" "$tmp/AppIcon.iconset" "$app/MacOS" "$app/Resources/samples"
flags=(-swift-version 5 -module-cache-path "$tmp/Cache" -Osize -whole-module-optimization)
bins=()
for arch in "${archs[@]}"; do
    echo "Building DotFrame ($arch)"
    xcrun swiftc "${flags[@]}" -target "$arch-apple-macosx14" -module-name DotFrame -Xlinker -x \
        Sources/DotFrame/*.swift -o "$tmp/DotFrame-$arch"
    bins+=("$tmp/DotFrame-$arch")
done
xcrun swiftc "${flags[@]}" Scripts/Icon.swift -o "$tmp/Icon"
"$tmp/Icon" "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Resources/DotFrame.icns"
cp Resources/Info.plist "$app/Info.plist"
install -m 644 samples/{reference.png,招手猫.mp4} "$app/Resources/samples/"
if (( ${#bins[@]} == 1 )); then
    cp "${bins[0]}" "$app/MacOS/DotFrame.new"
else
    xcrun lipo -create "${bins[@]}" -output "$app/MacOS/DotFrame.new"
fi
mv -f "$app/MacOS/DotFrame.new" "$app/MacOS/DotFrame"
codesign --force --sign - --timestamp=none "$PWD/DotFrame.app"
codesign --verify --strict --all-architectures "$PWD/DotFrame.app"
printf 'Built %s/DotFrame.app\n' "$PWD"
