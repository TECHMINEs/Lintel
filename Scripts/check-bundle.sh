#!/bin/zsh
# Unpacks a zipped Lintel.app somewhere it has never been and makes sure that it works there.
#
#   Scripts/check-bundle.sh dist/Lintel-1.1.0-mac-arm64.zip [--rules]
#
# Nothing in the unpacked copy is put right first: if a file may not run, that is what this is here to find.
set -euo pipefail
zip="${1:?Name the zip to check.}"; zip="${zip:A}"; rules="${2:-}"
want=$(cat "${0:A:h}/../VERSION")
place=$(mktemp -d "${TMPDIR:-/tmp}/lintel check नमूना.XXXXXX")
trap 'rm -rf "$place"' EXIT
fail() { echo "FAILED: $1" >&2; exit 1; }
say() { echo "  $1"; }

ditto -x -k "$zip" "$place/apps"
[[ "$(ls "$place/apps")" == "Lintel.app" ]] || fail "the zip should hold Lintel.app and nothing else"
app="$place/apps/Lintel.app"; tool="$app/Contents/Resources/lintel"; plist="$app/Contents/Info.plist"
key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }

[[ -x "$app/Contents/MacOS/$(key CFBundleExecutable)" ]] || fail "the app itself may not run"
[[ -x "$tool" ]] || fail "the command line tool may not run"
[[ "$(key CFBundleShortVersionString)" == "$want" ]] || fail "the app says it is version $(key CFBundleShortVersionString), not $want"
[[ "$("$tool" version | head -1)" == "Lintel $want" ]] || fail "the tool says it is $("$tool" version | head -1), not $want"
say "version $want, build $(key CFBundleVersion), $(key CFBundleIdentifier)"

codesign --verify --deep --strict "$app" || fail "the signature doesn't hold"
say "signature holds ($(codesign -dv "$app" 2>&1 | grep -E '^Signature' | tr -d '\n'))"
for f in "$app/Contents/MacOS/Lintel" "$tool"; do
  least=$(otool -l "$f" | awk '/minos/ {print $2; exit}')
  [[ "$least" == "$(key LSMinimumSystemVersion)" ]] || fail "${f:t} needs macOS $least, and the app says $(key LSMinimumSystemVersion)"
  say "${f:t}: $(lipo -archs "$f"), macOS $least or later"
  # Only what comes with every Mac.
  outside=$(otool -L "$f" | grep $'^\t' | awk '{print $1}' | grep -vE '^(/System/Library/|/usr/lib/)' || true)
  [[ -z "$outside" ]] || fail "${f:t} needs $outside"
done

res="$app/Contents/Resources/Lintel_LintelApp.bundle/Contents/Resources/Resources"
[[ -d "$res" ]] || res="$app/Contents/Resources/Lintel_LintelApp.bundle/Resources"
for f in "Sample flat.pdf" "Sample flat.dxf" "Sample flat, earlier issue.pdf" Fonts/OFL-Chakra-Petch.txt Fonts/OFL-IBM-Plex-Sans.txt Fonts/OFL-JetBrains-Mono.txt; do [[ -s "$res/$f" ]] || fail "$f is missing"; done
[[ -s "$app/Contents/Resources/Lintel.icns" ]] || fail "the icon is missing"

scoring=$("$tool" version | tail -1)
if [[ "$rules" == --rules ]]; then
  [[ "$scoring" == *"hand-written rules"* ]] || fail "this build should score by rules: $scoring"
  # The first tree of the fitted model, which a build without it can't contain.
  first=$(sed -n '/static let trees/{n;n;p;}' "${0:A:h}/../Sources/LintelCore/Detect/SwingModelData.swift" | xargs)
  for f in "$app/Contents/MacOS/Lintel" "$tool"; do ! strings - "$f" | grep -qF "$first" || fail "the research model is in ${f:t}"; done
  say "scores by rules, and the research model isn't in it"
else
  [[ "$scoring" == *"FloorPlanCAD"* ]] || fail "it doesn't say how it scores: $scoring"
  say "scores with the research model, and says so"
fi

# The sample, read from inside the app and from somewhere else, with no decisions of this person's mixed in.
before=$(find "$app" -type f -exec shasum {} + | sort | shasum)
mkdir "$place/work folder"; cd "$place/work folder"
cp "$res/Sample flat.pdf" "a plan.pdf"
for plan in "$res/Sample flat.pdf" "$res/Sample flat.dxf" "a plan.pdf"; do
  "$tool" read "$plan" --fresh --json > read.json
  python3 - "$rules" <<'PY' || fail "the sample was read wrongly"
import json, sys, collections
r = json.load(open('read.json')); s = r['sheets'][0]
doors = [d for d in s['doors'] if not d.get('leftOut')]
tags = collections.Counter(d.get('tag') for d in doors)
assert tags == {'D1': 1, 'D2': 4, 'D3': 2, 'D4': 1, 'SD1': 1, None: 1}, tags
assert s['scale']['isTrusted'] and sorted(d['width'] for d in doors) == [750, 750, 900, 900, 900, 900, 900, 1050, 1200, 2400], doors
hands = {(d.get('tag'), d.get('into')): d['hand'] for d in doors if d.get('hand')}
assert hands[('D1', 'Foyer')] == 'anticlockwise' and hands[('D3', 'Toilet 2')] == 'clockwise', hands
faults = ' '.join(i['title'] for i in r['toSettle'])
assert 'D5 has no door' in faults and 'D2 is drawn at a different size' in faults and not r['isFinal']['order'], faults
PY
done
say "reads the sample right, as PDF and DXF, from three places"

for kind in order:xlsx order:csv order:pdf cutting:pdf labels:pdf quotation:pdf; do
  code=0; "$tool" order "a plan.pdf" --fresh --as "${kind%%:*}" --out "out ${kind%%:*}.${kind##*:}" > /dev/null 2>&1 || code=$?
  [[ $code == 2 && -s "out ${kind%%:*}.${kind##*:}" ]] || fail "writing ${kind%%:*} as ${kind##*:} ended with $code"
done
unzip -tq "out order.xlsx" > /dev/null || fail "the workbook is damaged"
code=0; "$tool" order "a plan.pdf" --fresh --final --out never.xlsx > /dev/null 2>&1 || code=$?
[[ $code == 1 && ! -e never.xlsx ]] || fail "--final wrote an order that isn't ready"
say "writes an order, a cutting list, labels and a quotation, all marked as drafts"

[[ "$(find "$app" -type f -exec shasum {} + | sort | shasum)" == "$before" ]] || fail "running it changed the app"
# The app's own checks, without a window, in a home of its own.
mkdir "$place/home"
LINTEL_PART=work LINTEL_SNAPSHOTS="$place/home" perl -e 'alarm 90; exec { $ARGV[0] } @ARGV' "$app/Contents/MacOS/Lintel" > "$place/self.txt" 2>&1 || fail "the app's own checks didn't finish: $(tail -3 "$place/self.txt")"
grep -q "^done" "$place/self.txt" && ! grep -q FAILED "$place/self.txt" || fail "the app's own checks: $(tail -5 "$place/self.txt")"
say "$(grep -c 'all passed' "$place/self.txt") sets of the app's own checks pass"
echo "  ${zip:t} is good"
