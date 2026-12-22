# Design notes

## Geometry first, and a small model second

The obvious way to find doors is a neural network on pictures of plans. It was not used, for three reasons.

- **An order needs numbers.** A box around a door says roughly where it is. An arc gives the hinge, the leaf and the closing direction exactly.
- **People have to trust it.** "An 88° arc, a leaf of the same length, jambs on both sides" can be checked at a glance. A confidence score alone can't.
- **It runs anywhere.** The whole engine is Swift with no libraries, and reads a sheet in milliseconds.

Learning is used where rules turned out clumsy: deciding how much each clue is worth. 260 trees, each three questions deep, weigh fifteen measurements.

Two rules keep the trees honest:

- **Measurements are rounded before the model sees them.** An early version gave textbook doors only 74%. It had learned that a sweep of exactly 90.0000° came from files whose doors were often unlabelled. That is a fact about the dataset, not about doors.
- **Clues only push one way.** More leaf, more jamb or more wall can never lower a score. Agreement on held-back buildings went *up* when this was added, from 96.9% to 97.2%.

## Getting the arcs back

A swing is one arc in CAD. In a PDF it is one or two Bézier curves, or forty tiny lines, or nine dashes. `DrawingBuilder` rebuilds it by looking for runs that keep bending the same way and fitting a circle, then joining pieces of one circle. Everything after that can assume that a door has an arc.

## Which hand?

`Leaf` stores three points: hinge, latch and tip. The closing direction follows from the sign of one angle. "Left" and "right" exist only in `HandNaming`, where orders are printed. No other part of the program can get them the wrong way round.

Tests turn a doorway through ten angles, all four ways round, and mirror it with a negative scale and with DXF's flipped extrusion, which is how half the doors in real CAD files are drawn.

## Scale from dimensions

Every number on the sheet is divided by the length of the line it sits on. A stray pair votes at random; true dimensions all give one answer. The winning group must have at least three votes and give doors a sensible size. The unit is settled the same way, by trying millimetres, centimetres, metres and inches.

Plenty of Indian plans have few dimension lines but write a size such as 3700x2770 in the middle of each room. There, the nearest walls on all four sides are found, and a scale counts only if it explains the room's width and depth at once. It needs half the rooms and twice the votes of the next best answer, because a wrong scale that sounds sure is worse than none.

Sheets of a set are usually plotted alike. One that can only guess borrows the scale of one that knows, and says so.

On paper the answer is then snapped to a standard plot scale if one is within half a percent. If there is no other clue, the scale is guessed from the doors themselves, and the app says so in red.

## Pictures

Scans are traced into the same lines and arcs, so nothing downstream knows the difference, apart from slightly looser tolerances. Two things made it work:

- **Trying every line as a leaf.** Hatching chops a swing into pieces too short to fit a circle to. So each straight line is also treated as a possible leaf: does ink follow the circle its tip would sweep, with little ink just inside and outside it?
- **Mending arc ends.** Where an arc touches a wall, the ink runs on straight and the arc seems longer than it is. Ending it at the leaf fixed most misses.

Words come from Apple's on-device text recognition.

## Unsure is an answer

An order that is wrong costs more than one that is late. Finds below 75% are shown, listed first, and left out of the order until someone decides. When a tag has no door beside it, Lintel says so. On the scanned sample it misses the sliding door, and this check is what points it out.

## The cutting list

Cutting pieces from stock lengths with the least waste is a classic hard problem. Lintel fills one bar at a time with the best combination of what is left, found by dynamic programming, and tries six orders of work. Over 60 random orders the timber bought is within 10% of a floor that ignores saw cuts and bar lengths altogether, so the true gap is smaller. Tests check that every piece is cut exactly once.

## The app

The sheet is drawn to a picture on a background thread and only moved while panning. Doors are few, so they are drawn fresh each frame.

`LINTEL_SNAPSHOTS=<folder>` makes the app run without a window, work itself with real mouse and key events, report anything that didn't happen, and save pictures of each screen. The screenshots in the README come from it.

What you decide about a sheet is kept in `~/Library/Application Support/Lintel`, named by the file's fingerprint. The drawing itself is never changed.
