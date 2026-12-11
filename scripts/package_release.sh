#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacPad"
VERSION="${1:-1.0.0}"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_STAGE="$DIST_DIR/dmg_stage"
DMG_OUT="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-universal.dmg"
ZIP_OUT="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-universal.zip"

echo "==> 1. Building offline web bundle..."
cd "$ROOT_DIR/web"
BUN_BIN="${BUN_BIN:-$(command -v bun || echo "$HOME/.bun/bin/bun")}"
if [[ ! -x "$BUN_BIN" ]]; then
  echo "ERROR: bun not found. Install bun first: curl -fsSL https://bun.sh/install | bash"
  exit 1
fi
if [[ ! -d node_modules ]]; then
  "$BUN_BIN" install
fi
"$BUN_BIN" run build
mkdir -p "$ROOT_DIR/Resources/web/katex"
cp -f node_modules/katex/dist/katex.min.css "$ROOT_DIR/Resources/web/katex/"
cp -Rf node_modules/katex/dist/fonts "$ROOT_DIR/Resources/web/katex/"

echo "==> 2. Building Universal Release Swift binary (arm64 + x86_64)..."
cd "$ROOT_DIR"
ARCH_LABEL="universal"
if swift build -c release --arch arm64 --arch x86_64; then
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  BIN_PATH="${BIN_DIR}/${APP_NAME}"
else
  echo "WARN: Universal cross-compile unavailable, falling back to host arm64 release build..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  BIN_PATH="${BIN_DIR}/${APP_NAME}"
  ARCH_LABEL="$(uname -m)"
  DMG_OUT="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH_LABEL}.dmg"
  ZIP_OUT="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH_LABEL}.zip"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: built binary not found at $BIN_PATH"
  exit 1
fi
echo "==> Built binary architectures:"
file "$BIN_PATH"

echo "==> 3. Generating macOS AppIcon.icns..."
ICON_TMP="$DIST_DIR/icon_build"
rm -rf "$ICON_TMP"
mkdir -p "$ICON_TMP"
swift "$ROOT_DIR/scripts/make_icon.swift" "$ICON_TMP"
iconutil -c icns "$ICON_TMP/AppIcon.iconset" -o "$ICON_TMP/AppIcon.icns"

echo "==> 4. Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
cp -R "$ROOT_DIR/Resources/web" "$APP_BUNDLE/Contents/Resources/web"
cp "$ICON_TMP/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>MacPad</string>
    <key>CFBundleExecutable</key>
    <string>MacPad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.macpad.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacPad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Markdown Document</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>md</string>
                <string>markdown</string>
                <string>mdx</string>
                <string>mkd</string>
                <string>mdown</string>
            </array>
            <key>LSItemContentTypes</key>
            <array>
                <string>net.daringfireball.markdown</string>
                <string>public.plain-text</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Plain Text &amp; Log Document</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>txt</string>
                <string>log</string>
                <string>out</string>
                <string>err</string>
                <string>csv</string>
                <string>tsv</string>
                <string>ini</string>
                <string>conf</string>
                <string>cfg</string>
                <string>env</string>
                <string>properties</string>
                <string>toml</string>
            </array>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.plain-text</string>
                <string>public.text</string>
                <string>public.log</string>
                <string>public.comma-separated-values-text</string>
                <string>public.tab-separated-values-text</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Structured Data &amp; Code</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>json</string>
                <string>jsonl</string>
                <string>yaml</string>
                <string>yml</string>
                <string>xml</string>
                <string>plist</string>
                <string>html</string>
                <string>htm</string>
                <string>css</string>
                <string>scss</string>
                <string>less</string>
                <string>svg</string>
                <string>sql</string>
                <string>js</string>
                <string>mjs</string>
                <string>cjs</string>
                <string>jsx</string>
                <string>ts</string>
                <string>tsx</string>
                <string>vue</string>
                <string>py</string>
                <string>java</string>
                <string>kt</string>
                <string>go</string>
                <string>rs</string>
                <string>c</string>
                <string>h</string>
                <string>cpp</string>
                <string>swift</string>
                <string>sh</string>
                <string>zsh</string>
                <string>bash</string>
            </array>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.json</string>
                <string>public.yaml</string>
                <string>public.xml</string>
                <string>public.html</string>
                <string>public.source-code</string>
                <string>public.shell-script</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "==> 5. Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> 6. Creating ZIP archive (${ZIP_OUT})..."
rm -f "$ZIP_OUT"
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_OUT"

echo "==> 7. Creating DMG installer (${DMG_OUT})..."
rm -rf "$DMG_STAGE" "$DMG_OUT"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "${APP_NAME} v${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT"

rm -rf "$ICON_TMP" "$DMG_STAGE"

echo ""
echo "==> Release packages ready:"
ls -lh "$ZIP_OUT" "$DMG_OUT"
echo "==> SHA-256:"
shasum -a 256 "$ZIP_OUT" "$DMG_OUT"
