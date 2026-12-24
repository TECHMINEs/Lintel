<div align="center">

<a href="https://techmines.github.io/"><img src="docs/images/storey-icon.png" alt="The icon of Storey: a small house of two floors, cut open, in the shape of an S" height="150" /></a>

# Storey

**Opens the floor plan a client already has, changes it, shows a few real options, and hands over a drawing with quantities. For iPad, iPhone, Android, Mac and Windows, and as one file that runs in any browser. Nothing needs a network.**

[![Storey CI](https://github.com/TECHMINEs/Storey/actions/workflows/ci.yml/badge.svg)](https://github.com/TECHMINEs/Storey/actions/workflows/ci.yml)
![TypeScript](https://img.shields.io/badge/TypeScript-7-3178C6?logo=typescript&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Electron](https://img.shields.io/badge/Electron-45-47848F?logo=electron&logoColor=white)
![Android](https://img.shields.io/badge/Android-8%2B-3DDC84?logo=android&logoColor=white)
![iPadOS](https://img.shields.io/badge/iPadOS-17%2B-000000?logo=apple&logoColor=white)
![Network](https://img.shields.io/badge/network-none-1c604b)

</div>

![Three layouts from one brief, side by side, each with what it is good at and what it gives up](docs/images/storey-options.png)

## The problem

A designer rarely starts from an empty sheet. There is a builder's PDF, an old CAD file or a photo of a paper plan, and a client who wants to see what could be done with it. Drawing the flat again takes an evening before the first idea is on paper. The tools that make pretty pictures quickly stop short of a drawing that a contractor can work from.

## What it does

| | |
|---|---|
| **Starts from what exists** | A PDF, a photo or a DXF goes under the drawing. The scale comes from the sheet, or from two clicks and a length. A photo is straightened by its four corners. |
| **Finds the walls** | Walls, doors, windows and the names of rooms are suggested from the drawing. Nothing counts until you take it over, and a wrong wall goes with one click. |
| **Reads a brief** | “3 BHK, master bedroom with attached bathroom and balcony, pooja, staircase” gives three plans that differ in their arrangement, and not mirror images of one. |
| **Never leaves anything out in silence** | What it didn't understand and what didn't fit is named, with the reason. |
| **Edits real walls** | Move a wall and the rooms on both sides follow. Type a size for a room, a wall or a door, and it says what it measures. Any outline, any angle. |
| **Furnishes and checks** | Doors stay free, and there is a way through. What is in the way is shown at its place, often with a button that puts it right. |
| **Draws the electrical points** | Lights, fans, switchboards and sockets go in room by room or all at once, by the furniture that stands there. They get a sheet of their own that explains and counts every sign. |
| **Hands over** | A sheet at a true 1:50 or 1:100 with title block, measures and a list of doors and windows. What is pulled down and what is new. Quantities for Excel, DXF for CAD. |
| **Shows it to the client** | A model to turn round or to stand in, and one file for the client that shows everything and changes nothing. |

| The plan | The model |
|---|---|
| ![A furnished plan with the living room chosen](docs/images/storey-plan.png) | ![The same plan as a model with cut walls](docs/images/storey-3d.png) |

The sheet for a renovation. Grey stays, black is new, and red is pulled down:

![A drawing sheet at 1:50 that shows what is pulled down and what is new](docs/images/storey-sheet.png)

The sheet for the electrician. The points were put in with one click, as a first arrangement to change:

![A drawing sheet with lights, fans, switches and sockets, and a list of what each sign means and how many there are](docs/images/storey-electrical.png)

## Try it

The quickest way is a browser: download [Storey.html](Storey.html) and open it. That one file is the whole planner. It can be copied to any other computer, and it asks for nothing.

**On a Mac** with macOS 15 and Xcode, this builds Storey.app into `dist/`. Before it accepts the app, it lets it go through the whole path from a brief to a saved file:

```bash
mac/build.sh
```

**For Windows** 10 or 11, this makes an installer in `windows/out/`. It needs [Node](https://nodejs.org) 24 or later, and can be made on a Mac, too:

```bash
cd windows && npm install && npm run pack
```

Both apps show the same page. What they add is a place in the Dock or the Start menu, projects that open with a double-click, and Save that writes into the same file. Neither is signed with a paid certificate, so Windows and macOS warn before the first start.

**On an iPad or iPhone**, this puts it there by cable, and says what is still missing:

```bash
ios/to-ipad.sh
```

**For Android**, this makes `Storey.apk` and a zip to download onto the phone. It needs only Java, not Android Studio:

```bash
android/build.sh
```

[docs/DEVICES.md](docs/DEVICES.md) explains both, and what is different when you work with fingers or a pencil.

## Work on it

```bash
cd planner && npm install && npm run build
```

This writes `Storey.html` anew. The engine has its own tests, which need no browser. One of them changes plans at random and checks after every step that each opening stands in its wall and every space is a room.

```bash
cd planner && npm run check && npm test
```

```text
Storey.html      the planner, built into one file
planner/         what it is made of
├── engine/      plans, briefs, layouts, checks, sheets, the finder of walls; no page code
├── app/         the page
└── tests/       of the engine
mac/             the Mac app, SwiftUI and WebKit around the page
windows/         the Windows app, Electron around the page
ios/             the app for iPad and iPhone; it shares its library of projects with mac/
android/         the Android app, in plain Java
icon/            the icon: a small path tracer and what cuts its picture to size
docs/            what works, what doesn't, and where every size comes from
```

## Limits

Nobody has used Storey on a real job yet. It was tried on plans that were made up for the purpose, and real ones will be harder. It knows one floor at a time, and no round walls. The sizes that guide it are planning habits and assumptions, **not a building code, and nothing it says is an approval**.

[docs/STOREY.md](docs/STOREY.md) lists what works, what doesn't, what was measured, and where every size comes from.

Storey reads PDF files with [PDF.js](https://github.com/mozilla/pdf.js) by Mozilla, under the [Apache License 2.0](docs/licences/pdfjs.txt).

---

<div align="center">Created by <a href="https://www.linkedin.com/in/pranavjangid">Pranav Jangid</a> | <a href="https://techmines.github.io/">TECHMINES</a></div>
