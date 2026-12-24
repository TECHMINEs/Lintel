#!/bin/zsh
# Builds Lintel.app and a zip of it that can be passed on.
#
#   Scripts/bundle.sh                 for this kind of Mac, into dist/
#   Scripts/bundle.sh --universal     for Apple and Intel Macs
#   Scripts/bundle.sh --rules         without the model fitted on research data (see docs/MODEL.md)
#   Scripts/bundle.sh --out folder    somewhere other than dist/
#
# The new app is put together apart, checked, and only then put in the place of the old one, which is kept beside it
# as "Lintel, before.app".
set -euo pipefail
cd "${0:A:h}/.."
# Use full Xcode even when only the command line tools are selected.
[[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

flags=(-c release); out=dist; kind=""; chips=$(uname -m)
while (( $# )); do
  case "$1" in
    --universal) flags+=(--arch arm64 --arch x86_64); chips=universal ;;
    --rules) flags+=(-Xswiftc -DRULES_ONLY); kind="-rules" ;;
    --out) out="${2:?--out needs a folder}"; shift ;;
    *) echo "There is no option $1."; exit 1 ;;
  esac
  shift
done

# The two kinds are built apart, so that nothing of one can end up in the other.
flags+=(--scratch-path "${LINTEL_BUILD:-.build}$kind")

# The planner is one page. With Node and its tools at hand it is made anew, and otherwise the one that lies in the folder goes in.
if [[ -d planner/node_modules ]] && command -v node >/dev/null; then (cd planner && node build.ts) && cp planner/out/Roomwright.html Sources/Resources/Roomwright.html; fi
version=$(cat VERSION)
# Counts up by itself, so that two builds of one version can be told apart.
build=$(git rev-list --count HEAD 2>/dev/null || echo 1)
swift build "${flags[@]}" --product LintelApp
swift build "${flags[@]}" --product lintel
bin=$(swift build "${flags[@]}" --show-bin-path)

mkdir -p "$out"
work=$(mktemp -d "${TMPDIR:-/tmp}/lintel-bundle.XXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/Lintel.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/LintelApp" "$app/Contents/MacOS/Lintel"
cp "$bin/lintel" "$app/Contents/Resources/lintel"
cp -R "$bin/Lintel_LintelApp.bundle" "$app/Contents/Resources/"
# Names that only a debugger wants. They are a third of the size.
strip -x "$app/Contents/MacOS/Lintel" "$app/Contents/Resources/lintel" 2>/dev/null
swift Scripts/icon.swift "$work/Lintel.iconset"
iconutil -c icns "$work/Lintel.iconset" -o "$app/Contents/Resources/Lintel.icns"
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
  <key>CFBundleVersion</key><string>$build</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Pranav Jangid, TECHMINES</string>
  <key>CFBundleDocumentTypes</key><array>
    <dict>
      <key>CFBundleTypeName</key><string>Floor plan</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string><string>public.svg-image</string><string>com.autodesk.dxf</string><string>public.png</string><string>public.jpeg</string><string>public.heic</string><string>public.tiff</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Lintel project</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>io.github.techmines.lintel.project</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Roomwright project</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>LSItemContentTypes</key><array><string>io.github.techmines.roomwright.project</string></array>
    </dict>
  </array>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>io.github.techmines.lintel.project</string>
    <key>UTTypeDescription</key><string>Lintel project</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>lintel</string></array></dict>
  </dict><dict>
    <key>UTTypeIdentifier</key><string>io.github.techmines.roomwright.project</string>
    <key>UTTypeDescription</key><string>Roomwright project</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>roomwright</string></array></dict>
  </dict></array>
</dict></plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"

# Signed for this Mac only, from the inside out. Passing it on without a warning needs an Apple developer certificate.
codesign --force --sign - "$app/Contents/Resources/lintel" 2>/dev/null
codesign --force --sign - "$app" 2>/dev/null

# ditto keeps what makes an app an app: which files may run, and links. A plain zip of the folder loses the first.
zip="Lintel-$version$kind-mac-$chips.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/$zip"
Scripts/check-bundle.sh "$work/$zip" ${kind:+--rules}

if [[ -d "$out/Lintel.app" ]]; then rm -rf "$out/Lintel, before.app"; mv "$out/Lintel.app" "$out/Lintel, before.app"; fi
mv "$app" "$out/Lintel.app"
mv "$work/$zip" "$out/$zip"
(cd "$out" && shasum -a 256 "$zip" > "$zip.sha256")
echo "Built $out/Lintel.app $version ($build), $(du -sh "$out/Lintel.app" | cut -f1 | tr -d ' '), and $out/$zip"
