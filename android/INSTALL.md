# Lintel for Android

Works on Android 8.0 (API 26) and later, on phones and tablets. It asks for no permission, not even the internet, so nothing leaves the phone unless you share it.

## Put it on a phone

1. Copy `Lintel.apk` to the phone, by cable or by sending it to yourself.
2. Tap it. Android asks whether the app you opened it from may install apps. Allow it, then go back.
3. Open Lintel and press **Sample** to try it.

Android may say that the maker is unknown. That is true: this is a test version, signed with a key made on the computer that built it, and not one for the Play Store. To replace it with a copy built elsewhere, remove the old one first. Removing it also removes the plans kept in it.

## What it does

Opens a PDF, PNG or JPEG floor plan, or a photo of one, or starts from a list of sizes that you type or paste. On a drawing it finds single, double, unequal and sliding doors and which way they hang. In a list it reads feet and inches or millimetres, asks when a line can mean two things, and draws every door the way it understood it. You set the scale by measuring something you know, check the doors side by side, correct what is wrong and measure on site. It writes the door order, a quotation with GST, a cutting list and plain rows for a spreadsheet, and marks each as a draft until what it depends on is settled.

## What it can't do yet

- It doesn't read door marks, written sizes or the door schedule, so you type the marks. The iPhone and Mac apps read them.
- It doesn't open DXF or SVG files. Save them as PDF first.
- One sheet makes one plan. A set of floors is several plans, and two issues of a drawing can't be compared. The iPhone and Mac apps do both.
- Drawings are read at up to 6000 pixels on the long side. For an A0 sheet at 1:100, save the part you need as a file of its own.
- The PDFs it writes show Latin letters only. It says so when a name has others, and the plain rows keep them.

## What has been tested, and what hasn't

Tested on a computer: the engine, against the same made-up drawings as the iPhone app; every screen, by simulated touch; and the finished app on Android 16's own framework, with Robolectric. **Not tested: any real phone, any emulator, the camera, printing, and Android's PDF reader.** Try those first.

## Build it

With nothing but Java 21, in the `android` folder:

    ./gradlew :apk:apk

makes `apk/build/Lintel.apk` and checks its signature. It uses parts that are published as open source and doesn't need the Android SDK. The first run downloads about 1 GB into `~/.gradle`.

With Android Studio, open the `android` folder, accept the SDK licence when it asks, choose the `app` module and press Run. That way hasn't been tried, because the licence is yours to accept.

    ./gradlew :core:test :desk:test :apk:test

runs every test, and `./gradlew :desk:shots -Pfolder=shots` draws every screen into a folder.

## Where things are

| What | Where |
|---|---|
| Reading, finding, counting and writing | `core` |
| The screens, in Compose | `ui` |
| Files, camera, sharing, printing | `app` |
| The build without the Android SDK, and the tests on Android's framework | `apk` |
| The screens drawn and touched on a computer | `desk` |
| Colours and type | `ui/src/main/kotlin/lintel/ui/Look.kt` |

To see how well the engine finds doors, `python3 Scripts/exam.py` explains itself at the top of the file.
