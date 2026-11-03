# Adaptive resin supports: research and implementation decision

Date: 2026-11-02. Implementation checkpoint:2026-11-03. AdaptiveV1 is implemented; physical calibration and the later routing/constraint stages remain pending.

## Decision

Build an original native Swift adaptive support planner using layer/component connectivity, essential minima, region growth and load-path proxies, with per-contact geometry. Keep the existing slicer, Metal renderer, background tasks and independent-group caching. Begin with collision-checked pillars and trusses; add shared trunks/branches after contact placement and sizing are reliable. No new slicing framework or external engine.

The former rule in `AutoPreparer.swift` selected at least Heavy when any model span was80mm or more. AdaptiveV1 replaces that rule with local contact roles and geometry, rather than a height-based taper or uniform Normal recipe. Existing Light/Normal/Heavy/manual recipes should remain explicit user controls. The automatic result should be described as Adaptive once it actually has variable local contacts.

This is the best fit for this app's responsiveness, open-source/native implementation and engineering-case use. Research does not establish a universal best support generator or verified P1 settings.

## Primary evidence

- [Formlabs, advanced support settings](https://formlabs.com/support/Advanced-Support-Structure-Settings/): current documentation separates minima, stabilization, overhangs and reinforcement; its V2 options include larger touchpoints at minima and smaller ones at edges. Placement/density and tip size have distinct roles. This supports local, purpose-specific contacts rather than one global preset. Manufacturer documentation describes behavior, not disclosed source algorithms or P1 calibration.
- [Prusa, SLA tree supports](https://help.prusa3d.com/article/tree-supports_1515?product=sl1): documents island-size/shape-aware placement, including center placement for small islands and different distributions for larger ones. Use these published concepts as a benchmark, without importing its engine/code.
- [Lychee7.5 redesigned auto-support](https://lychee.co/whats-new/lychee-slicer-7-5-0): separates islands, reinforcement, overhang and stabilization. It describes volume above islands as a reinforcement input. Its stated default presets target miniatures; do not copy those dimensions into an engineering-case profile. This is vendor-described functionality, not independently measured superiority.
- [Cao et al., Auto-support,2025, DOI10.1080/17452759.2025.2466189](https://doi.org/10.1080/17452759.2025.2466189), [author-submitted abstract](https://ssrn.com/abstract=4962169): treats contact placement as an optimization constrained by separation loads and overhangs; uses representative layers to reduce simulation work. Reviewed abstract/indexed publisher text; publisher PDF fetch returned403, so this decision does not claim a reproduction of its equations, solver or experimental results. The relevant direction is evaluating critical print stages, rather than total size alone.
- [Formlabs, SLA orientation guidance](https://formlabs.com/support/Model-Orientation/): connects orientation, changing layer area, merging features, warping, cups and cosmetic/mating surfaces. These observations justify evaluating orientation and supports together. Printer-specific peel recommendations and exact angles do not automatically transfer to the P1.

## Why “dense first, lighter higher” is incomplete

A new unsupported island can begin at any height. Its early attachments must survive subsequent growth until other load paths exist. A small low region may later carry a broad roof; a narrow neck can become the limiting connection. A tall slender feature may require stabilization even with modest layer area. Conversely, a well-connected growing region need not receive dense contacts merely because it has downward-facing triangles.

A larger local group of well-spaced contacts can provide stability without making every tip large. Tip size controls the contact/removal tradeoff; stem size and bracing control a different part of the structure. Greater Z alone is not a reason to reduce either. Estimate demand through the stages while each anchor is active, not just from the final model volume or a single layer.

## Audit of the current implementation

`SupportGenerator.swift` already has useful geometry acceleration, minima/edge seeds, angle-dependent surface sampling, downward clearance tests, internal pillars, rafts and braces. Preserve those tested utilities.

The gaps are substantive:

- One global tip and stem radius drives every pillar, preview mesh, analytic slice and volume estimate. Adaptive geometry requires all of those consumers to share the same per-contact/segment dimensions.
- Face sampling starts with each triangle's centroid. Contact distribution can depend on tessellation and triangle iteration, rather than solely on physical surface geometry.
- `localMinima()` treats any vertex with no lower edge-neighbor as a candidate; coplanar patches need region handling, not a special anchor at every triangulation vertex.
- Generation does not track slice-component ancestry, later growth or load sharing. Preview's adjacent-layer island detector is separate and is not a mechanical assessment.
- Existing packing keeps support-clearance envelopes; adaptive maximum radii must also feed packing, collision checks, preview bounds and export.

## Chosen pipeline

1. **Analyze the oriented geometry through the print.** Stream slices at the selected layer height; build connected regions and a graph of overlaps across layers. Record births, splits, mergers, area, span, centroid, narrow connections and geometry-based minima. Handle each disconnected start; preserve object ownership. Broad phase can be coarse, but ambiguous/tiny features must be refined at actual printer resolution or marked unresolved. Display-resolution absence of islands cannot certify the job.
2. **Place essential anchors.** Merge coplanar minima into regions. Put required contacts at valid starts, using centroid/spine/perimeter distributions suited to region size/shape. Snap to actual surfaces with triangle/barycentric provenance. Resolve ties deterministically in physical coordinates. Exclude duplicate faces/degenerate data from accidental contact inflation; report unresolved mesh defects instead of silently repairing the source.
3. **Add stabilization and growth reinforcement.** Track how much each early attachment must carry before regions merge and how widely the supported region grows. Add separated contacts around vulnerable starts, broadening layers and long thin spans. Use area/growth, unsupported reach, lever arm relative to contact distribution, neck width and stem length as explicitly heuristic risk inputs. Do not equate future volume or area alone with a force in newtons.
4. **Fill necessary overhang coverage.** Use physical-distance coverage/Poisson-style sampling with variable local spacing, independent of triangle density, around already placed anchors. Add smaller contacts where removal quality matters only when coverage and demand permit. Blocked or protected surfaces are constraints; show unresolved demand rather than quietly violating them or declaring success.
5. **Assign local dimensions and route structures.** Store each contact's reason, surface reference, intended contact diameter, penetration/engagement and local density. Size stem segments from length/load class and brace them. Heavy anchors and lighter secondary tips can coexist on one model. Begin with existing straight/internal pillars; add collision-free branching/bundling only after checking load aggregation, clearance, branch angles and removability. Trees alone do not establish adequate attachment.
6. **Validate the actual combined print.** Re-slice model plus generated support geometry and verify contact engagement, base paths, bounds, printable cross-sections, remaining islands and excessive unsupported growth. Refine highlighted locations at native resolution. Repair bounded missing-contact cases and validate again; surface remaining issues rather than loop indefinitely. Connectivity, geometric risk and calibrated mechanical confidence remain distinct results.

Orientation search should score the resulting support demands, critical area changes, cups and protected surfaces alongside height and plate fit. A fixed ideal tilt or placing two models on the plate is not itself print-readiness.

## Performance and calibration

Use a rolling pair of slice masks/labels and compact component/event summaries; do not retain a full-resolution3D voxel stack. Cluster similar stages for expensive demand analysis while preserving every island-birth event. Use coarse-to-fine regions of interest with explicit unresolved status and a final streamed native-resolution pass. Keep computation cancellable off the main thread; retain last complete support groups until replacement is ready. XY translations reuse geometry; Z/orientation/scale and affected dependencies invalidate it. Benchmark M4/16GB and M5 Pro/64GB instead of choosing unbounded work from RAM size.

Initial load scores are engineering heuristics. Add measured recipes for printer, resin revision/color, layer height, exposure, temperature, release film and motion before claiming force margins. Post-cured tensile datasheets alone do not calibrate partially cured touchpoints. Use contact-break/peel coupons, thin-wall and large-area tests; record failures, scarring, flatness, removal effort and support volume. A later optional reduced structural solver can evaluate critical stages once measured inputs exist; a heavy full FEM solve on every edit is a poor first fit for this interactive app.

For case-board1: expected behavior is concentrated anchors/stabilization near its first-printing edges and any later islands, lighter adequate coverage elsewhere, and extra contacts only where wide rims/sections, load paths or long supports justify them. We cannot infer the cosmetic face or certify an exact contact size from the OBJ alone. Concave areas also need cup/drainage analysis; more supports do not solve trapped-volume suction.

## Reviewable implementation checkpoints and acceptance gates

1. **Data consistency first:** add algorithm-versioned recipes and per-contact/segment geometry and reason metadata. One cross-section function must define mesh preview, slicing, collision envelope and volume. Test dimensions and contact engagement, merged/closed geometry and bounds. Keep old saved recipes reproducible; selecting/regenerating Adaptive is deliberate.
2. **Minima and island planner:** streaming connectivity/event graph, coplanar minima consolidation, stable geometry-based sampling, essential contacts at actual starts. Tests: tiny island, disconnected upper island, flat plateau, thin finger and differently tessellated copies of the same shape. Fail clearly for unresolved starts; do not blindly ignore small islands.
3. **Adaptive demand/coverage:** stabilization, growth/area/load-path proxies and local sizes; remove the80mm Heavy switch when this path passes its gates. Test narrow-to-wide growth, broad shallow case, arch merging, tall/slender stems, rotated/transformed copies, cancellation and visibility/XY-cache isolation. Compare against current generator without making “fewer supports” the sole pass criterion.
4. **Integration and measured printing:** feed orientation/packing from actual envelopes; combined native-resolution checks with located diagnostics; persist user contacts/protected-face paint as constraints. Benchmark single/two-case fixtures, minis and mechanical assemblies. Then run user-approved calibration and comparative P1 prints with the listed ABS-Like/16K resins. Add branching after this baseline, measuring contact count, resin, runtime, scarring, dimensional flatness and failure rate.

No source engine or source-code license is adopted by this design. AdaptiveV1 now runs from Auto-prepare or the Adaptive preset. Legacy saved recipes and Light/Normal/Heavy retain the uniform path. Implementation uses bounded0.5mm XY connectivity at the actual layer height, with0.05mm local refinement of suspicious combined-layer starts and one bounded repair pass. That is not whole-plate native-resolution certification. It has coplanar-minimum consolidation, physical-grid coverage, lineage growth, local role/radius assignment, shared slice/mesh/volume profiles, tapered contact engagement and sampled shaft/shoulder collision checks. Contact cones intentionally engage their selected surfaces; normal-oriented heads and continuous swept collision remain later work.

Auto-prepare keeps support-clearance packing and scores orientation quality with estimated generated support volume across up to3 valid layouts from8 distinct candidates; failed contact validation advances to another layout. Source-local signed volume is only a normalization proxy, not a solid-repair/physical-load calculation. This remains a deterministic bounded search, not a global optimum.

Still pending: calibrated release/green-strength mechanics, global native-resolution validation integrated into preparation, force-aware reduced structural solving, shared branching/trunks, protected-face/manual-contact constraint persistence, and physical comparative prints. The independently running Preview island checks and native-resolution export remain important. Tests and actual model results are recorded in PROGRESS.md.


### Surface coverage and contact optimization update — 2026-11-03

Adaptive now samples downward faces on their dominant projection plane (up to0.75mm physical pitch), retains connected-surface identity through quantized vertices, and builds a local normal-compatible surface graph. Contact reach follows paths on that graph; nearby disconnected sheets or opposite sides of an opening are not automatically interchangeable. Reach uses the existing spacing/slope heuristic, not a resin-calibrated maximum unsupported span. Graph resolution, normal thresholds and narrow-feature sampling remain limitations.

Contact selection uses lazy greedy set cover of currently uncovered surface witnesses. Starts and reinforcement/stabilization roles remain; a final reverse pruning pass removes only ordinary contacts whose witnesses all retain another contact. Clear-shaft failure tries bounded nearby landings on the same reachable surface. Combined model/support layer validation and bounded anchor repair still run after pruning. There is no material-load or peel-force solver, no branched routing, and a connected layer alone is not treated as sufficient surface coverage.

Unreached surface regions remain located diagnostics (one representative per connected gap). Prepare shows a warning; Preview has a Support coverage section with layer/X/Y links. Auto-prepare rejects unresolved layer starts, prefers complete sampled coverage across its bounded candidate search, and if all viable layouts have routing gaps returns the best explicitly flagged layout for manual review. It must not present that fallback as certified print-ready. Up to8layouts may now be evaluated when coverage is incomplete, so planning can take longer. Sampler/graph/candidate influence/repair work are budgeted and cancellable.
