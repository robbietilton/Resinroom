# Resinroom progress and handoff

Updated: 2026-10-28 (America/Los_Angeles).

## Current ownership

The first offline workspace checkpoint is ready for user testing. No background agent task is running. The user uses Claude Desktop and wants these shared handoff files; no separate Claude process is required. Check Git status before resuming, and do not overwrite another contributor's uncommitted work.

## Constraints

- The user confirmed the printer is idle and authorized hardware testing on 2026-10-28. Check current device state before uploads/control; no computer use remains the preference.
- Repository and working files stay in Dropbox/Tools/Resinroom.
- Private remote: https://github.com/robbietilton/Resinroom.
- Apple silicon, single-vat P1. Main Mac M5 Pro/64 GB; secondary M4/16 GB.
- GitHub Releases and Sparkle are planned; no signing keys or update feed configured yet.
- No computer-use tools, UI automation, or screen capture. Use terminal builds/tests and let the user test the app. Keep responses and tool output concise to conserve usage.

## Completed before implementation

- Research and architecture in `PLAN.md`.
- Private GitHub remote connected; planning checkpoint pushed.
- Local Workshop 4.2.1 profiles inspected read-only: 42 presets/21 resin identifiers. Pixel-size and material-setting discrepancies recorded in the plan.

## Current checkpoint

- [x] Native Xcode app and reusable Swift geometry package.
- [x] Metal build plate, Blender navigation, mesh selection and transforms implemented.
- [x] Offline STL/OBJ import with explicit unit selection.
- [x] Versioned save/reopen and undo/redo implemented.
- [x] Nine geometry/import/document tests pass; arm64 Xcode Debug app build passes.
- [x] Grid fix: replace separate line geometry with a derivative-antialiased grid in the plate shader; adapt camera clip planes to preserve depth precision.
- [x] Rename GitHub repository (still private), Dropbox folder, app, Xcode scheme/project, Swift package/modules, bundle identifier, document extension, scripts, and documentation to Resinroom.
- [x] Metal shader and render pipeline compile without launching the app or controlling the UI.
- [x] Shared handoff and manual test instructions recorded.
- [ ] User visual confirmation of the grid fix and editing workflow.

Validation on 2026-10-28 after the rename/grid change:

- `bash Scripts/test.sh`: 9 tests, 0 failures (STL ASCII/binary, explicit units, invalid/truncated geometry, concave OBJ/negative indices, transformed bounds, project round-trip/version/ID/scale validation).
- `bash Scripts/build.sh`: arm64 Debug build succeeded with Xcode 27.1. Xcode emits a harmless AppIntents metadata notice because this app does not use AppIntents.
- `swift Scripts/check-shader.swift`: actual embedded Metal shader and render pipeline compile successfully; no app launch, UI automation, or screen capture.
- Old-name text and filename scan: no matches in the checkout (Git history is preserved).

Build output defaults to `$TMPDIR/Resinroom-build/Build/Products/Debug/Resinroom.app`; test caches to `$TMPDIR/Resinroom-tests`. These are outside Dropbox. Build and test logs from this checkpoint are `/private/tmp/resinroom-build.log` and `/private/tmp/resinroom-tests.log`. `bash Scripts/run.sh` opens the built app when the user chooses to run it. The app has not been relaunched by the agent after the user's request to avoid computer use. No printer access occurred.

The preceding session hit its usage limit after the grid source change, before validation or committing implementation. This session completed the build, tests, shader check, naming changes, and handoff. UI-capture smoke scaffolding was removed; manual validation remains with the user.

## Manual test requested

1. Quit the previous prototype, then run `bash Scripts/run.sh` from this folder (or run the Resinroom scheme in Xcode).
2. Orbit and zoom the empty plate at shallow angles. Grid lines should stay continuous; far-away subpixel lines intentionally fade smoothly.
3. Add the sample/import an STL or OBJ, transform it, duplicate, undo/redo, save, and reopen a `.resinroom` project.

## Known limits of this checkpoint

- STL/OBJ only. OBJ groups are combined; import units are explicit. No mesh repair/full topology validation yet.
- Five-million-triangle / 256 MB import ceiling; 512 MB project-open ceiling. Large-model performance has not been benchmarked.
- Picking is exact triangle traversal in a background task, not BVH accelerated. Initial GPU buffer construction still occurs on the main actor and needs profiling.
- Inspector numeric transforms are implemented; G/R/S modal transforms, gizmos are not. Basic bounding-box arrangement is now implemented; polygon nesting and locked parts remain future work.
- JSON project format version 1 stores geometry inline. Autosave/recovery and extensive window-close behavior tests are still needed.
- No support generation/painting, slicing, PP1 codec, material-profile UI, printer adapter, Sparkle integration, notarization, or GitHub release automation yet.
- The nominal viewport plate dimensions do not resolve the printer calibration discrepancies in `PLAN.md`.

## Next after this checkpoint

1. Address the user's manual test feedback; test unsaved-close behavior and document recovery before substantial data is entrusted to the prototype.
2. Benchmark representative large meshes and improve importer/render memory limits.
3. Integrate a pinned PrusaSlicer SLA worker; establish a tested job/cancellation protocol.
4. Add supports and surface annotations before painting UI claims functionality.
5. Verify PP1 codecs using local known-good files only.
6. Configure Sparkle/signing once identity, credentials, and private-feed authentication are available.

## Hardware tasks deferred

Firmware query, LAN discovery/handshake, file upload, and physical calibration remain unstarted. Do not use a passing UI build as evidence of print compatibility.

## Resume instructions

Read `AGENTS.md`, inspect `git status` and recent commits, then run the build/test commands documented in README. Reconcile any uncommitted changes before editing. Update this file before ending each implementation session.

## Arrangement checkpoint — 2026-10-28

Implemented deterministic shelf arrangement using transformed bounding boxes, 5 mm part spacing and 3 mm edge margins. Preserves rotation, scale, object identity and geometry, drops parts to the plate, and centers the packed layout. Runs in a background task and applies as one undo action; failure leaves the layout unchanged. No-fit means this conservative heuristic found no placement, not proof that optimal packing is impossible. Support/raft envelopes are not available yet. Validation: `bash Scripts/test.sh` passes 13 tests; `bash Scripts/build.sh` succeeds. User test: add several samples or duplicate a model, click Arrange, inspect spacing, then Undo/Redo. No printer connection attempted in this checkpoint.
