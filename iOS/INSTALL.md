# Lintel for iPhone and iPad

Needs a Mac with Xcode 26 or later. The app runs on iOS and iPadOS 17 and later. It has no accounts, keys or downloads, and nothing to install besides Xcode.

## Run it in the simulator

1. Open `iOS/Lintel.xcodeproj`.
2. Pick an iPhone or iPad beside the scheme at the top. If the list is empty, Xcode offers to fetch a simulator (about 9 GB).
3. Press Command-R, then tap **Sample** on the first screen.

## Put it on your own iPhone or iPad

1. In Xcode, choose Settings, then Accounts, and add your Apple ID. A free one works.
2. Click the blue Lintel project, then the Lintel target, then Signing & Capabilities. Choose your name as the team. If Xcode says the identifier is taken, add your initials to the end of `io.github.techmines.lintel.ios`.
3. Connect the device, allow it, and turn on Developer Mode when it asks (Settings, Privacy & Security).
4. Pick the device beside the scheme and press Command-R. The first time, trust yourself on the device under Settings, General, VPN & Device Management.

With a free Apple ID the app stops opening after seven days. Run it from Xcode again and it carries on, with your plans still there.

## Check it

    xcodebuild test -project iOS/Lintel.xcodeproj -scheme Lintel -destination 'platform=macOS,variant=Mac Catalyst' -only-testing:LintelTests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual

runs the app's own tests on the Mac without a simulator, and `swift test` runs those of the engine that finds and counts the doors.

## Where things are

| What | Where |
|---|---|
| Screens for iPhone and iPad | `iOS/Lintel` |
| Projects, sheets, saving, exports and the plan canvas, shared with the Mac app | `Sources/LintelShared` |
| Reading, finding, counting and writing | `Sources/LintelCore` |
| Typefaces and sample plans | `Sources/Resources` |
| Colours and type | `iOS/Lintel/Look.swift` |
| Parts that can be switched off | `Feature` in `iOS/Lintel/Look.swift`, and in the app under Settings |

Plans are kept in Lintel's folder in the Files app. The work on them is in the app's own storage and leaves with the app, so save a copy of anything that matters first.

## Before using it for business

The scoring model that comes with it was fitted on drawings whose labels may not be used commercially. Start Xcode with `LINTEL_RULES_ONLY=1` in the environment (`LINTEL_RULES_ONLY=1 open iOS/Lintel.xcodeproj`) to build without it. `docs/MODEL.md` explains the difference.
