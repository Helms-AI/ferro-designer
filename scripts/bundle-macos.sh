#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -n "${FERRO_BIN:-}" ]; then
  FERRO_COMPILER="$FERRO_BIN"
elif [ -x "$ROOT/../ferro/target/release/ferro" ]; then
  FERRO_COMPILER="$ROOT/../ferro/target/release/ferro"
elif [ -x "$ROOT/../ferro/ferro/target/release/ferro" ]; then
  FERRO_COMPILER="$ROOT/../ferro/ferro/target/release/ferro"
elif command -v ferro >/dev/null 2>&1; then
  FERRO_COMPILER="$(command -v ferro)"
else
  echo "error: ferro compiler not found (set FERRO_BIN or build ../ferro/target/release/ferro)" >&2
  exit 1
fi
PKG="$ROOT/hosts/macos-swiftui"
# Pull request checks set "debug" to reuse the test build. Everything else ships "release".
CONFIGURATION="${FERRO_DESIGNER_CONFIGURATION:-release}"
case "$CONFIGURATION" in
  release|debug) ;;
  *) echo "error: FERRO_DESIGNER_CONFIGURATION must be release or debug" >&2; exit 1 ;;
esac
APP="$ROOT/dist/FerroDesigner.app"
CONTENTS="$APP/Contents"
VER="$(tr -d '[:space:]' < "$ROOT/VERSION")"

echo "==> [1/4] Compiling pure-Ferro MVU core (ferro-designer-core)..."
mkdir -p "$ROOT/.build" "$ROOT/target/release" "$ROOT/dist" "$ROOT/plugin/runtime"
"$FERRO_COMPILER" build --target macos-arm64 "$ROOT" -o "$ROOT/.build/ferro-designer-core"
cp "$ROOT/.build/ferro-designer-core" "$ROOT/target/release/ferro-designer-core"

echo "==> [2/4] Building native SwiftUI 6 app + AI-native CLI/MCP ($CONFIGURATION)..."
swift build -c "$CONFIGURATION" --package-path "$PKG"

echo "==> [3/4] Assembling dist/FerroDesigner.app (v${VER})..."
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

cp "$PKG/.build/$CONFIGURATION/FerroDesigner" "$CONTENTS/MacOS/FerroDesigner"
cp "$ROOT/.build/ferro-designer-core" "$CONTENTS/Resources/ferro-designer-core"
cp "$ROOT/branding/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
# The wordmark's typeface and the icon in the top bar. The app cannot start without them.
cp -R "$PKG/.build/$CONFIGURATION/FerroDesigner_FerroDesigner.bundle" "$CONTENTS/Resources/"

cp "$PKG/.build/$CONFIGURATION/ferro-designer" "$ROOT/plugin/runtime/ferro-designer-macos-arm64"
cp "$ROOT/.build/ferro-designer-core" "$ROOT/plugin/runtime/ferro-designer-core-macos-arm64"
chmod +x "$ROOT/plugin/runtime/ferro-designer" "$ROOT/plugin/runtime/ferro-designer-macos-arm64" "$ROOT/plugin/runtime/ferro-designer-core-macos-arm64" "$CONTENTS/MacOS/FerroDesigner" "$CONTENTS/Resources/ferro-designer-core"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>Ferro Designer</string>
	<key>CFBundleExecutable</key>
	<string>FerroDesigner</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>ai.helms.ferrodesigner</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Ferro Designer</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VER}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> [4/4] Signing inside-out, verifying, and smoke-testing..."
SIGN_ID="${CODESIGN_IDENTITY:-}"
if [ -z "$SIGN_ID" ] && command -v security >/dev/null 2>&1; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  SIGN_ID="$(printf '%s\n' "$IDENTITIES" | awk '/Developer ID Application:/ { print $2; exit }')"
  if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(printf '%s\n' "$IDENTITIES" | awk '/Apple Development:/ { print $2; exit }')"
  fi
fi
if [ -z "$SIGN_ID" ]; then
  SIGN_ID="-"
fi

sign_target() {
  target="$1"
  if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$target"
  else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$target"
  fi
}

if [ "$SIGN_ID" = "-" ]; then
  echo "Signing mode: ad-hoc (-)"
else
  echo "Signing mode: Apple Developer identity (${SIGN_ID})"
fi

sign_target "$CONTENTS/Resources/ferro-designer-core"
sign_target "$ROOT/plugin/runtime/ferro-designer-macos-arm64"
sign_target "$ROOT/plugin/runtime/ferro-designer-core-macos-arm64"
sign_target "$CONTENTS/MacOS/FerroDesigner"
sign_target "$APP"

codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dvv "$APP" 2>&1 | grep -E 'Authority=|TeamIdentifier=|flags=' || true
"$ROOT/plugin/runtime/ferro-designer" --version
echo "Built $APP successfully."
