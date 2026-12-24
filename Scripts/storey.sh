#!/bin/zsh
# Builds Storey.app, the planner for rooms and floors, and a zip of it that can be passed on. It runs on Apple and Intel Macs.
#
#   Scripts/storey.sh [folder]       into dist/ by default
#
# The app is put together apart, unpacked from its zip somewhere else, and checked there. Only then does it take the place of the old one.
set -euo pipefail
cd "${0:A:h}/.."
[[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
out=${1:-dist}; mkdir -p "$out"

# The planner is one page. With Node and its tools at hand it is made anew, and otherwise the one that lies in the folder goes in.
if [[ -d planner/node_modules ]] && command -v node >/dev/null; then (cd planner && node build.ts) && cp planner/out/Storey.html Sources/StoreyApp/Storey.html; fi
version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' planner/package.json); build=$(git rev-list --count HEAD 2>/dev/null || echo 1)
flags=(-c release --arch arm64 --arch x86_64 --scratch-path "${LINTEL_BUILD:-.build}-storey" --product StoreyApp)
swift build "${flags[@]}"
bin=$(swift build "${flags[@]}" --show-bin-path)

work=$(mktemp -d "${TMPDIR:-/tmp}/storey-bundle.XXXXXX"); trap 'rm -rf "${work:?}"' EXIT
app="$work/Storey.app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/StoreyApp" "$app/Contents/MacOS/Storey"; strip -x "$app/Contents/MacOS/Storey" 2>/dev/null
cp Sources/StoreyApp/Storey.html docs/licences/pdfjs.txt "$app/Contents/Resources/"
swift Scripts/icon/cut.swift mac "$work/Storey.iconset"; iconutil -c icns "$work/Storey.iconset" -o "$app/Contents/Resources/Storey.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Storey</string>
  <key>CFBundleDisplayName</key><string>Storey</string>
  <key>CFBundleIdentifier</key><string>io.github.techmines.storey</string>
  <key>CFBundleExecutable</key><string>Storey</string>
  <key>CFBundleIconFile</key><string>Storey</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.graphics-design</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Pranav Jangid, TECHMINES</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Storey project</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>io.github.techmines.storey.project</string></array>
  </dict></array>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>io.github.techmines.storey.project</string>
    <key>UTTypeDescription</key><string>Storey project</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>storey</string><string>roomwright</string></array></dict>
  </dict></array>
</dict></plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"
# Signed for this Mac only. Passing it on without a warning needs an Apple developer certificate.
codesign --force --sign - "$app" 2>/dev/null
zip="Storey-$version-mac.zip"; ditto -c -k --sequesterRsrc --keepParent "$app" "$work/$zip"

# The unpacked copy, in a folder with a space and another script in its name.
place="$work/checked नमूना"; mkdir "$place"; ditto -x -k "$work/$zip" "$place"; copy="$place/Storey.app"
codesign --verify --deep --strict "$copy"
[[ "$(lipo -archs "$copy/Contents/MacOS/Storey")" == "x86_64 arm64" ]] || { echo "FAILED: it isn't for both kinds of Mac"; exit 1; }
cmp -s "$copy/Contents/Resources/Storey.html" Sources/StoreyApp/Storey.html || { echo "FAILED: the page in it is another one"; exit 1; }
outside=$(otool -L "$copy/Contents/MacOS/Storey" | grep $'^\t' | awk '{print $1}' | grep -vE '^(/System/Library/|/usr/lib/)' || true); [[ -z "$outside" ]] || { echo "FAILED: it needs $outside"; exit 1; }
run() { perl -e 'alarm 90; exec { $ARGV[0] } @ARGV' "$copy/Contents/MacOS/Storey" || { echo "FAILED: the app's own check"; exit 1; }; }
export STOREY_CHECK="${STOREY_LOOK:-$work/seen}"
run; STOREY_CHECK_AGAIN=1 run; STOREY_CHECK_CLEAR=1 run

rm -rf "${out:?}/Storey.app"; mv "$app" "$out/Storey.app"; mv "$work/$zip" "$out/$zip"; (cd "$out" && shasum -a 256 "$zip" > "$zip.sha256")
echo "Built $out/Storey.app $version ($build), $(du -sh "$out/Storey.app" | cut -f1 | tr -d ' '), and $out/$zip"
