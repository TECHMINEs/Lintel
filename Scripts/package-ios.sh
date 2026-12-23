#!/bin/zsh
# Packs the iPhone and iPad app: source, Xcode project, assets, samples, tests and guide, and the app built for the simulator.
#
#   Scripts/package-ios.sh [folder]       writes Lintel-iOS.zip and its checksum there (dist by default)
#
# Only what is committed goes in. The zip is then unpacked somewhere else, built and tested there, and thrown away if that fails.
set -euo pipefail
cd "${0:A:h}/.."; out=${1:-dist}; mkdir -p "$out"; out=${out:A}
[[ -z "$(git status --porcelain)" ]] || { echo "There are changes that aren't committed. Commit them first, so that the zip can be made again."; exit 1; }
work=$(mktemp -d -t lintel-ios); trap 'rm -rf "${work:?}"' EXIT
name=Lintel-iOS; mkdir "$work/pack" "$work/check"
git archive --format=tar --prefix=$name/ HEAD | tar -x -C "$work/pack"
echo "Version $(cat VERSION), $(git rev-parse --short HEAD), packed $(TZ=Asia/Kolkata date '+%d %B %Y %H:%M IST')" > "$work/pack/$name/BUILD.txt"
# Nothing that belongs to one person or one Mac.
if grep -rIlE "/Users/[a-z]|BEGIN (RSA|EC|OPENSSH) PRIVATE|[A-Za-z0-9._]+@gmail" "$work/pack/$name" | grep -v "Scripts/package-ios.sh"; then echo "The files above hold something private."; exit 1; fi

quiet() { local log="$work/$1.log"; shift; perl -e 'alarm 420; exec @ARGV' "$@" > "$log" 2>&1 || { grep -E "error:|✘|FAILED" "$log" | head -20; echo "Failed. Nothing was written."; exit 1; } }
ditto -c -k --keepParent "$work/pack/$name" "$work/source.zip"
ditto -x -k "$work/source.zip" "$work/check"
cd "$work/check/$name"
echo "Building the unpacked copy for the simulator"
quiet build xcodebuild -project iOS/Lintel.xcodeproj -scheme Lintel -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/dd" COMPILER_INDEX_STORE_ENABLE=NO build
echo "Testing the unpacked copy"
quiet test xcodebuild test -project iOS/Lintel.xcodeproj -scheme Lintel -destination 'platform=macOS,variant=Mac Catalyst,arch=arm64' -derivedDataPath "$work/dt" -only-testing:LintelTests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO
grep -hE "Test run with [1-9]" "$work/test.log" | tail -1
mkdir "$work/pack/$name/For the simulator"
ditto "$work/dd/Build/Products/Release-iphonesimulator/Lintel.app" "$work/pack/$name/For the simulator/Lintel.app"
echo "Start a simulator from Xcode (Open Developer Tool, Simulator) and drag Lintel.app onto it. This copy doesn't run on a real iPhone. For that, see iOS/INSTALL.md." > "$work/pack/$name/For the simulator/Read me.txt"
ditto -c -k --sequesterRsrc --keepParent "$work/pack/$name" "$work/$name.zip"
mv "$work/$name.zip" "$out/$name.zip"; cd "$out"; shasum -a 256 $name.zip > $name.zip.sha256
echo "$out/$name.zip, $(du -h $name.zip | cut -f1 | tr -d ' ')"
