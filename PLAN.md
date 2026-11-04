# Resinroom — native macOS resin slicer for Anycubic Photon P1

Planning baseline: October 27, 2026. This is a proposed architecture and implementation sequence, not a claim of tested printer compatibility.

Current implementation status and session handoff are in `PROGRESS.md`. The project is named Resinroom, with its checkout in Dropbox/Tools/Resinroom and private remote at https://github.com/robbietilton/Resinroom. Offline app work has begun. The user confirmed on October 28 that the printer is idle and authorized hardware testing; actual compatibility tests remain unstarted.

> **Decision update (2026-10-28, user):** No PrusaSlicer or other heavyweight engine. Resinroom keeps a lightweight, SLA-only geometry core written in Swift inside this repository: its own slicer (done), its own support generator (raster/pillar-based, built next), and later its own lightweight STEP importer scoped to common CAD surface types. Dependencies such as Open CASCADE, OpenVDB, CGAL and filament-printer code are out of scope. References below to a PrusaSlicer-based engine are superseded; the PrusaSlicer 2.9.6 feasibility build (PROGRESS.md) remains only as an optional local benchmark until our own supports have been validated in prints, then it is removed.

> **Import implementation update (2026-10-31):** FBX/STEP support now uses a small, isolated arm64 import helper (ufbx + Truck), bundled in the app. This replaces the earlier proposed hand-written STEP parser while retaining the Swift SLA-only slicing/support core and avoiding Open CASCADE/filament engines. The helper is CAD import/tessellation only; file units, assembly transforms, bounded execution and supported-face failures are tested. See README/PROGRESS for format limits.

**Original recommendation (superseded where it conflicts with the decision above):** Build an open-source, Apple-silicon-native Mac application with a SwiftUI/AppKit interface, a Metal viewport, and a C++ resin-processing engine based on a pinned, SLA-capable PrusaSlicer release. Develop P1 file export and LAN communication as separately testable adapters. Prove printer compatibility early, then build the interactive workflow around that foundation.

No manually created Xcode project is needed. We can create the app target, packages, engine build, and test fixtures together in this folder when implementation starts. The folder was empty at planning time; Xcode, Blender, and Photon Workshop are already installed.

**1. Agreed scope and priorities**

- macOS only; arm64 throughout, including bundled workers and dependencies.
- Primary machine: M5 Pro with 64 GB RAM. Secondary: M4 with 16 GB RAM.
- Open-source application; recommend AGPL-3.0-compatible licensing for the combined application, with dependency notices and corresponding source/build instructions.
- Develop in Git and push to a private GitHub repository. Keep the repository private unless explicitly asked to change its visibility; this is compatible with preparing an open-source project before publication.
- Distribute versioned builds through GitHub Releases and integrate Sparkle automatic updates from the first installable milestone.
- Photon P1, single-vat printing only.
- Priority resins: ABS-Like Resin 2.0, ABS-Like Resin Pro 2, ABS-Like Resin 3.0, and 16K Standard Resin, with color-specific variants where available.
- Complete workflow: import, inspect/repair, position/orient, arrange, support, paint support changes, slice, inspect actual output, and transfer over Wi-Fi/LAN.
- Most important interaction requirement: orbiting and painting remain responsive while geometry work is running.

Dual-vat output, cloud accounts, other printer families, camera streaming, and a full CAD editor are outside the first release. Hollowing and drain holes belong in the complete workflow but can follow the first successful solid-model print.

**2. What we have verified, and what remains uncertain**

The installed Photon Workshop is version 4.2.1. Its [P1 configuration](</Applications/AnycubicPhotonWorkshop.app/Contents/MacOS/machines/type/Anycubic Photon P1.pwsp>) is readable JSON and contains 42 factory presets covering 21 distinct resin identifiers. It specifies the `.pp1` extension and a raster resolution of 13,312 × 5,120. These are observations of this installation, not a guarantee of firmware behavior.

