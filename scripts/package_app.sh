#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacPad"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
INSTALL_TARGET="/Applications/${APP_NAME}.app"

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

echo "==> 2. Building Release Swift binary..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$ROOT_DIR/.build/release/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: release binary not found at $BIN_PATH"
  exit 1
fi

echo "==> 3. Generating macOS AppIcon.icns..."
ICON_TMP="$ROOT_DIR/dist/icon_build"
mkdir -p "$ICON_TMP"
swift "$ROOT_DIR/scripts/make_icon.swift" "$ICON_TMP"
iconutil -c icns "$ICON_TMP/AppIcon.iconset" -o "$ICON_TMP/AppIcon.icns"

echo "==> 4. Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
cp -R "$ROOT_DIR/Resources/web" "$APP_BUNDLE/Contents/Resources/web"
cp "$ICON_TMP/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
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
    <string>1.0.0</string>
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

echo "==> 5. Ad-hoc signing & installing to ${INSTALL_TARGET}..."
codesign --force --deep --sign - "$APP_BUNDLE"
rm -rf "$INSTALL_TARGET"
cp -R "$APP_BUNDLE" "$INSTALL_TARGET"

# Register with macOS LaunchServices so Finder "Open With" sees MacPad immediately
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREG" ]]; then
  "$LSREG" -f "$INSTALL_TARGET"
fi

rm -rf "$ICON_TMP"
echo "==> Done! Installed to $INSTALL_TARGET"
du -sh "$INSTALL_TARGET"
