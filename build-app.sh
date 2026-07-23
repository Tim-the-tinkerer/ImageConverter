#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

LAUNCH=true
for arg in "$@"; do
    case "${arg}" in
        --no-launch) LAUNCH=false ;;
    esac
done

APP="ImageConverter.app"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

if [[ ! -f Assets/AppIcon.icns ]]; then
    echo "Generating app icon..."
    swift Scripts/GenerateAppIcon.swift
fi

echo "Building Image Converter 1.0.2 (release)..."
swift build -c release

echo "Assembling ${APP}..."
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS"
mkdir -p "${APP}/Contents/Resources"
cp .build/release/ImageConverter "${APP}/Contents/MacOS/ImageConverter"
chmod +x "${APP}/Contents/MacOS/ImageConverter"
cp AppInfo.plist "${APP}/Contents/Info.plist"

# Copy SPM resource bundle if present (Help.html, etc.)
if [[ -d ".build/release/ImageConverter_ImageConverter.bundle" ]]; then
    cp -R ".build/release/ImageConverter_ImageConverter.bundle" \
        "${APP}/Contents/Resources/"
fi

# Also place Help.html at Resources root for easy Bundle.main lookup
if [[ -f "Sources/ImageConverter/Resources/Help.html" ]]; then
    cp "Sources/ImageConverter/Resources/Help.html" "${APP}/Contents/Resources/Help.html"
fi

if [[ -f Assets/AppIcon.icns ]]; then
    cp Assets/AppIcon.icns "${APP}/Contents/Resources/"
fi

echo "Signing ${APP}..."
xattr -cr "${APP}" 2>/dev/null || true
codesign --force --sign - --timestamp=none "${APP}/Contents/MacOS/ImageConverter"
codesign --force --sign - --timestamp=none "${APP}"

echo "Done: ${APP} (v1.0.2)"
if [[ "${LAUNCH}" == "true" ]]; then
    echo "Launching..."
    open "${APP}"
fi