[UVtools lists PP1 support](https://github.com/sn4k3/UVtools), giving us an existing codec/conversion implementation to evaluate and an independent inspection tool. Listing a format does not prove that every P1 mode or parameter round-trips correctly.

[Anycubic documents a P1 LAN mode](https://wiki.anycubic.com/en/resin-3d-printer/anycubic-photon-p1/lan-connection-guide) supporting local transfer and monitoring; enabling it disconnects cloud service. An [independent open-source P1 integration](https://github.com/modrzew/hass-anycubic-photon-p1) and its [protocol notes](https://raw.githubusercontent.com/modrzew/hass-anycubic-photon-p1/main/docs/protocol.md) describe HTTP upload/authentication and MQTT status/control. This is useful implementation evidence, not an official stable SDK. Its observed firmware permits only one MQTT client at a time.

Two concrete compatibility questions must be resolved before trusting output:

- The installed profile specifies `print_ysize = 125.976` and `res_y = 5120`, implying approximately 24.605 µm per Y pixel, but separately declares `xy_pixel_y = 24.8`. It also contains `rotate_z = 180`. We must determine which dimensions, offsets, and rotations Workshop actually applies, using asymmetric reference geometry and exported masks. Do not silently choose a field or apply rotation twice.
- Material values differ between the installed presets and [Anycubic's published settings](https://store.anycubic.com/blogs/news/resin-settings-for-anycubic-3d-printers). For example, installed ABS-Like 2.0 uses 25 seconds bottom exposure while the published table lists 20; installed 16K orange-red uses 20 while the table lists 30. Keep provenance and show conflicts rather than merging them into an unexplained default.

Still needed for hardware validation: the printer's firmware version, one known-good Workshop `.pp1`, and a representative model that makes support painting slow. These are implementation inputs, not blockers to this plan.

**3. Application and engine architecture**

| Layer | Proposed implementation | Purpose |
|---|---|---|
| Mac application | SwiftUI panels, AppKit input integration | Native documents, menus, shortcuts, drag/drop, inspectors, undo |
| Viewport | Metal/MetalKit `MTKView` | Large meshes, picking, brush overlays, clipping, instanced supports |
| Project model | Versioned document package | Original assets, instances, transforms, annotations, supports, profiles, calibration references |
| Geometry engine | C++ and a pinned SLA-capable PrusaSlicer core | Repair, slicing, initial support generation, hollowing where supported |
| Heavy jobs | Dedicated native worker process with a versioned job protocol | Cancellation, crash isolation, bounded memory, progress |
| Profiles | Versioned local data with user overrides | Printer capabilities, resin recipes, sources and calibration |
| P1 output | Tested PP1 adapter; initially evaluate UVtools conversion | Translate neutral slice output into P1 jobs |
| P1 connection | Native LAN adapter | Pair/discover, upload, status, deliberate start action |

[Apple provides MTKView for Metal rendering](https://developer.apple.com/documentation/metalkit/mtkview/). Keep high-frequency input and render state outside broad SwiftUI observation updates. Geometry buffers persist on the GPU; dragging changes an instance transform, not millions of vertex values.

[PrusaSlicer supports mSLA and a command-line interface](https://github.com/prusa3d/PrusaSlicer). Its [AGPL licensing](https://github.com/prusa3d/PrusaSlicer) and [UVtools' AGPL license](https://github.com/sn4k3/UVtools/blob/master/LICENSE) fit the open-source direction. Pin a release/commit with verified SLA functionality; do not build against a moving development branch. Audit transitive dependencies when selecting the build.

First prove the existing headless path; then expose the specific core functions we need through a small worker adapter. PrusaSlicer is not assumed to offer a stable embeddable SDK. Adapting its build and support pipeline is a planned engineering task. A separate process helps responsiveness and isolation; it is not a way to avoid license obligations.

Suggested repository layout: `App/`, `Packages/Viewport/`, `Packages/ProjectModel/`, `Engine/`, `Adapters/PhotonP1/`, `Profiles/`, `Tests/Fixtures/`, and `Scripts/`. Use Xcode for the app, Swift Package Manager for Swift modules, and CMake for the engine. Build dependencies arm64 and bundle what the app needs; users should not need Homebrew, Python, Rosetta, or a separately installed slicer.

**4. Importing models without losing scale or detail**

| Format | Approach | Important handling |
|---|---|---|
| STL | Established engine reader | Binary/ASCII, missing units, degenerate facets |
| OBJ | Established reader | Groups, polygon triangulation, relative transforms, missing units |
| FBX | [ufbx](https://github.com/ufbx/ufbx), MIT option | Scene hierarchy, units, axis conversion, instances; static evaluated geometry |
| STEP/STP | [Open CASCADE STEP translator](https://occt3d.com/dev/doc/overview/html/occt_user_guides__step.html) | Assemblies, solid topology, units, controlled tessellation |
| 3MF | [lib3mf](https://github.com/3MFConsortium/lib3mf) or engine integration | Explicit units, instances, assemblies; report unsupported extensions |

Open CASCADE has an [LGPL license with an additional exception](https://occt3d.com/dev/doc/overview/html/occt_public_license.html); record the exact dependency and distribution requirements in the build.

Normalize to millimeters and a consistent Z-up scene. Ask about scale when a file has no reliable units; show dimensions before committing. Preserve source geometry. STEP gets separate display and print tessellation tolerances tied to output resolution; changing display detail must never reduce print detail. FBX animations and materials are not printing features: import a defined static pose and geometric objects, and explain unsupported content.

Detect open/non-manifold edges, inverted regions, zero-area triangles, self-intersections, and disconnected shells. Offer a repair preview and retain the original. Do not silently fill intentional openings or reshape a model. A bad import must produce an actionable diagnostic rather than an apparently successful empty slice.

**5. Viewport, orientation, and arrangement**

The workspace has an object list on the left, a large viewport, a contextual inspector on the right, and Prepare / Supports / Preview / Printer workflow controls. Advanced material fields remain available without dominating everyday editing.

Default navigation follows Blender's standard mouse conventions: middle-drag orbit, Shift-middle-drag pan, wheel or Ctrl-middle-drag zoom. Include configurable orbit pivot, zoom-to-mouse, frame selected, front/right/top views, perspective/orthographic toggle, and optional three-button emulation/trackpad gestures. Verify the feel against the user's Blender preferences, not just matching shortcut labels.

Provide G/R/S transforms with axis constraints and numeric entry, gizmos, duplicate/instances, drop-to-plate, and face-to-plate orientation. Keep transforms nondestructive. Rotation, scaling, or topology changes invalidate dependent supports/slices; retain painted intent in object coordinates where valid and never show stale analysis as current.

Auto-arrange starts with expanded XY footprints, rotation candidates, locked objects, edge clearance, and raft/support margins. Improve packing using polygon nesting, then validate final geometry and build-volume bounds. Support envelopes can exceed model footprints, so validate and optionally rearrange after support generation.

Auto-orient offers a few scored candidates rather than one unexplained answer. Compare expected support contact on visible surfaces, unsupported areas, print height, layer cross-sectional changes, cavities, and plate fit. These are useful heuristics, not a physical simulation of peel forces.

**6. Support generation: adaptive native planner with measured validation**

Decision update 2026-11-04: the adaptive planner is the only support engine; users choose Light, Medium or Heavy, and the earlier uniform planner is removed. Decision update 2026-11-02: follow [the adaptive support research and implementation decision](SUPPORTS_RESEARCH.md). Use our native Swift generator/slicer and published external behavior as comparison benchmarks, without embedding another slicing engine. Replace the80mm→Heavy heuristic through per-contact geometry, island/component ancestry, stabilization and growth/load-path-aware coverage, then calibrate on P1 prints. AdaptiveV1 is now implemented for automatic preparation and the Adaptive preset, with per-contact geometry and bounded-resolution growth/connectivity checks. Calibrated mechanics, whole-plate native-resolution preparation validation, branching and persistent user contact/paint constraints remain later stages. FDM overhang painting and FDM tree supports are not interchangeable with resin supports.

The desired algorithm has six stages:

1. Build a spatial acceleration structure and mesh adjacency, then analyze layer cross-sections. Identify new islands, unsupported growth, narrow attachment regions, and regions with poor load paths. Surface angle alone is insufficient.
2. Place essential contacts at island starts and add contacts as the supported region grows. Sample using spacing, local geometry, contact size, resin behavior, and user annotations; avoid clustering points without a reason.
3. Route contacts toward the build plate through collision-free paths with clearance from model surfaces. Merge branches where appropriate. Start with dependable pillars and braces; add more aggressive trees after validation. Model-to-model attachments are an explicit option with visible contact sites.
4. Size tips, stems, trunks, braces, and rafts using supported area, span, length, and calibrated material presets. Do not claim that estimated loads or geometric connectivity prove mechanical strength.
5. Verify each contact's intended intersection, each support's printable path to a base, branch clearances, build bounds, and raft overlap. Preserve manual contacts and locked structures through regeneration.
6. Slice the combined model and supports and run layer-based checks again. Report remaining islands or growth that lacks adequate support, including regions blocked by the user.

Use a benchmark suite with tiny islands, thin fingers, broad flat surfaces, concave cavities, tall parts, dense miniatures, and damaged meshes. Compare proposed supports with Workshop/Prusa baselines on contact count, resin volume, unsupported layers, runtime, removal marks, and actual print success. Tune with the user's four resin families. A support algorithm earns confidence through repeatable prints, not attractive tree geometry.

**7. Painting must be immediate**

Separate three concepts: paint where contacts should be added, paint where automatic contacts are forbidden, and directly add/delete existing contacts or supports. Add radius and density controls, a reset brush, connected-surface fill, and front-surface-only behavior by default so a stroke does not leak through a thin wall onto its back.

Store paint as persistent surface annotations, with triangle/barycentric locations and adaptive subdivision or samples where large triangles would make the brush coarse. Store the strokes/constraints independently of generated supports. For remeshing, explicitly remap and validate annotations or flag them for review.

The interaction loop is: pick the surface, update the GPU overlay immediately, record a stroke transaction, and queue analysis. Debounce/rebuild after release or idle time; cancel superseded jobs. Associate every result with a project revision so old work cannot overwrite newer edits. One stroke is one undo action.

Start with background recomputation of the affected object, then optimize connected support regions with dependency tracking. A shared trunk may require regenerating more than the painted patch. Incremental regeneration is our engineering work, not an assumed feature of the upstream engine. Preserve the last complete result, visibly mark pending changes, and require a fresh complete validation before export.

Initial performance targets, to measure rather than promise: approximately 60 fps navigation and under 50 ms p95 brush feedback on a representative five-million-triangle M5 Pro scene; at least 30 fps on the M4 using display LOD when needed. Include 1M, 5M, and 20M-triangle stress fixtures and thousands of supports. Full generation may take seconds or longer; it must remain cancellable without freezing navigation.

**8. Slicing and a preview that corresponds to the printer file**

Use the proven engine for cross-sections and polygon operations first. Keep a CPU reference path; introduce Metal acceleration where profiling justifies it and where results can be compared. Do not replace the entire geometry engine with an unverified GPU slicer at the beginning.

The pipeline is: validated geometry and supports → layer contours → correctly scaled/oriented masks → compensation and antialiasing → PP1 encoding → decode the saved PP1 → preview and validation. Previewing decoded output catches export differences that a model-only preview cannot reveal.

Support layer scrubbing, exact pixel view, clipping the 3D model at the current layer, support overlays, and an issue list that jumps to the affected location. Check islands, empty/unexpected layers, clipping at bounds, cavities/resin traps, potential suction cups, thin sections, and abrupt area changes. Separate definitive structural errors from heuristic warnings; no preview can guarantee a successful physical print.

One uncompressed 8-bit layer at 13,312 × 5,120 is about 68 MB (65 MiB); 4,600 such layers would exceed 300 GB in decimal units. Stream and compress layers into a disk-backed cache, limit concurrent layers and working sets, and use bounded caches for scrubbing. Disk space checks and cleanup belong in the job system. Target a roughly 4 GB processing budget on the 16 GB machine for the benchmark scene, with measured scaling on the 64 GB machine.

Validate field semantics as carefully as image data: exposure, bottom and transition layers, rest periods, multi-stage motion, firmware-controlled release, thumbnails, bounds, and format versions. Retain unsupported vendor fields for provenance, but never imply they were applied. If a required behavior is unmapped, stop that export with a precise explanation.

**9. Material library and calibration**

Import local Workshop profiles with their source version/hash, and reconcile them with official manufacturer publications and the user's known-good jobs. Ship reviewed factual presets with attribution where redistribution is appropriate; retain a local-import route. Do not bundle the vendor application or depend on its proprietary runtime.

These values were observed in this installation's normal-print, 0.05 mm, NFEP, 25°C presets. They are reference evidence, not newly validated print recommendations:

| Resin | Normal exposure | Bottom exposure | Bottom layers | Transition layers |
|---|---:|---:|---:|---:|
| ABS-Like Resin 2.0 | 2.0 s | 25 s | 1 | 15 |
| ABS-Like Resin Pro 2 | 2.0 s | 25 s | 1 | 15 |
| ABS-Like Resin 3.0 | 2.0 s | 25 s | 1 | 15 |
| 16K Standard, general preset | 2.5 s | 20 s | 1 | 15 |
| 16K Standard, orange-red | 2.8 s | 20 s | 1 | 15 |

Each also has a 0.03 mm preset in this installation. The complete profiles contain much more than exposure: temperature, motion stages, rest times, intelligent-mode flags, shrinkage compensation, and temperature-related coefficients. Do not infer undocumented formulas from coefficient names.

Represent printer configuration, resin identity, print recipe, support recipe, and personal calibration as separate records. Key recipes by printer/firmware compatibility, resin revision and color, layer height, temperature, film, and quality mode. Store units explicitly, especially mm/s versus mm/min. Freeze the effective settings into each saved project/export so an update cannot silently alter an old job.

Show Manufacturer baseline, Imported, and User calibrated status with dates and provenance. Updates present a diff and do not overwrite overrides. Provide exposure coupons, dimensional checks, and support-contact tests. Use ordinary calibration prints first; native RERF behavior requires separate verification. Record actual outcomes and allow rollback. Color, temperature, film wear, and lot changes are reasons to recheck a recipe.

**10. Wireless delivery**

Build and validate LAN support in stages: identify the P1 and firmware; establish status communication; upload a known-good file; verify completion and remote listing; then expose a distinct start-print action. Manual IP entry is a reliable first connection method; add discovery once its behavior is verified.

The protocol reference reports legacy TLS behavior and single-client constraints. Confirm those on the user's firmware, isolate any necessary compatibility handling to this printer adapter, and evaluate device certificate pinning instead of weakening application-wide TLS. Avoid competing reconnect loops with Workshop or the second Mac. Do not blindly retry a start command after an ambiguous response; query printer state first.

Run golden-file and disconnect/error tests. Transfer completion is not print completion. Keep USB `.pp1` export as a supported alternative while wireless work proceeds, and do not claim wireless completion until upload and status have worked on the actual P1. Camera/cloud features are not required.

**11. Implementation sequence and completion gates**

| Phase | Deliverable | Gate to proceed |
|---|---|---|
| 0 — Compatibility proof | Read-only profile importer, arm64 engine/codec feasibility, known-good PP1 inspection, small asymmetric calibration export, LAN spike | Resolve coordinate/mask semantics; confirm required settings survive export; demonstrate a small physical print and local transfer with the user |
| 1 — Native workspace | Xcode app, Metal viewport, STL/OBJ import, Blender controls, transforms, save/reopen/undo, initial GitHub release workflow and Sparkle integration | Representative large model navigates smoothly; dimensions and document round-trip are correct; two signed test versions exercise an actual app update |
| 2 — Support workflow | Automatic SLA supports, direct contacts, add/block painting, background jobs | Painting latency targets measured; manual edits survive regeneration; support regression fixtures pass |
| 3 — End-to-end printing | Profile selection, full-resolution slicing, decoded PP1 preview, issue navigation, export and LAN delivery | Repeated successful P1 prints for agreed fixtures and priority materials; error/reconnect cases verified |
| 4 — Broader model preparation | FBX, STEP, 3MF, arrangement, orientation candidates, hollowing and drains | Unit/assembly fixtures, non-overlap checks, cavity validation, print tests |
| 5 — Release hardening | M4/M5 tuning, recovery, signed/notarized packaging, Sparkle update regression checks, source/build docs, dependency notices | Fresh-machine arm64 installation and update work; no external development tools required; private release checks pass |

Phase 0 investigates the hardest risks before substantial UI investment. The first genuinely useful milestone is an STL/OBJ part that can be edited and painted smoothly, inspected as a real PP1, and printed successfully. The requested feature-complete version includes the later import and preparation phases as well.

This is a substantial desktop/geometry project: plan for a staged prototype and a multi-month reliability effort, not a polished replacement in a few days. Set calendar estimates after Phase 0 measures build integration, export compatibility, and firmware behavior. Physical print cycles and feedback will remain part of the schedule.

**12. Immediate next implementation task**

Create the Git repository structure and native app/worker skeleton, connect the chosen private GitHub remote, capture a small provenance-aware summary of the installed P1 profiles, and build the compatibility fixtures. Include the release scripts and Sparkle configuration early. In the same first milestone, get a real STL into the Metal viewport with Blender navigation and instrument frame time. Keep early commits small enough to review and benchmark. Do not start by building every toolbar or inventing a support engine from scratch.

The only outstanding product preferences are input-device/keymap details and the typical model workload; both can use sensible defaults until clarified. Firmware and known-good files are needed when hardware compatibility testing begins.

**13. Git, private GitHub, and Sparkle releases**

Git is the source of truth for code, build configuration, reviewed profiles, and small test fixtures. Dropbox remains the current folder location. Use feature branches, meaningful commits, and tagged versions; push work to the private GitHub remote. Exclude DerivedData, build output, slice caches, credentials, signing keys, and large personal print models. Store build and runtime caches outside Dropbox. Use Git LFS only for selected large fixtures if needed, and put application installers in GitHub Releases rather than Git history.

Keep the working project and its Git repository in this Dropbox folder, as explicitly requested. Dropbox provides folder synchronization; Git provides version history, branches, and pushes to the private GitHub remote. Do not relocate the project or recommend separate clones outside Dropbox. When switching Macs, finish Git operations and let Dropbox finish syncing before continuing work on the other Mac. A `.gitignore` does not control what Dropbox syncs.

Add [Sparkle 2 through Swift Package Manager](https://sparkle-project.org/documentation/), pin the dependency, and include Check for Updates plus automatic-update preferences. Use stable and opt-in beta feeds, monotonically increasing build numbers, release notes, minimum macOS requirements, and signed update archives. Enable background checks/downloads and install at a safe quit/relaunch point; defer relaunch during unsaved editing, slicing, or printer transfer/control operations. Test that the adapter reconnects and recovers state after updating.

Proposed release pipeline:

1. A version tag triggers a GitHub Actions macOS build from the exact tagged commit and pinned dependencies.
2. Run appropriate engine, export, and application checks; archive the arm64 app and bundled workers.
3. Sign nested executables/frameworks and the application with Developer ID, notarize, and staple the app. Package the final app as an update ZIP and optionally a DMG for initial installation.
4. Sign the final update archive with Sparkle's EdDSA key; generate the appcast and release notes using the pinned Sparkle tools. Use signed feeds where supported by the selected version. Never modify an archive after signing it.
5. Upload verified artifacts, checksums, and matching source/build information to a draft private GitHub Release. Promote the release through an explicit release workflow, then update the appropriate feed only after its referenced assets are available. Ordinary pushes run CI without publishing updates.

Apple signing/notarization credentials and the Sparkle private signing key stay in protected CI secrets and/or the local Keychain, with a separate secure backup. The app contains Sparkle's public verification key. Keep a stable bundle identifier and signing identity across updates. Initial development can use local builds while release credentials are configured; signed distribution is a milestone requirement.

Private source and private downloads are separate decisions. Default to both remaining private. [GitHub's release-asset API requires authentication for private assets](https://docs.github.com/en/rest/releases/assets?apiVersion=2022-11-28), so an ordinary public Sparkle feed pointing at private browser-download URLs is insufficient.

For the initial two-Mac setup, prototype an authenticated update path using a user-provided, repository-scoped read-only token stored in each Mac's Keychain. Resolve release/appcast assets through GitHub's API and integrate with Sparkle's request/delegate hooks. Verify authentication for the feed, release notes, archives, redirects, and any enabled delta downloads. Handle expired/revoked tokens and both streamed and redirected downloads; do not persist temporary signed redirect URLs as permanent appcast URLs. Scope authorization headers to the intended GitHub endpoint and never ship a shared repository token in the binary or URL. Treat this as an early integration test, not an assumption that stock Sparkle can read private GitHub Releases without adaptation.

If public downloads are wanted later, an explicitly authorized public distribution repository or HTTPS feed can simplify updates while the development repository stays private. When distributing AGPL-derived builds, provide corresponding source and license notices to recipients as required; repository visibility alone does not determine those obligations. Do not make code or release assets public as an incidental part of updater setup.

Release acceptance checks include updating version A to B on both Macs, invalid-signature rejection, revoked credentials, interrupted downloads, beta/stable selection, saved-project preservation, and safe installation deferral during active work. Keep old releases available for deliberate manual recovery and make document migrations versioned and recoverable.

Implementation inputs still needed: Apple Developer signing/notarization access and the private update-feed credentials. The private GitHub repository is established at robbietilton/Resinroom. Do not request secrets in chat; configure them through Keychain or GitHub Secrets. No releases have been published.
