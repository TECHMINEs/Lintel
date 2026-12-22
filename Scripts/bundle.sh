#!/bin/zsh
# Builds dist/Lintel.app. Pass --universal to include Intel Macs too.
set -euo pipefail
cd "${0:A:h}/.."
# Use full Xcode even when only the command line tools are selected.
[[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
flags=(-c release)
[[ "${1:-}" == "--universal" ]] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}" --product LintelApp
swift build "${flags[@]}" --product lintel
bin=$(swift build "${flags[@]}" --show-bin-path)
version=$(cat VERSION)

app=dist/Lintel.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/LintelApp" "$app/Contents/MacOS/Lintel"
cp "$bin/lintel" "$app/Contents/Resources/lintel"
cp -R "$bin/Lintel_LintelApp.bundle" "$app/Contents/Resources/"
swift Scripts/icon.swift dist/Lintel.iconset
iconutil -c icns dist/Lintel.iconset -o "$app/Contents/Resources/Lintel.icns"
rm -rf dist/Lintel.iconset
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Lintel</string>
  <key>CFBundleDisplayName</key><string>Lintel</string>
  <key>CFBundleIdentifier</key><string>io.github.techmines.lintel</string>
  <key>CFBundleExecutable</key><string>Lintel</string>
  <key>CFBundleIconFile</key><string>Lintel</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Pranav Jangid, TECHMINES</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Floor plan</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string><string>public.svg-image</string><string>com.autodesk.dxf</string><string>public.png</string><string>public.jpeg</string></array>
  </dict></array>
</dict></plist>
PLIST
# Signed for this Mac only. Sharing it widely needs an Apple developer certificate.
codesign --force --deep --sign - "$app" 2>/dev/null
echo "Built $app ($(du -sh "$app" | cut -f1 | tr -d ' '))"
