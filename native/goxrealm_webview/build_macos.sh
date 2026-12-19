#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_BIN_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)/addons/goxrealm_webview/bin"
mkdir -p "${ADDON_BIN_DIR}"

CONFIGS=("Release" "Debug")
if [[ "${1:-Both}" != "Both" ]]; then
    CONFIGS=("$1")
fi

for CFG in "${CONFIGS[@]}"; do
    CFG_LOWER="$(echo "${CFG}" | tr '[:upper:]' '[:lower:]')"
    BUILD_DIR="${SCRIPT_DIR}/build/macos-${CFG_LOWER}"

    cmake -S "${SCRIPT_DIR}" -B "${BUILD_DIR}" \
        -DCMAKE_BUILD_TYPE="${CFG}" \
        -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="11.0"

    cmake --build "${BUILD_DIR}" --parallel

    SRC_DYLIB="${BUILD_DIR}/libgoxrealm_webview.dylib"
    DST_DYLIB="${ADDON_BIN_DIR}/libgoxrealm_webview.macos.${CFG_LOWER}.universal.dylib"
    cp -f "${SRC_DYLIB}" "${DST_DYLIB}"
    echo "Deployed: ${DST_DYLIB}"
done
