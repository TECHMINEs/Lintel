#!/bin/zsh
# Lets the app for iPad and iPhone go through a whole job, from a brief to a shared PDF, and starts it a second time. It runs on this Mac, without a simulator.
#
#   ios/check.sh [folder]      its files and pictures stay in the folder, if one is named
set -euo pipefail
cd "${0:A:h}/.."; [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
work=$(mktemp -d "${TMPDIR:-/tmp}/storey-ios.XXXXXX"); trap 'rm -rf "${work:?}"' EXIT; place=${1:-$work/place}; mkdir -p "$place/Projects"
xcodebuild -project ios/Storey.xcodeproj -scheme Storey -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath "$work/built" PRODUCT_BUNDLE_IDENTIFIER=io.github.techmines.storey.trial CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO build > "$work/log" 2>&1 || { grep -E "error:" "$work/log" | sort -u | head; exit 1; }
# It begins like on a device that has never seen the app.
fresh() { rm -rf "$HOME/Library/WebKit/io.github.techmines.storey.trial" "$HOME/Library/Caches/io.github.techmines.storey.trial" "$HOME/Library/Preferences/io.github.techmines.storey.trial.plist"; }
fresh
for part in 1 2; do STOREY_PLACE="$place" STOREY_CHECK=$part perl -e 'alarm 70; exec @ARGV' "$work/built/Build/Products/Debug-maccatalyst/Storey.app/Contents/MacOS/Storey" 2>/dev/null | grep -E "ok  |FAILED|passed|failed"; grep -q "all passed" "$place/Projects/check-$part.txt"; done
fresh
