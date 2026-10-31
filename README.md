# Resinroom

A native macOS resin slicer for the Anycubic Photon P1, designed for Apple silicon and responsive model preparation.

The first offline workspace is implemented: a native Metal viewport, STL/OBJ import with explicit units, selection, numeric transforms, duplicate/delete, center/drop-to-plate, undo/redo, and versioned project save/open. See [PROGRESS.md](PROGRESS.md) for tested status and next tasks, and [PLAN.md](PLAN.md) for the full roadmap.

Supports, painting, slicing, PP1 output, other import formats, and printer connections are not implemented yet. This app does not communicate with the printer.

The inspector now includes Mesh checks and Material. Mesh checks report boundary/non-manifold edges, winding conflicts, and connected shells using exact-coordinate welding (up to one million triangles). These are connectivity checks, not a printability guarantee or automatic repair. The material dropdown automatically reads the installed P1 library at launch without opening Workshop or connecting to a printer. The four priority resin families appear first. Selecting a material saves its values, source hash/version, and full original preset with the project; the values remain uncalibrated baselines.

## Build and test

Requires an Apple silicon Mac, macOS 14 or later, and Xcode with Swift 6 support. The current checkpoint has no third-party package dependencies.

```sh
bash Scripts/test.sh
bash Scripts/build.sh
swift Scripts/check-shader.swift
bash Scripts/run.sh
```

After rebuilding, `bash Scripts/relaunch.sh` gracefully quits the running app and opens the new build. Unsaved-change dialogs are respected; the script never force-quits.

Alternatively, open `Resinroom.xcodeproj`, select the Resinroom scheme and My Mac, and run. The scripts keep build/test output outside Dropbox in `$TMPDIR/Resinroom-build` and `$TMPDIR/Resinroom-tests`; optional `RESINROOM_BUILD_ROOT` and `RESINROOM_TEST_ROOT` override these locations. Local builds use ad-hoc signing, not distribution signing.

## Manual checks

Quit the previous app before running a rebuilt version. Check the plate grid while zooming and orbiting, including shallow angles. Then try a sample or import an STL/OBJ, change its transform, duplicate it, undo/redo, and save/reopen a `.resinroom` project.

Middle-drag or Option-left-drag orbits; Shift with those gestures pans; wheel/pinch or Ctrl-middle-drag zooms. `.` frames the selection; `1`, `3`, `7`, and `5` select front, right, top, and perspective/orthographic views while the viewport has focus. Numeric inspector fields apply together with Apply transform. Arrange packs all parts with 5 mm spacing and 3 mm edge margins, preserves orientation, and drops parts to the plate. Undo reverses the entire arrangement. G/R/S modal transforms and gizmos are planned.

For this checkpoint, imports are limited to 256 MB / five million triangles, and project opens to 512 MB. OBJ groups are currently combined into one part, material appearance is ignored, and project geometry is stored in JSON. Mesh repair, full topology validation, a picking BVH, and large-model performance benchmarks are future work. Existing prototype projects with the old file extension can be renamed to `.resinroom`; the JSON schema remains version 1.

The user tests the UI manually; contributors must not use computer-use tools, UI automation, or screen capture. Shared handoff instructions are in `AGENTS.md` and `CLAUDE.md`.

## Planned workflow

- Import STL, OBJ, FBX, STEP, and 3MF models.
- Transform, orient, and arrange parts using Blender-style viewport navigation.
- Generate supports and paint support additions or exclusions without blocking interaction.
- Slice, inspect the exported layers, and transfer jobs to the printer over the local network.
- Manage material profiles with source history and personal calibration.

The initial target is single-vat Photon P1 printing on M4 and M5 Pro Macs. The UI uses SwiftUI/AppKit and Metal. A C++ resin engine based on a verified SLA-capable PrusaSlicer release is planned.

## Development and distribution

The working folder and Git repository stay in Dropbox. Git history is pushed to the private [Resinroom repository](https://github.com/robbietilton/Resinroom). Finish Git operations and allow Dropbox to sync before switching Macs.

Signed and notarized builds will be distributed through GitHub Releases, with Sparkle automatic updates. The private update authentication path will be verified before release.

The intended direction is open source. The plan recommends AGPL-compatible licensing to support the proposed engine dependencies; the exact license and dependency notices will be established when those dependencies are integrated. The GitHub repository remains private unless explicitly changed by its owner.

Build output, credentials, personal models, and generated print jobs are excluded from Git. Use `LocalModels/` and `PrintJobs/` for local assets; reviewed, redistributable test fixtures can be tracked separately.


## Workspace tabs

Prepare contains importing, model placement, arrangement, support settings/editing, printer/resin properties, and the 3D support preview. Preview automatically slices the current plate and lets you scrub its layers with previous/next, a slider, or exact layer entry. It uses the selected material layer height and Generate supports setting; layers are rendered on demand at display resolution. No file/template/import/save step is needed. Full-resolution PP1 export remains a separate action. Existing print files can still be inspected through File → Open Print File. Model checks and current-layer warnings are shown alongside the preview.

Current slice checks detect empty layers, screen-edge exposure, and decode failures; island and cavity checks remain to implement. Device currently contains printer management and read-only live status. Pause/stop/resume and camera viewing belong in Device and remain to implement; no nonfunctional controls are presented as working.

The viewport camera cube in the top-right follows your orientation: drag to orbit, click a face for an orthographic view, or right-click for all six directions. It preserves the camera target and zoom. Home, frame-selected, and perspective/orthographic controls are to its left.


Preview now offers Split (default), Slice, and 3D Slice, all driven by the same layer scrubber. The 3D viewport cuts through the model at the selected layer and shows the current cross-section; detected islands are red. Whole-stack checks and volume estimation run in the background with bounded layer memory. Estimated time is based on material exposure/motion settings; enter USD per litre for material cost. Estimates exclude warmup/handling.

Island analysis currently runs at display resolution. It detects disconnected exposure regions between adjacent layers but cannot certify a successful print or resolve every thin contact. Full-resolution validation and cavity/strength checks are future work. Send to printer is styled in the header but disabled until wireless transfer is implemented; use File → Export Print File for full-resolution output.

Support raft previews use a unioned 2D footprint extruded into one surface, preventing coplanar overlapping-base flicker. Print layers independently union the analytic support cross-sections; a 3D Boolean is unnecessary for this raster output. The Prepare printer header shows live connection/print status beside its name.
