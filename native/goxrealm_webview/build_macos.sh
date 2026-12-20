#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_BIN_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)/addons/goxrealm_webview/bin"
mkdir -p "${ADDON_BIN_DIR}"

case "${1:-Both}" in
    Both) configs=(release debug) ;;
    Release) configs=(release) ;;
    Debug) configs=(debug) ;;
    *) echo "Usage: $0 [Both|Release|Debug]" >&2; exit 2 ;;
esac

cd "$SCRIPT_DIR"
stage="$(mktemp -d "$SCRIPT_DIR/.macos.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
for config in "${configs[@]}"; do
    name="libgoxrealm_webview.macos.$config.universal.dylib"
    flags=(-O2 -DNDEBUG)
    if [[ "$config" == debug ]]; then flags=(-O0 -g); fi
    xcrun --sdk macosx clang++ -std=c++17 -dynamiclib -fobjc-arc \
        -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 "${flags[@]}" \
        -Isrc -Ithird_party/godot_api -install_name "@rpath/$name" \
        src/gdext_api.cpp src/gox_webview.cpp src/register_types.cpp src/macos/wkwebview_backend.mm \
        src/macos/taa_progress.mm -framework QuartzCore \
        -framework WebKit -framework AppKit -framework CoreGraphics -framework Foundation \
        -o "$stage/$name"
    codesign --force --sign - "$stage/$name"
    mv -f "$stage/$name" "$ADDON_BIN_DIR/"
    echo "Deployed: $ADDON_BIN_DIR/$name"
done
