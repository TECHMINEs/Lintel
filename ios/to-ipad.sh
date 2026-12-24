#!/bin/zsh
# Puts Storey on the iPhone or iPad that is connected to this Mac by cable, to try it.
#
#   ios/to-ipad.sh            says what is still missing, step by step, or does it
#   ios/to-ipad.sh --check    only looks
#
# It signs with the Apple ID that somebody has added in Xcode. With an Apple ID that costs nothing the app runs for seven days, then this is done again.
# With the developer account of a company it runs for a year. No password is asked for here, and none is kept.
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}; cd "${0:A:h}/.." || exit 1
say() { print -r -- "$1" }; stop() { print -r -- "STILL MISSING: $1"; exit 1 }
[[ -d $DEVELOPER_DIR ]] || stop "Xcode, from the App Store."
made=$(mktemp -d); trap 'rm -rf "$made"' EXIT

# The device. Only one that is there by cable counts, so that the app never lands on somebody else's.
xcrun devicectl list devices --timeout 15 --json-output $made/devices.json > /dev/null 2>&1
found=$(python3 -I - $made/devices.json <<'Q'
import json, sys
try: all = json.load(open(sys.argv[1]))['result']['devices']
except Exception: all = []
for d in all:
    c, h, p = d.get('connectionProperties', {}), d.get('hardwareProperties', {}), d.get('deviceProperties', {})
    if h.get('platform') == 'iOS' and h.get('reality', 'physical') == 'physical' and c.get('transportType') == 'wired': print('\t'.join([h.get('udid', ''), h.get('marketingName') or h.get('productType', '?'), p.get('osVersionNumber', '?'), c.get('pairingState', '?'), p.get('developerModeStatus', '?'), p.get('name', '?')]))
Q
)
[[ -n $found ]] || stop "the iPad. Connect it with the cable, unlock it, and press “Trust” on it. If nothing happens, try another cable: some only charge."
(( $(print -r -- "$found" | wc -l) == 1 )) || stop "a choice. More than one device is connected. Leave only the one that should get the app."
IFS=$'\t' read -r id model version paired mode name <<< "$found"
say "Device: $name, $model, version $version"
[[ $paired == paired ]] || stop "the device’s trust. Unlock it, press “Trust” and type its passcode."
(( ${version%%.*} >= 17 )) || stop "a newer version of iOS or iPadOS on it. The app needs 17 or later."
# The list doesn't always say it. A question to the device itself does.
[[ $mode == '?' ]] && xcrun devicectl device info details --device "$id" --timeout 20 2>&1 | grep -q "Developer Mode is turned off" && mode=disabled
lacking=()
[[ $mode == enabled || $mode == '?' ]] || lacking+=("Developer Mode on the device: Settings › Privacy & Security › Developer Mode, at the very bottom. It starts anew, and asks once more afterwards.")

# Who signs. Xcode keeps the teams of every Apple ID that was added to it.
teams=$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -I -c "
import plistlib, sys
try: d = plistlib.loads(sys.stdin.buffer.read())
except Exception: d = {}
seen = {}
for l in (d.get('IDEProvisioningTeamByIdentifier') or d.get('IDEProvisioningTeams') or {}).values():
    for t in l: seen[t.get('teamID')] = (0 if t.get('isFreeProvisioningTeam') else 1, t.get('teamName', ''))
for k, (paid, n) in sorted(seen.items(), key=lambda x: -x[1][0]): print(k, 'paid' if paid else 'free', n, sep='\t')")
[[ -n $teams ]] || lacking+=("your Apple ID in Xcode: Xcode › Settings › Accounts › + › Apple Account. You type the password yourself.")
if (( $#lacking )); then for l in $lacking; do say "STILL MISSING: $l"; done; exit 1; fi
team=${STOREY_TEAM:-${teams%%$'\t'*}}; line=$(print -r -- "$teams" | grep "^$team"); kind=$(print -r -- "$line" | cut -f2)
say "Signed by: $(print -r -- "$line" | cut -f3) ($([[ $kind == paid ]] && print 'a developer account, for a year' || print 'an Apple ID without cost, for seven days'))"
[[ $1 == --check ]] && { say "Everything is there."; exit 0 }

say "Building the app…"
xcodebuild -project ios/Storey.xcodeproj -scheme Storey -configuration Release -destination "id=$id" -derivedDataPath $made/built -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM=$team CODE_SIGN_STYLE=Automatic COMPILER_INDEX_STORE_ENABLE=NO build > $made/log 2>&1 || { grep -E "error:" $made/log | sort -u | head -8; stop "what Xcode says above." }
say "Putting it on the device…"
xcrun devicectl device install app --device "$id" $made/built/Build/Products/Release-iphoneos/Storey.app > $made/log 2>&1 || { tail -6 $made/log; stop "what is said above." }
say "Storey is on $name. It works without a network."
xcrun devicectl device process launch --terminate-existing --device "$id" io.github.techmines.storey > $made/log 2>&1 && say "It is open now." || say "The first time, the device has to believe the signature: Settings › General › VPN & Device Management › your Apple ID › Trust. Then open Storey."
