# The scoring model, and what may be done with it

Lintel measures fifteen things around every curve that could be a door swing. Something then has to decide how much each one counts. This page says where those decisions come from, because it settles what the app may be used for.

## The two ways to score

| | Research model | Rules |
|---|---|---|
| Built by | `Scripts/bundle.sh` | `Scripts/bundle.sh --rules` |
| The numbers | 260 small decision trees, fitted by `lintel train` | About fifteen weights, written by hand |
| Fitted on | 2,039 drawings of the [FloorPlanCAD](https://floorplancad.github.io/) test set | Nothing |
| Accuracy on real drawings | Measured: see [BENCHMARK.md](BENCHMARK.md) | Not measured. The published figures don't apply to it |
| In the source | `Sources/LintelCore/Detect/SwingModelData.swift` (SHA-256 begins `a4f10098dabeebf8`) | `SwingModel.rules` |

A build holds one or the other. With `--rules` the fitted numbers aren't compiled in, and `Scripts/check-bundle.sh` searches both programs for them. There is nothing to fall back on: if the model a build expects can't be read, it stops.

To see which one you have, run `lintel version`, or choose **About Lintel**. Reports from `lintel read --json` say it too.

## What the research model may be used for

The labels it was fitted on are licensed [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/), which doesn't allow commercial use, and the authors of the dataset say that they don't own the drawings. Lintel contains no drawing and no label from it, only the fitted numbers. Whether numbers fitted on such labels are bound by their licence isn't settled, so this project takes the careful view:

- **It is here to show and to study.** Please don't use this build to price or make doors for money.
- **Building with `--rules` takes the fitted numbers out.** It doesn't by itself make the app fit for business. Its accuracy is unknown, and some tolerances in the geometry, such as how far a jamb may stand from a hinge, were chosen by hand while looking at the same drawings.
- **Fitting it again** on drawings you have the right to use, with `lintel train`, gives a model of your own.

## What it was meant for, and where it is weak

It scores swings on architects' plans, drawn as lines. It was never meant for elevations, electrical or furniture drawings, or for sites.

- Toilet partitions, car seats and curtain walling are sometimes taken for sliding doors, and turning circles for swings.
- Doors drawn without an arc are missed.
- The drawings come mostly from China. Indian plans were tried by eye and not measured.
- A high score says that something looks like a door. It says nothing about its size, its tag or its hand, which are checked separately.

Finds that score under 75% stay off the order until a person accepts them, and no order is final until a person has looked at every door.

## Everything in the app

| Part | From | Terms |
|---|---|---|
| Swift source, scripts, icon, sample flat, screenshots | Pranav Jangid | No licence has been chosen yet |
| Fitted numbers in the research model | `lintel train` on FloorPlanCAD (Fan et al., ICCV 2021) | Labels CC BY-NC 4.0, see above |
| Chakra Petch, IBM Plex Sans, JetBrains Mono | Cadson Demak, IBM, JetBrains | SIL Open Font License 1.1. The full texts are in the app, beside the fonts |
| PDF reading, text recognition, drawing | Part of macOS | Not shipped with Lintel |
