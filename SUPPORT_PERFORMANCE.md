# Support generation: local spacing and lattice update

Measured on Apple M4, 16 GiB RAM, optimized Swift Release builds. Baseline source: `daebf1f` (before this implementation). Three fresh object identities per fixture/structure, each followed by one cached repeat. Mesh import is outside the timed region. Full `SLASupports.plan` is timed, including analysis, placement, validation, pad and braces. All fixtures use rotation [30,15,0], drop to plate, center on plate, default support settings and 0.05 mm layers. No concurrent agent build/test workloads during the reported benchmark runs. These are wall-clock samples, not a hardware-independent latency guarantee.

## Median generation time

| Model | Structure | Before (ms) | After (ms) | Change | Cached before → after (ms) |
|---|---|---:|---:|---:|---:|
| Calibration block | classic | 24.06 | 30.02 | +24.8% | 0.112 → 0.006 |
| Calibration block | lattice | 22.44 | 28.52 | +27.1% | 0.111 → 0.006 |
| case-board1 | classic | 1271.73 | 1232.34 | -3.1% | 12.464 → 0.009 |
| case-board1 | lattice | 1200.11 | 1229.84 | +2.5% | 8.626 → 0.008 |
| case-test1 | classic | 503.29 | 521.48 | +3.6% | 11.662 → 0.006 |
| case-test1 | lattice | 507.63 | 537.55 | +5.9% | 11.752 → 0.006 |

## Geometry and diagnostics

| Model | Structure | Contacts before → after | Trunks before → after | Braces before → after | Unresolved starts before → after | Surface regions before → after |
|---|---|---:|---:|---:|---:|---:|
| Calibration block | classic | 72 → 69 | 10 → 5 | 114 → 121 | 0 → 0 | 0 → 0 |
| Calibration block | lattice | 72 → 69 | 31 → 31 | 78 → 78 | 0 → 0 | 0 → 0 |
| case-board1 | classic | 565 → 529 | 70 → 66 | 2795 → 2598 | 14 → 14 | 22 → 23 |
| case-board1 | lattice | 565 → 529 | 302 → 281 | 2496 → 2941 | 14 → 14 | 22 → 23 |
| case-test1 | classic | 441 → 486 | 59 → 59 | 3620 → 5532 | 0 → 0 | 0 → 0 |
| case-test1 | lattice | 441 → 486 | 162 → 165 | 3019 → 5188 | 0 → 0 | 0 → 0 |

`case-board1` has existing unresolved checks; it is not presented as a clean or certified print. Its start count stays at 14; surface-region count increases from 22 to 23 under the tighter local reach criterion and still requires review. `case-test1` and the block are used to check that clean sampled coverage remains clean. Counts are reported alongside time because a faster plan with missing contacts would not be an improvement. No physical print trials were performed.

## Implementation

- Sloped local starts ease from tighter spacing to ordinary surface coverage over 3 mm, using a smooth transition rather than a dense extra pass that stops abruptly. Higher nearby starts on the same connected downward patch have their own influence. Existing anchor contacts, lowest-edge rows, and flat-face reinforcement remain.
- A fixed nine-column spherical-height kernel estimates nearby solid occupancy. Column intersections use nonzero-winding union, cache on a 0.75 mm XY grid relative to model bounds, and integrate at each candidate's Z. The additional cache is capped at 100,000 columns / 200,000 intervals. Thin/convex neighborhoods can tighten reach by up to 10%; approximate geometry never loosens coverage. This is bounded original calibration, not PreForm's unrecovered material curves.
- Lattice bracing targets 4 mm vertical cells independently of XY pitch. Braces retain at least a 30-degree angle above horizontal for wide cells. Classic retains its previous 45-degree construction. These are initial geometric safeguards, not experimentally certified print limits.
- Cached unedited plans now return before rebuilding the geometry index.
- The real-model benchmark exposed an insertion-order problem in existing crowded-trunk sharing: a higher anchor could replace the lowest anchor's direct path. Crowded sharing now preserves anchor and reinforcement pillars, matching the normal bundler's existing load-bearing-contact policy. A regression checks both input orders and unchanged contact positions.
- No new UI controls, no base-text/pad-style changes, no implementation of research item #4.

## Reproduce

```sh
RESINROOM_SUPPORT_BENCHMARK=1 RESINROOM_SUPPORT_MODEL=/absolute/path/to/model.obj \
  swift test -c release --scratch-path /tmp/Resinroom-tests --filter SupportPerformanceTests
```

Without the benchmark environment variable, the timing test skips. Personal OBJ files are not included in the repository. Benchmark output includes each sample and geometry/diagnostic counts. Geometry tests cover solid union, thin-neighborhood response, smooth spacing, independent lattice height/angle, and crowded anchor preservation; existing support/edits/coverage tests remain in place.
