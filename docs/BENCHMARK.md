# How accurate is Lintel?

## The drawings

[FloorPlanCAD](https://floorplancad.github.io/) (Fan et al., ICCV 2021) is a set of real CAD drawings of homes and commercial buildings, cut into squares, with every line labelled by hand. Lintel is measured on the dataset's official test part: 5,502 drawings from 1,125 projects.

The labels are licensed CC BY-NC 4.0 and the authors don't own the drawings, so none of it is in this repository. It was used only to measure and to fit the scoring model.

**The split.** Drawings are divided by project, so no building is on both sides.

- *Tuning part:* 2,039 drawings. Everything was developed, fitted and debugged on these.
- *Unseen part:* 3,463 drawings. The results below come from these.

The split differs from the dataset's own train/test split, so comparisons with published results are close but not exact.

**No hints.** The files contain layer names such as `DOOR` and colours that give the answer away. The detector uses neither. Real PDFs often lose them.

## Finding doors

A find counts when it covers the same lines as a labelled door by more than half, weighting each line by log(1 + length). This is the dataset's own rule, and at that overlap a match is always unique. PQ is F1 times the mean overlap of the hits.

| Unseen part | Precision | Recall | F1 | PQ | Found |
|---|---|---|---|---|---|
| Any door | 87.2% | 87.8% | 87.5% | 78.7% | 7,624 of 8,681 |
| Any door not cut by the edge of its square | 87.3% | 89.8% | 88.5% | 80.0% | 6,686 of 7,443 |
| Single | 87.3% | 92.1% | 89.6% | 79.9% | 4,389 of 4,766 |
| Double | 88.4% | 84.4% | 86.4% | 78.2% | 2,310 of 2,736 |
| Sliding and lift | 79.6% | 74.3% | 76.9% | 71.1% | 876 of 1,179 |

On the tuning part "any door" scores 89.1%, so little was lost on new buildings.

For comparison, the paper's own network has an F1 (its RQ) of 86.9% on single doors and 88.5% on double doors. Later networks such as SymPoint-V2 report much higher scores over all symbol types together (90.1 PQ). Lintel does not beat those.

### Looking at the "wrong" ones

Of the 1,119 finds with no matching label, 96 were drawn at random and checked by eye:

| | |
|---|---|
| Not a door | 33 |
| A real door that the dataset left unlabelled | 27 |
| The right door, outlined differently from the label | 36 |

If the sample is typical, about 385 of 8,743 finds are not doors, which puts precision near 95.6%. With a sample this size the likely range is roughly 94% to 97%.

The false ones are mostly toilet partitions, car seats and curtain walling taken for sliding doors, and turning circles taken for swings.

## Widths

Many of these architects write a code beside each door: M1021 means 1000 wide and 2100 high. Lintel ignores the code, so it is an independent check. A code was paired with a door only when each was clearly the other's nearest.

| 1,870 unseen doors | |
|---|---|
| Median difference | 0 mm |
| Within 10 mm | 71.9% |
| Within 25 mm | 83.5% |
| Within 50 mm | 89.0% |
| Within 100 mm | 96.4% |

This check changed the program. The first version measured the leaf and came out 25 mm narrow at the median, because a leaf is smaller than the hole it hangs in. It now measures from wall to wall, and past the frame when the frame is drawn.

## Which side it hinges

The dataset has no labels for this. Of 4,723 confident single doors in the unseen part, 60 were drawn at random with Lintel's hinge and closing direction marked. 59 were right. The other was a door whose leaf lay outside its square.

## From pictures

Each drawing was printed to an image, with nothing kept but pixels, and read back. Here a find counts when its box overlaps the labelled one by more than half, for doors not cut by the edge. 1,000 drawings from the unseen part:

| | Precision | Recall | F1 |
|---|---|---|---|
| Straight from the lines | 89.8% | 95.2% | 92.4% |
| Picture, 200 pixels to a metre | 87.9% | 77.8% | 82.5% |
| The same, blurred and with grain | 87.8% | 72.2% | 79.2% |
| Picture, 120 pixels to a metre | 87.2% | 67.5% | 76.1% |

A 1:50 plan scanned at 250 dpi has about 200 pixels to a metre. Sliding doors make up most of what is lost, because their panels are only a few pixels thick. These are printed drawings, not photographs of paper, so real photographs will do worse.

## Speed

On an Apple M3 Pro, the 3,463 drawings take 4 seconds using all cores. A single DXF with 196,000 lines and 4,400 doors takes 1.5 seconds. A photograph takes about 2 seconds, most of it reading words.

## Repeat it

1. Download the test set from the FloorPlanCAD site (1.7 GB) and unpack the SVG files into `bench-data/`, which Git ignores.
2. Run any of these:

```bash
swift run -c release lintel bench bench-data --part final
```

```bash
swift run -c release lintel sizes bench-data --part final
```

```bash
swift run -c release lintel scans bench-data --part final --limit 1000 --ppm 200
```

`lintel train bench-data --out Sources/LintelCore/Detect/SwingModelData.swift` fits the model again, on the tuning part only.
