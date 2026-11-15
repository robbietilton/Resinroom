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

## Branching scaffold regularity — 2026-11-14

Baseline `4653655`; local `case-test1.obj`, rotation [0,-20,0], dropped/centered, Light / Branched / 0.05 mm. Three fresh object identities in an optimized build; import and post-run invariant checks excluded. This is a different pose/preset from the older measurements above. External model is not committed.

| Measure | Before | After |
|---|---:|---:|
| Median complete generation | 482.94 ms | 502.38 ms |
| Samples | 501.61 / 482.94 / 477.00 ms | 518.25 / 502.38 / 486.55 ms |
| Contacts | 576 | 576 |
| Shared trunks | 88 | 74 |
| Independent pillars | 53 | 91 |
| Shared trunk diameters | 1.2–2.1 mm (10 sizes) | 2.1 mm (one size) |
| Branch rods | 984 | 981 |
| Scaffold braces | 879 | 424 |
| Braces not parallel to a grid row/column in XY | 582 | 139 |
| Approximate support + raft resin | 23.99 mL | 26.10 mL |
| Reported unresolved starts / surface regions | 0 / 0 | 0 / 0 |

The 4% timing change is about 19 ms on this case. Uniform trunks retain the previous maximum shaft radius, including late-attached contacts; this costs roughly 9% more resin. No contact thinning. Independent low/blocked/manual/start supports retain their original dimensions and positions. This is a more regular scaffold, not a claim of fewer total pillars or a calibrated strength improvement.

Branching no longer runs Classic crowded sharing afterward, which previously added thin off-grid trunks and could extend existing trunks into their branch fans. Grid pairs keep crossed braces; exceptional off-grid connections use single ties. Shared 10 mm vertical storeys (whole multiples for longer ties) eliminate tiny dense ladders while retaining brace inclinations of at least 45 degrees above horizontal. Brace clearance now uses the final brace radius during generation and reinforcement, rather than thickening rods after checking them. Classic and Lattice brace spacing is unchanged.

Regression coverage includes mixed grid spacing, translation, sloped plate contact/anchor preservation, final uniform/grid trunks, actual-radius model clearance, and existing branch deletion/mesh tests. No physical prints or app screenshot inspection performed. PreForm screenshots are a visual reference, not evidence of exact internal dimensions or equivalent print reliability.

Reproduce the optional external-model measurement:

```sh
RESINROOM_BRANCH_MODEL=/absolute/path/to/case-test1.obj \
  swift test -c release --scratch-path /tmp/Resinroom-tests \
  --filter BranchingScaffoldTests
```

Set `RESINROOM_BRANCH_DUMP=/tmp/branches.json` to export scaffold coordinates for offline inspection. The test asserts retained contacts/anchors, grid and diameter consistency, actual brace clearance, and zero reported starts/surface gaps on the reference case.

## Secondary starts on the existing Branching scaffold — 2026-11-14

Follow-up to `5d58e55`, same external case, [0,-20,0], Light, 0.05 mm. The central rear protrusions had many high local-start contacts; the blanket anchor exemption gave each a full-height independent column. High secondary starts can now route onto an existing grid trunk, with their contact/tip geometry retained and a 4 mm vertical terminal stem. Earliest starts (within 4 mm of the earliest contact), feet below 15 mm, manual pins, and on-part supports remain excluded. This supersedes the earlier blanket prohibition on routing every anchor; Classic crowded sharing still cannot move them.

Remaining routes are proposed together so removable shafts do not permanently block one another. Routes that touch retained shafts try another scaffold host; every rod (including tip stubs) is checked against retained shafts; rejected routes restore their original shaft and rejection propagates until the result is stable. No new grid trunks or model contacts are added by this cleanup.

| Measure | Before (`5d58e55`) | After |
|---|---:|---:|
| Contacts | 576 | 576 |
| Grid trunks | 74 | 74 |
| Independent pillars | 91 | 78 |
| Branch rods | 981 | 1007 |
| Scaffold braces | 424 | 393 |
| Oblique XY braces | 139 | 108 |
| Approximate support + raft resin | 26.10 mL | 25.54 mL |
| Reported unresolved starts / surface regions | 0 / 0 | 0 / 0 |
| Median complete generation | 502.38 ms | 499.50 ms |

Final timing samples (fresh identities, within the full test run): 499.50 / 495.94 / 508.00 ms. Treat this as approximately unchanged half-second generation, not a general speedup claim. Synthetic regression checks two high starts reusing one scaffold trunk, unchanged earliest/manual starts, and no routing through the retained pinned shaft. Sloped tests verify contact and tip retention and terminal stems. Full optimized suite with external reference: 411 tests, 3 optional skips, 0 failures. Geometry/layer validation is not physical load or peel-force validation; this routing change still needs a print.


## Frame-supported Branching crowns — 2026-11-14

Follow-up to `0a6134b`, same external case, [0,-20,0], Light / Branched / 0.05 mm. The new structural distinction is that a crown can terminate on two descending scaffold members instead of extending another shaft to the raft. Both carriers must meet at the same height, approach from directions at least 60 degrees apart, and connect to distinct grounded hosts. Each host carries at most one suspended crown and cannot itself be suspended. Carriers are strengthened to 85% of the crown shaft radius (or the configured brace radius if larger), clearance checked again, and retained as branch dependencies during tip deletion. This is a geometric heuristic, not a calibrated strength model or a recovered PreForm algorithm.

Crown grouping separates height bands with gaps over 4 mm, so a lower protrusion need not pull down the whole upper fork. Up to 12 contacts use direct fans before two-level branching. Grid pitch remains 10/5/2.5 mm: a trial denser grid increased clutter/material and was discarded. Branching braces can reach the higher endpoint of a sloped pair, with endpoint-height and model-clearance checks. Classic/Lattice are unchanged. Actual layer geometry is rechecked after crown trimming; any reported unsupported start restores the fully grounded plan.

| Measure | Before (`0a6134b`) | After |
|---|---:|---:|
| Contacts | 576 | 576 |
| Shared shafts reaching raft | 74 | 60 |
| Additional short frame-supported crowns | 0 | 13 |
| Independent pillars | 78 | 84 |
| Branch rods (including carriers) | 1007 | 978 |
| Scaffold braces | 393 | 298 |
| Oblique XY braces | 108 | 122 |
| Approximate support + raft resin | 25.54 mL | 24.96 mL |
| Reported unresolved starts / surface regions | 0 / 0 | 0 / 0 |
| Median complete generation | 499.50 ms | 515.72 ms |

Final full-suite timing samples: 527.63 / 514.16 / 515.72 ms. The extra layer check is included. The reduction is specifically in redundant full-height shared shafts and brace runs, not every count: independent fallback pillars and oblique braces increase slightly. Tip positions and simplified base remain unchanged. Inspected an offline orthographic plot of generated rods; no app screenshots or UI automation. Full optimized suite: 412 tests, 3 optional skips, 0 failures, including a new test for two grounded carrier dependencies surviving partial tip deletion, complete cleanup after deleting all tips, and rejecting a single-carrier crown. Physical peel/load validation remains outstanding.
