#!/bin/bash
# Build MenuTuck.app (universal arm64 + x86_64) and ad-hoc sign it.
# Requires Xcode or the Xcode Command Line Tools (swiftc) on macOS.
set -euo pipefail
cd "$(dirname "$0")"

APP="MenuTuck.app"
rm -rf "$APP" .build-tmp
mkdir -p "$APP/Contents/MacOS" .build-tmp
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
if [ -d Resources/AppIcon.iconset ]; then
  iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
fi

for ARCH in arm64 x86_64; do
  echo "Compiling $ARCH..."
  clang -O -fobjc-arc -target "${ARCH}-apple-macos13.0" \
    -c Sources/MenuBarShim.m -o ".build-tmp/MenuBarShim-${ARCH}.o"
  swiftc -O \
    -target "${ARCH}-apple-macos13.0" \
    -import-objc-header Sources/MenuBarShim.h \
    Sources/main.swift ".build-tmp/MenuBarShim-${ARCH}.o" \
    -o ".build-tmp/MenuTuck-${ARCH}" \
    -framework AppKit -framework Carbon -framework ServiceManagement \
    -framework ApplicationServices
done

lipo -create .build-tmp/MenuTuck-arm64 .build-tmp/MenuTuck-x86_64 \
  -output "$APP/Contents/MacOS/MenuTuck"
rm -rf .build-tmp

# Sign with a stable identity when available so macOS permissions
# (Accessibility / System & App Protection Override) survive updates.
# Ad-hoc signing changes identity every build and resets permissions.
SIGN_IDENTITY="${SIGN_IDENTITY:-MenuTuck Signing}"
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
  echo "Signing with stable identity: $SIGN_IDENTITY"
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
else
  echo "No '$SIGN_IDENTITY' certificate found; ad-hoc signing (permissions reset on update)."
  codesign --force --deep --sign - "$APP"
fi
echo "Built $APP"
echo "macOS 27: move it to /Applications and launch it from there."
echo "Run it with: open $APP"
