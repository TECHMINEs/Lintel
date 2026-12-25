# Storey: what works, what doesn't yet, and where its numbers come from

Storey plans rooms and floors. It opens the plan that a client already has, changes it, shows a few real options, and hands over a drawing with quantities. It is one page, and there are several ways to it: Storey.app on a Mac, Storey for Windows, the apps for iPad, iPhone and Android ([DEVICES.md](DEVICES.md)), and the file `Storey.html`, which opens in Chrome, Edge, Safari or Firefox on any computer, without an installation. None of them needs a network. Projects end in `.storey`.

State: 25 December 2026, version 0.3.0. **Nobody has used it on a real job yet.** Everything below was tried with made-up plans.

## What works

| | |
|---|---|
| Start from a plan | PDF, photograph or DXF under the drawing. The scale comes from the words on the sheet, or from two clicks and a length. A photograph is straightened by its four corners. |
| Find the walls | Walls, doors, windows and the names of rooms are suggested from the drawing. Nothing counts until a person takes it over, and a wrong wall goes with one click. |
| Draw | Walls with typed lengths and snapping, any angle, any outline. Moving a wall moves the rooms on both sides. Every room, wall and opening takes a typed size, and it says whether that is between faces or from middle to middle. |
| Layouts from a brief | “3 BHK, master bedroom with attached bathroom and balcony, common bathroom, pooja, staircase” gives three plans that differ in their arrangement. Each says what it is good at and what it gives up. What isn't understood or doesn't fit is named. Locked rooms stay. |
| Furniture | 50 pieces and your own from DXF. Whole rooms are furnished in one step, with doors free and a way through. |
| Electrical points | Lights, fans, switchboards, sockets, points for air conditioners, water heaters, TV and data. “Usual points” puts a first arrangement into a room or into all of them, by the furniture that stands there. Each light is joined to the switchboard of its room. They have a sheet of their own with the meaning and the number of every sign, a page in the Excel file and a layer in the DXF. |
| Checks | What is in the way is shown at its place, often with a button that puts it right. |
| Handover | A sheet at a true 1:20 to 1:500 on A4, A3 or A2 with title block, measures, your own lines of measure, north, marks and a list of doors and windows. Against an earlier plan it shows what is pulled down and what is new. Up to three options on one sheet for the client. Quantities for Excel. DXF, SVG, PNG and GLB. |
| Showing it | Options side by side, a model to turn round or stand in, saved views, and one file for the client that shows everything and changes nothing. Electrical points are hidden there until the client asks for them. |
| Tablet and phone | Everything above with fingers or a pencil, without a network, and with a library of projects that saves by itself. On site also for measuring and for notes at their place. See [DEVICES.md](DEVICES.md). |

Everything can be taken back. Work is kept on the computer after every change. In a browser it is lost when somebody clears the browser or uses a private window, so save a file as well.

## What was measured

Walls were looked for in 15 generated plans (homes, an office, a clinic), each drawn in six ways as a CAD program would: different pens or one, filled walls or only lines, with and without furniture, at a slant.

| Drawing | Walls found | Right among them | Doors and windows found |
|---|---|---|---|
| Lines from a CAD program | 98 to 100 % | 99 to 100 % | 97 to 99 % |
| The same as a coarse scan | 78 to 100 % | 93 to 100 % | 60 to 100 % |

These plans were drawn by this program, so real ones will do worse. How much worse isn't known. The photographs were simulated: tilted, shadowed, blurred and noisy, but never taken with a phone.

The five test jobs, each from start to handover: a 2 BHK flat from a builder's PDF with options and sheets, a photograph traced with one wall moved, an L-shaped house with a staircase, an office for twelve, and one bedroom with quantities and a picture. All five go through without a dead end.

A hotel floor with 168 rooms and 1,008 pieces of furniture draws in about 0.05 seconds.

## What doesn't work yet

- One floor at a time. Floors above each other can be kept as separate plans, but stairs and ducts aren't lined up between them.
- Round walls. Walls are straight, though at any angle.
- Layouts are found only in outlines with right angles, for up to 22 rooms.
- A scan gives walls, but no names of rooms. The way a door opens isn't read from a scan either.
- DWG can't be read. Save as DXF.
- No sections, elevations or plumbing drawings. The electrical sheet shows where the points go, not circuits, cables or loads.
- No prices, on purpose.
- Never tried: a real builder’s PDF, a photograph from a real phone, a real printer with a scale ruler, and Firefox. The Windows app is checked by a program on a real Windows machine at every change, but no person has used it there yet.

## Where the sizes come from

They guide the layouts and the checks. **They are not the building code, and nothing here is an approval.** Local bye-laws differ, and an architect has to check every plan.

| Size | Value | Source |
|---|---|---|
| Smallest living room or bedroom | 9.5 m², 2.4 m wide | Widely quoted from the National Building Code of India 2016. The code itself wasn't read, only [a table that cites it](https://www.infralens.in/thumbrules?cat=rooms), which allows 7.5 m² for further rooms |
| Smallest kitchen | 5.0 m², 1.8 m wide | The area as above, the width as quoted from state bye-laws |
| Smallest bathroom with toilet | 2.8 m², 1.2 m wide | As above |
| Smallest toilet alone | 1.1 m², 0.9 m wide | As above. Some state bye-laws ask for 1.2 m² |
| Way from sink to hob to fridge and back | up to 7.9 m (26 ft) | Kitchen Planning Guidelines of the [NKBA](https://kb.nkba.org/uploads/2022/05/Kitchen-Planning-Guidelines.pdf), as quoted in search results |
| In front of a toilet | 55 cm | Between the 21 in of American codes and the 30 in that the NKBA recommends, [as reported here](https://www.bobvila.com/articles/15445-the-basics-of-bathroom-design) |
| In front of a counter | 90 cm | Assumption. The NKBA asks for 42 in (107 cm) for one cook |
| Beside a bed, and to walk through a room | 60 cm (24 in) | Common advice in [guides on furniture](https://www.homesandgardens.com/interior-design/bedrooms/an-expert-guide-to-bedroom-clearances-measurements-and-spacing). 75 to 90 cm is better |
| In front of a wardrobe | 70 cm | Common advice is 70 to 90 cm |
| Round a dining table | the chairs, and 30 cm | Assumption. Common advice is 90 cm from the edge of the table |
| Everything else, such as shops, clinics, pooja, lifts and the usual size of rooms | | Assumptions, to be changed by the firm |

## How it is made

`planner/engine` is plain TypeScript without any page code: the wall graph (`plan.ts`, `edit.ts`), reading a brief (`brief.ts`), layouts (`layout.ts`, `design.ts`), furniture (`furnish.ts`), checks, quantities, the sheet and its PDF, and the finder of walls (`find.ts`). `planner/app` is the page. Doors that are read out of a drawing come from plain rules of geometry, not from a trained model.

```bash
cd planner && npm install && npm run build
```

```bash
cd planner && npm run check && npm test
```

PDF files are read with [PDF.js](https://github.com/mozilla/pdf.js) by Mozilla and contributors, under the Apache License 2.0, a copy of which lies in `docs/licences/pdfjs.txt`.
