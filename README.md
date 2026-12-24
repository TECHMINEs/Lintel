<div align="center">

<a href="https://techmines.github.io/"><img src="docs/images/logo-lockup.svg" alt="Lintel by TECHMINES" height="84" /></a>

# Storey and Lintel

<img src="docs/images/storey-icon.png" alt="The icon of Storey: a small house of two floors, cut open, in the shape of an S" height="150" />

**Storey** opens the floor plan a client already has, changes it, shows a few real options, and hands over a drawing with quantities. It is an app for Mac and Windows, and one file that runs in any browser. It needs no network.

**Lintel** reads an architect's plan, finds every door, works out its size and which side it hinges, and writes the workshop's order. It is a Mac app.

[![Lintel CI](https://github.com/TECHMINEs/Lintel/actions/workflows/ci.yml/badge.svg)](https://github.com/TECHMINEs/Lintel/actions/workflows/ci.yml)
![TypeScript](https://img.shields.io/badge/TypeScript-7-3178C6?logo=typescript&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Network](https://img.shields.io/badge/network-none-1c604b)

</div>

![Three layouts from one brief, side by side in Storey, each with what it is good at and what it gives up](docs/images/storey-options.png)

# Storey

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

The quickest way is a browser: download [Storey.html](Sources/StoreyApp/Storey.html) and open it. That one file is the whole planner. It can be copied to any other computer, and it asks for nothing.

**On a Mac** with macOS 15 and Xcode, this builds Storey.app into `dist/` and checks it:

```bash
Scripts/storey.sh
```

**For Windows** 10 or 11, this makes an installer in `windows/out/`. It needs [Node](https://nodejs.org) 24 and can be made on a Mac, too:

```bash
cd windows && npm install && npm run pack
```

Both apps show the same page. What they add is a place in the Dock or the Start menu, projects that open with a double-click, and Save that writes into the same file. Neither is signed with a paid certificate, so Windows and macOS warn once before the first start.

To change the page itself:

```bash
cd planner && npm install && npm run build
```

The engine has its own tests, which need no browser. One of them changes plans at random and checks after every step that each opening stands in its wall and every space is a room.

```bash
cd planner && npm run check && npm test
```

## Limits

Nobody has used Storey on a real job yet. It was tried on plans that were made up for the purpose, and real ones will be harder. It knows one floor at a time, and no round walls. The sizes that guide it are planning habits and assumptions, **not a building code, and nothing it says is an approval**.

[docs/STOREY.md](docs/STOREY.md) lists what works, what doesn't, what was measured, and where every size comes from.

---

# Lintel, the door list

![A floor plan open in Lintel, with every door marked in red](docs/images/plan.png)

## The problem

A door maker gets a floor plan and has to turn it into an order: how many doors, what size, and which way each one hangs. Someone counts them by eye, sheet by sheet. A missed door holds up a site. A door hinged on the wrong side has to be made again, and it is an easy mistake, because "left hand" means opposite things in different countries. India's own standard, IS 4043, avoids the words for that reason.

Software for this exists, but it is sold by subscription to large contractors, and I found none that publishes how often it is right about doors.

## What Lintel does

| | |
|---|---|
| **Finds the doors** | Single, double, unequal pairs, sliding. It spots lift doors too, and keeps them off the order. |
| **Gets the hand right** | Stores the closing direction (IS 4043 / ISO 5226) and prints it as IS, DIN or US, with a sentence a carpenter can check at the opening. |
| **Works out the scale itself** | Every written dimension votes with the line it measures. If they agree, that is the scale. |
| **Checks the sheet against itself** | A tag drawn at two sizes, a tag with no door beside it, a count that differs from the schedule, two doors that hit each other. |
| **Says when it isn't sure** | Doubtful finds stay off the order until you accept or reject them. |
| **Writes the order** | Excel, printable PDF, CSV, a marked-up plan and a label for every door. |
| **Plans the work** | A cutting list for the frames that wastes as little timber as it can, and a count of locks, hinges and bolts chosen by room. |
| **Prices it** | A quotation at your own rates, with GST and the amount in words. |
| **Handles whole sets** | One order across every sheet. A sheet with no dimensions borrows its scale from one that has them. |
| **Compares two issues** | Lists every door added, removed, resized, moved or hung the other way since the last issue. |
| **Reads scans and photos** | Pictures are traced back into lines and arcs, then read by the same engine. |

Everything happens on the Mac. No drawing is uploaded anywhere.

| The order and the cutting list | What changed between two issues |
|---|---|
| ![The order page](docs/images/order.png) | ![The compare page](docs/images/compare.png) |

The quotation, and labels to stick on the doors:

![A quotation and a page of door labels](docs/images/papers.png)

A phone photo of the same plan, shadowed and slightly tilted:

![A photographed plan with its doors found](docs/images/photo.png)

## How often it is right

First, one real sheet: on the ground floor of a 1981 housing scheme published by the Delhi Development Authority, Lintel finds all 32 doors and pairs every tag with its door.

Measured on 3,463 professional drawings from [FloorPlanCAD](https://floorplancad.github.io/), from buildings that were never used while building or tuning Lintel.

| On unseen buildings | Precision | Recall | F1 |
|---|---|---|---|
| Single doors | 87.3% | 92.1% | **89.6%** |
| Double doors | 88.4% | 84.4% | 86.4% |
| Sliding and lift doors | 79.6% | 74.3% | 76.9% |
| Any door | 87.2% | 87.8% | 87.5% |

- **Widths:** 1,870 of those doors have the architect's size code beside them. Lintel never uses it. The median difference is **0 mm**; 72% are within 10 mm and 89% within 50 mm.
- **Hinge side:** 59 of 60 randomly chosen single doors were right when checked by eye. The other was cut off by the edge of its drawing.
- **"Wrong" finds:** of 96 chosen at random, 33 were not doors. The rest were real doors that the dataset left unlabelled or outlined differently, so real precision is nearer 95%.
- **From pictures:** 82.5% F1 at 200 pixels to a metre, 76.1% at 120.

The graph network published with the dataset scores 86.9% on single doors by the same rule, and newer deep networks score higher than Lintel does overall. What Lintel offers instead is a reason for every answer, millisecond speed and no GPU. [docs/BENCHMARK.md](docs/BENCHMARK.md) has the method, the mistakes and how to repeat it.

## Run it

You need a Mac with macOS 15 or later and Xcode 16 or later. There is nothing else to install.

```bash
Scripts/bundle.sh
```

```bash
open dist/Lintel.app
```

Choose **Try the sample flat**. It is a three-bedroom plan with five mistakes planted in it.

There is a command-line version too:

```bash
swift run -c release lintel read "Sources/Resources/Sample flat.pdf"
```

```bash
swift run -c release lintel order "Sources/Resources/Sample flat.pdf" --out order.xlsx
```

Run the tests:

```bash
swift test -c release -Xswiftc -enable-testing --skip 'ScanTests|TiltedPhotoTests|PictureTests'
```

The rest read pictures with Apple's text recognition, which can wait for itself for ever when many ask at once. They run one after another:

```bash
swift test -c release -Xswiftc -enable-testing --no-parallel --filter 'ScanTests|TiltedPhotoTests|PictureTests'
```

### Keys

| Key | Does |
|---|---|
| <kbd>Tab</kbd>, arrows | Next or previous door |
| <kbd>A</kbd> / <kbd>X</kbd> | Accept the door / it isn't a door |
| <kbd>Return</kbd> / <kbd>F</kbd> | Zoom to the door / fit the sheet |
| <kbd>N</kbd> / <kbd>M</kbd> | Add a door / measure to set the scale |
| <kbd>P</kbd> | White or dark sheet |

## How it works

```mermaid
flowchart LR
    PDF["PDF<br/>drawing commands"] --> B
    DXF["DXF<br/>blocks, bulges, mirrors"] --> B
    SVG --> B
    IMG["Scan or photo<br/>threshold, thin, trace"] --> D
    B["Rebuild arcs<br/>from Béziers and tiny lines"] --> D["Drawing<br/>lines, arcs, words"]
    D --> S["Scale<br/>dimensions vote"]
    D --> F["Swings<br/>arc + leaf + jambs"]
    S --> F
    F --> M["Score<br/>15 measurements, boosted trees"]
    M --> P["Doors<br/>pairs, sliders, hand, opening"]
    D --> T["Tags, rooms, schedule"]
    P --> C["Checks"]
    T --> C
    C --> O["Order, cutting list,<br/>labels, comparison"]
```

A door swing is an arc about a hinge, with a leaf along one end and a gap in the wall along the other. Lintel takes every arc that could be one and measures fifteen things around it: how much of the leaf is drawn, whether something solid meets each jamb, whether the wall carries on beyond. A small set of decision trees turns those into a probability. They were fitted on 2,039 drawings, and they are constrained so that more evidence for a door can never lower its score. The app shows the evidence behind each find.

[docs/DESIGN.md](docs/DESIGN.md) explains the choices and what was tried first.

## Limits

- It reads plans, not elevations, so heights come from the door schedule or from you.
- Doors drawn as a bare line with no arc are missed. Some toilet cubicles are drawn this way.
- DWG is a closed format. Save as DXF, or plot to PDF.
- Pictures need about 100 pixels to a metre. Sliding doors are often too fine to survive a scan.
- Frame sections, gaps and room limits are starting values to be changed to your own. They are not taken from a building code.
- The scoring model was fitted on FloorPlanCAD labels, which are licensed for non-commercial use (CC BY-NC 4.0). Fit it again on your own drawings before selling anything built on it; `lintel train` does that.
- Check sizes on site before cutting.

## Layout

```text
planner/                 Storey, the planner itself
├── engine/              plans, briefs, layouts, checks, sheets, the finder of walls; no page code
├── app/                 the page
└── tests/               of the engine
windows/                 Storey for Windows, a window around the page (Electron)
Sources/
├── StoreyApp/           Storey for the Mac, the same in SwiftUI and WebKit
├── StoreyCore/          what the page may ask of the app
├── LintelCore/          the engine, with no interface code
│   ├── Geometry/        points, arcs, circle fitting, spatial index
│   ├── Import/          PDF, DXF, SVG and picture readers; arc rebuilding
│   ├── Detect/          swings, sliders, the scoring model
│   ├── Takeoff/         scale, tags, rooms, checks, order, cutting list, comparison
│   └── Export/          Excel, PDF, CSV, labels
├── LintelApp/           Lintel's Mac app (SwiftUI and AppKit)
└── lintel/              the command line, and the benchmark
Tests/                   247 tests of the Swift code
Scripts/                 app bundles, icons, sample drawing
```

The sample flat is an original drawing made by `Scripts/make_sample.py`. Fonts are Chakra Petch, IBM Plex Sans and JetBrains Mono under the SIL Open Font License. Storey reads PDF files with [PDF.js](https://github.com/mozilla/pdf.js) by Mozilla, under the [Apache License 2.0](docs/licences/pdfjs.txt).

---

<div align="center">Created by <a href="https://www.linkedin.com/in/pranavjangid">Pranav Jangid</a> | <a href="https://techmines.github.io/">TECHMINES</a></div>
