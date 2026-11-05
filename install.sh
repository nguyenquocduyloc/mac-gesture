#!/bin/bash
# ============================================================================
# MacGesture — Build & install
# ============================================================================
# Builds the Global variant, replaces /Applications/MacGesture.app, and
# relaunches it. With a stable signing identity, Accessibility is preserved.
#
# Usage:
#   ./install.sh              # Global build
#   GLOBAL_MODE=0 ./install.sh  # Browser-only build
#
# After switching from an ad-hoc build for the first time, reset TCC once:
#   tccutil reset Accessibility com.macgesture.app
# ============================================================================

set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="MacGesture"
DEST="/Applications/${APP_NAME}.app"

if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "MacGesture Local Signing"; then
    echo "⚠️  Stable signing identity not found."
    echo "   Run ./setup-signing.sh once to keep Accessibility across rebuilds."
    echo ""
fi

GLOBAL_MODE="${GLOBAL_MODE:-1}" ./build.sh

echo "📦 Installing to ${DEST}..."
pkill -x "${APP_NAME}" 2>/dev/null || true
sleep 0.5
rm -rf "${DEST}"
ditto "./build/${APP_NAME}.app" "${DEST}"

echo "🚀 Launching..."
open "${DEST}"

echo ""
echo "✅ Installed ${APP_NAME} $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "${DEST}/Contents/Info.plist")"
echo "   If Accessibility is not granted on the first stable-signed launch:"
echo "   tccutil reset Accessibility com.macgesture.app"
echo "   open \"${DEST}\""
