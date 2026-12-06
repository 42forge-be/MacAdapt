#!/bin/bash
# Builds build/MacAdapt.app from the Swift package.
#
#   scripts/build-app.sh          build and sign
#   scripts/build-app.sh --run    build, sign, (re)launch
#
# Signing matters here: macOS ties the Accessibility grant to the code
# signature. With a real certificate the grant survives rebuilds; with ad-hoc
# signing ("-") you have to re-grant after every build. Set SIGN_IDENTITY to
# override the certificate that is picked automatically.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/MacAdapt.app"

swift build -c release

pkill -x MacAdapt 2>/dev/null || true

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/MacAdapt" "$APP/Contents/MacOS/MacAdapt"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/^ *1\)/ {print $2}')}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="-"
  echo "No signing certificate found: signing ad-hoc (Accessibility must be re-granted after each build)."
fi
codesign --force --options runtime --sign "$IDENTITY" "$APP"

echo "Built $APP"

if [ "${1:-}" = "--run" ]; then
  open "$APP"
fi
