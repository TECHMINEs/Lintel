# Storey on an iPad, an iPhone and Android

It is the same planner as on a computer, made for fingers and the pencil. **Everything works without the internet, from the first start on.** There is no account, and nothing is sent anywhere unless somebody shares it.

## What is different from a computer

- **Projects** are kept on the device and save themselves after every change. The button **Projects** shows all of them with a small picture. A deleted one can be brought back at once, and stays for 30 days.
- **Share** passes on a drawing sheet as a PDF, one file for the client, or the project itself, by AirDrop, WhatsApp, mail or whatever the device has.
- **Fingers:** a tap chooses, one finger moves things or the sheet, two fingers make it larger or smaller. While drawing, a point counts where the finger lifts, so slide until it sits right.
- **Walls by their length:** tap where the wall begins, type feet and inches, and press one of the four arrows. The next wall goes on from there.
- **Pencil:** once a pencil has drawn, it draws and a finger only moves the sheet. A double tap on the pencil changes between drawing and choosing.
- **Photo of a plan:** Trace, then take a photo or choose one.
- A project from a computer opens on the device and the other way round: they are the same `.storey` files. On an iPad and iPhone they also lie in the Files app under On My iPad, Storey.

## Onto an iPad or iPhone

It needs iPadOS or iOS 17 or later, a Mac with Xcode, and a cable.

1. In Xcode, open Settings, then Accounts, and add your Apple ID. You do this once, and type the password yourself.
2. Connect the iPad by cable, unlock it, and press Trust.
3. On the iPad: Settings, Privacy & Security, Developer Mode, on. It starts anew.
4. Run this. It says step by step what is still missing, or puts the app on the iPad:

```bash
ios/to-ipad.sh
```

5. The first time, on the iPad: Settings, General, VPN & Device Management, your Apple ID, Trust.

**How long it runs:** with an Apple ID that costs nothing, seven days. Then the same command makes it run again, and the projects stay. With an Apple developer account (99 US dollars a year) it runs for a year, and can also be given out through TestFlight without a cable. Before the seven days are over, share the projects that matter.

## Onto Android

It needs Android 8 or later. Send `Storey-Android.zip` to the phone or download it there, open it, tap `Storey.apk`, and allow the installation. The zip has these steps in it as well. A newer version goes over the old one and keeps the projects.

## What was tried

The page was used with fingers and pencil in the sizes of iPad, iPhone and Android, by a program. The app for iPad and iPhone went through a whole job by itself on a simulated iPad and iPhone with iOS 27.3, from a brief to a shared PDF, and everything was still there after a new start. The Android app is tried on Android 16's own framework. **No person has used it on a real device yet.**
