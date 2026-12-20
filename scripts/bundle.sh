#!/bin/zsh
# SiC Monitor.app を組み立てる（release ビルド → Info.plist → sic 同梱 → ad-hoc 署名）。
# 何度実行してもよい（毎回 build/SiC Monitor.app を作り直す）。
# 使い方: scripts/bundle.sh
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

APP_NAME="SiC Monitor"
EXECUTABLE_NAME="$APP_NAME"        # Contents/MacOS/ の GUI の実行ファイル名
GUI_PRODUCT="SiCApp"               # SwiftPM の executableTarget 名
CLI_PRODUCT="sic"
MINIMUM_SYSTEM_VERSION="27.0"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"

# bundle ID は AppIdentity.swift の定数をそのまま使う（値を二重に持たない）。
IDENTITY_SWIFT="$ROOT/Sources/SiCCore/AppIdentity.swift"
BUNDLE_ID="$(sed -nE 's/.*static let bundleIdentifier = "([^"]+)".*/\1/p' "$IDENTITY_SWIFT")"
if [[ -z "$BUNDLE_ID" ]]; then
    echo "error: $IDENTITY_SWIFT から bundleIdentifier を読めなかった" >&2
    exit 1
fi
VERSION="${SIC_VERSION:-0.1.0}"

echo "==> swift build -c release"
swift build -c release --product "$GUI_PRODUCT"
swift build -c release --product "$CLI_PRODUCT"
BIN_DIR="$(swift build -c release --show-bin-path)"

for product in "$GUI_PRODUCT" "$CLI_PRODUCT"; do
    if [[ ! -x "$BIN_DIR/$product" ]]; then
        echo "error: $BIN_DIR/$product がない" >&2
        exit 1
    fi
done

echo "==> $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$GUI_PRODUCT" "$APP/Contents/MacOS/$EXECUTABLE_NAME"
# Cask の `binary "#{appdir}/SiC Monitor.app/Contents/MacOS/sic"` で呼べるように同梱する。
cp "$BIN_DIR/$CLI_PRODUCT" "$APP/Contents/MacOS/$CLI_PRODUCT"
# アイコン（scripts/make-icon.sh で作り直せる。icns はコミット済み）。
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ja</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MINIMUM_SYSTEM_VERSION</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> codesign (ad-hoc)"
# --deep で同梱の sic も署名し直される（識別子は codesign が付ける既定の値になる）。
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"

echo "done: $APP"
