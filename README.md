# Resinroom

A native Apple-silicon macOS resin slicer being developed for the Anycubic Photon P1. The checkout stays in Dropbox and Git; see [PROGRESS.md](PROGRESS.md) for verified checkpoints and [PLAN.md](PLAN.md) for the roadmap.

Prepare supports STL/OBJ/FBX/STEP import, orbit/pan/zoom, single and drag-box selection, group transforms, arrangement, generated supports, and project save/open with undo/redo and recovery. Preview automatically slices the plate with split, 2D and clipped 3D modes, layer scrubbing, island overlays, and approximate time/resin/cost estimates. Device currently reads LAN printer status. Full-resolution PP1 export uses an existing Workshop file as its printer/settings template.

Support painting and wireless job upload are not implemented. Device includes LAN print telemetry, explicitly requested pause/resume/stop, and opt-in native camera viewing; these new control/camera paths are implemented and offline-tested, with live P1 validation pending. Generated supports have not been validated in physical prints. Current interactive island analysis uses display-resolution rasters and is not a print-success guarantee. Imported Workshop resin profiles are uncalibrated baselines.

## Import models

Use Import model, drop one or more model files anywhere in the app window, or drop files onto the Dock icon. The app adds models to the current plate and opens Prepare. Each file becomes one selectable part, with its internal mesh/assembly placements baked into that part.

- **STL / OBJ:** choose source units before import.
- **FBX:** binary/ASCII meshes, polygons, instances and node transforms; embedded units and axes convert to millimetres/Z-up. Animation is ignored; source mesh geometry is imported. Textures/materials and external referenced files are not loaded.
- **STEP / STP:** supported B-rep solids/shells and assemblies are tessellated at a target 0.02 mm tolerance. Embedded SI and conversion-based units are respected. Analytic and supported NURBS surfaces use Truck's CAD tessellator. Unsupported or unmeshed faces report an error rather than knowingly returning a partial shell. Mixed length-unit contexts, non-radian angular units, and STEP files without supported physical units currently report an error.

Imports run sequentially; multiple STL/OBJ files receive individual unit prompts. Cancelling an active import cancels the remaining queue. Files are limited to 256 MB and converted geometry to five million triangles. The FBX/STEP worker has a 65-second wall timeout and can be cancelled. Arrange can lay out separately imported parts after import.

## Supports

Every object has its own supports, which update live. New objects start with supports on, at the level last used; duplicates copy their source. The Supports panel edits the selection. With several selected, values that differ show Mixed and a change applies to that value on each of them.

Automatic supports go straight up to flat undersides. On slopes, most tips lean up to 45° to meet the surface more squarely, so every level reaches the same surfaces, and faces within 10° of vertical get no automatic supports; supports under a part's lowest points and other heavily loaded ones stay straight. **Share pillars**, on by default, lets nearby tall supports join one thicker pillar, which uses less resin. Contact points don't change. Added supports and supports under a part's lowest points keep their own. Choose **Light**, **Medium** or **Heavy** to set contact density and size. Individual values are shown below them; editing one shows Custom. Levels are starting points that have not been validated in physical prints.

Supported objects can have different lift heights; objects with supports turned off stay on the physical plate. Nearby objects with different settings are planned separately and treated as collision blockers, so they don't share a raft. If their supports collide, separate the parts or use Apply to all.

The level on each Supports row is a menu: pick Light, Medium or Heavy, or **More Settings…** for the individual values. Selecting Supports adds four tools to the floating tools at the top of the viewport, which change where supports go on one part:

The panel has four icons, with names on hover:

- **Add**: click any surface that faces down or to the side. The tip leans over to meet the surface, up to 45° from vertical, or goes straight up to a flat underside. Added supports stay, even at another level or inside a no-support area.
- **Remove**: click a support to delete it. The planner won't put it back.
- **Paint more**: drag over an area to get about twice as many supports there.
- **Paint none**: drag over an area to keep supports off it.

**OK** (Return) keeps your changes and **Cancel** (Esc) restores the part as it was when you opened Edit Supports. Adding or removing shows immediately and leaves the other supports where they are. Hold Shift while painting to erase, and use **Clear Custom Edits**, which appears under Edit Supports once a selected part has changes, to clear them. Hold Option to orbit while the tool is active. Changes are saved on the part and follow it through moves, rotations and scaling. Removing or blocking supports is always allowed: the panel warns if it leaves an overhang or a starting island without support, or if an added support can't be built. These warnings are geometric and have not been checked in physical prints.

The panel on the left lists every part with its steps, like layers and their effects. Each row has an eye to hide or show it. Double-click a part's name to rename it, and right-click any row for its actions. Click a step to open its settings over the model. The bar at the bottom imports, duplicates and adds a step; the trash deletes the selected step, or the selected parts when no step is selected. Supports can only be hidden, not deleted. They never change the imported model, so turning one off or deleting it restores the original:

- **Hollow**: makes the part a shell with the wall thickness you choose. The cavity gets its own supports, and it needs a hole near its lowest point or it can act as a suction cup.
- **Holes**: click **Edit Holes**, then click the part to add a hole at the size you've set, or click a hole to remove it. A hole goes through the wall to the first open space, which in a solid part means right through.

A hole only vents the part once it has printed, so put it near the lowest point of a cavity.

**Auto-prepare** remains a whole-plate operation: it gives all visible objects one newly chosen set of support settings. Undo restores the previous settings.

## Auto-prepare

In Prepare, **Auto-prepare** sits at the bottom of the parts panel. It searches orientations, packs with support clearance and generates supports. Anchors, stabilization, growth reinforcement and ordinary overhang coverage have different local tip/stem sizes; the panel reports their distribution and actual tip range. Its numeric fields are baseline values. Light/Normal/Heavy retain uniform geometry. Saved recipes without the new algorithm key retain their previous uniform mode until explicitly regenerated as Adaptive. Model scale and resin/exposure settings stay unchanged. Success is one undo step; failure/cancellation leaves the plate unchanged.

Orientation search evaluates72 candidates, refines the best12 using cross-sections, keeps compact alternatives and checks up to8 distinct layouts for support feasibility. It compares up to3 valid layouts using geometric orientation scores plus estimated generated support volume. Arrange first preserves orientations; when placement fails it tries rotations, with configured support-pad clearance.

Adaptive analysis streams slices at the chosen layer height with0.5mm XY sampling; suspicious combined model/support starts receive0.05mm local refinement and a bounded repair attempt. This is geometric analysis, not calibrated peel-force simulation or whole-plate native-resolution certification. Inspect Preview; physical calibration, cosmetic-face constraints, suction/drainage detection and shared-branch routing remain pending. See [the support design and implementation status](SUPPORTS_RESEARCH.md). Adaptive surface reach follows a sampled topology graph, with coverage-driven contact selection and redundant ordinary-contact pruning. Prepare and Preview flag unreached regions; Preview provides layer/X/Y links. Auto-prepare prefers complete sampled coverage but can return an explicitly flagged layout when its straight-shaft router cannot reach every region. Review those warnings before printing.

## Build and test

Requires an Apple-silicon Mac, macOS 14+, Xcode with Swift 6 support, and a stable **Rust toolchain for building** the model-import helper. End users need no Rust, Homebrew, Blender, CAD application, Rosetta, or separate slicer: the signed arm64 helper is bundled in the app. The helper uses pinned ufbx and Truck dependencies, not Open CASCADE or a filament-slicer engine. License notices ship in `Contents/Resources/ThirdPartyNotices.txt`.

```sh
bash Scripts/test.sh
bash Scripts/build.sh
swift Scripts/check-shader.swift
swift Scripts/check-gizmo.swift
swift Scripts/check-relative-mouse.swift
bash Scripts/relaunch.sh
```

The Xcode target also builds/copies the helper automatically. `ImportHelper/Cargo.lock` pins dependencies; first build requires network access. Swift/Xcode caches live outside Dropbox under `$TMPDIR/Resinroom-build` and `$TMPDIR/Resinroom-tests`; Rust artifacts default to `/tmp/resinroom-import-build`. Optional `RESINROOM_BUILD_ROOT`, `RESINROOM_TEST_ROOT`, and `RESINROOM_IMPORT_BUILD_ROOT` override them. Tests locate the helper through `RESINROOM_IMPORT_HELPER`, set by `Scripts/test.sh`.

On this development machine, an isolated Rust toolchain is currently under `/private/tmp/resinroom-cargo` and `/private/tmp/resinroom-rustup`; the build script detects it. Install a normal stable Rust toolchain if those temporary directories have been removed.

`Scripts/run.sh` and `Scripts/relaunch.sh` close the running app, discard unsaved changes/recovery (the user's requested development workflow), update the signed runnable copy in `~/Applications/Resinroom.app`, register its model file types, and open it. Build artifacts stay outside Dropbox in the temporary build cache. Local signing is ad hoc. Sparkle/distribution signing and releases are not configured yet.

## Solid support pads

**Supports → Scraper edge** adds a gentle outward taper to each merged pad, keeping the upper support footprint and solid material beneath the stems. It defaults on and can be switched off for straight walls. No intentional perforations are generated; natural spaces between disconnected pad footprints remain. The density preset preserves this independent setting.

Each connected pad tapers around its own center. The edge is a bounded component taper, rather than a constant 45° local bevel. The 3D preview and printed cross-sections share that taper; the preview uses 32-sided circular tessellation and slicing uses analytic circles. Support material estimates include merged pad volume and approximate rods/braces. Removal and adhesion still require a physical print check.

## Controls and manual verification

The 3D viewport always uses geometric flat shading for imported models and support meshes. Lighting is derived from transformed triangle faces, ignoring authored or averaged shading normals. This reveals actual mesh facets; it does not change the model or sliced geometry.

**G / R / S** first select/arm Move / Rotate / Scale in Prepare without moving anything; its lower-left numeric panel is always visible with a selection. Press X/Y/Z while its panel is open to start directly on that axis (Shift+axis for a move/scale plane), or press the same tool key again for screen-space/uniform movement: move the mouse without holding a button, then click or Enter to confirm; Escape or right-click restores the starting setup. X/Y/Z lock a world axis, Shift+axis locks a move/scale plane, Ctrl snaps, and Shift while moving gives precision. Type numbers for exact values, e.g. G → X → 10 → Enter (10 mm), R → Z → 90 → Enter (degrees), S → S → 1.5 → Enter (factor). Backspace edits the typed value. Each confirmed operation is one undo step; focus loss cancels it. Toolbar gizmos remain. Tab cycles Move → Rotate → Scale (Shift+Tab reverses); selection works in every tool. Q/E tool shortcuts are removed; G/R/S use the two-stage panel/instant workflow. A bottom-right key legend follows the active Move/Rotate/Scale tool, including toolbar and Tab selection; X/Y/Z start constrained transforms directly from the active tool. During a modal transform, its G/R/S key releases the axis constraint back to screen space/uniform scale. Escape disarms an idle shortcut or cancels an active transform without hiding controls. The bottom-left panel stays visible for the active Move/Rotate/Scale tool, including during instant transforms and shows live movement deltas in mm, rotation angle in degrees, or per-axis scale factors; idle Scale controls provide X/Y/Z world-axis percentages (including retained stretching), with all transform numeric inputs kept in the lower-left panel rather than the top toolbar. The duplicate banner is removed. Idle numeric panel values commit on focus loss or Enter; multi-selection uses the group gizmo or instant transform. Tab cancels an unfinished modal before switching tools, and text fields keep normal Tab/typing behavior. Repeating the same axis unlocks it; local-axis/trackball modes and numeric expressions are not implemented.

Delete/Backspace removes selected parts in Prepare; ⌘D duplicates them into nearby available plate space. Copies keep size, orientation, height and group offsets, and become the selection. Existing parts stay put; no space means no changes. Placement reserves 5 mm between bounding-box envelopes and a 3 mm plate margin, including pad clearance when supports are enabled. Each operation is one undo step. Text fields retain normal editing behavior.

Hold-drag the orientation cube, Pan, or Zoom button to navigate using a hidden, captured cursor and relative mouse deltas, without screen-edge limits. Release or Escape ends capture; switching apps or closing the window also restores the cursor. Cube clicks still snap to faces and a Zoom click still zooms one step. The cursor remains at the pressed control during capture, so no cursor warping is needed.

Middle-drag or Option-left-drag orbits; Shift pans; wheel/pinch zooms. Drag the orientation cube to orbit or click a face to align. Camera buttons beneath it provide zoom/pan/focus/projection. Left-drag selects a box of parts, Shift adds, Escape cancels. Transform handles have priority over box selection. Numeric values apply on Return. Parts dipping below the plate lift back onto it when an edit finishes.

Move and Scale provide single-axis handles and filled colored plane rectangles (red = YZ, green = ZX, blue = XY). Move's center ring drags in the camera plane; Scale's compact white center ring scales uniformly. Rotation shows front-facing axis arcs and an outer white ring for rotation about the view axis. Scale constraints act on world axes, including rotated parts and groups. Shift snaps movement to 1 mm, rotation to 15°, and scale to 5% increments; Escape restores the selection's starting transforms. Each drag is one undo step. Numeric scale remains a uniform multiplier.

For gizmo verification, test each rectangle and axis on a rotated part, then a multi-part selection; check the excluded axes remain fixed, use Shift/Escape/Undo, save/reopen, and check Preview reflects the changed geometry. Below-plate edits still lift onto the plate when released.

After a build, manually test window and Dock drops (including a cold launch), a mixed-file batch, cancelling/skipping unit prompts, FBX scale/axes, and a representative STEP part/assembly. No computer-use automation or screen capture is part of this workflow.

## Device monitoring

Device shows the P1 camera (off initially), print progress, percentage, elapsed/remaining/total estimated time, printer status/temperature, and recent notifications. Missing telemetry stays unknown. Times use the printer’s reported minutes; total estimate is elapsed plus remaining. Pause/resume/stop refresh the current job and check its state/name before sending; controls wait for reported confirmation and never retry automatically. Stop asks for confirmation. The app never starts a print from Device.

Camera viewing sends the documented LAN start/stop-capture commands and decodes HTTP-FLV/H.264 using native AVFoundation/CoreMedia. It stops when you leave Device, switch printers, disconnect, or turn the toggle off. No FFmpeg dependency or recordings are used in the app. Camera/control compatibility still requires testing on the printer’s firmware. Protocol reference: [P1 LAN research](https://github.com/modrzew/hass-anycubic-photon-p1/blob/main/docs/protocol.md).

Offline checks: `swift Scripts/check-printer-controls.swift` captures outgoing commands without opening a connection. `swift Scripts/check-printer-camera.swift /path/to/fixture.flv` consumes a baseline H.264 FLV fixture without network/window access. A local fixture can be generated with `ffmpeg -f lavfi -i color=c=red:s=64x48:r=10 -t 0.5 -c:v libx264 -profile:v baseline -pix_fmt yuv420p -f flv /tmp/resinroom-camera-test.flv` (FFmpeg is a test-fixture tool only).

## Saved printers

Use the header printer menu to switch between saved printers, connect/disconnect, or choose **Add printer…**. **Manage printers…** opens **Resinroom → Settings… → Printers** (⌘,): name/model/IP/status, Use printer, Edit and Remove. Both Add entry points use the same setup sheet. Removal forgets a saved connection and does not cancel a print; removing the selected printer selects the next saved one when available. Settings and the workspace share one printer store/connection.

Keyboard shortcuts can be reassigned, cleared or restored in macOS Settings → Keyboard Shortcuts (⌘,). Bindings save across launches and update menu commands and viewport hints. Conflicting/reserved keys are rejected. Transform constraints, numeric entry, Enter/Escape and mouse gestures stay fixed. Settings → Updates shows the installed version and development notes, reserving update controls and public release notes for Sparkle. No Sparkle SDK, update feed or automatic download is connected yet.

Projects save as **.resin** files containing model geometry, transforms, material settings and support settings/enabled state. Use File → Open Project, double-click a project in Finder, or drop it onto the app window/Dock icon. Existing **.resinroom** projects remain readable; their next Save offers a new .resin file, leaving the original intact. Older projects without support fields load default support settings. Open one project at a time; model files can still be imported in batches. Printer credentials and connections are not embedded in projects.

Objects have an eye toggle: click once to hide/show, or drag across eye controls to paint the same visibility state across multiple objects in one undo step. Hidden objects remain in the list and .resin project, but are excluded from the viewport/picking, support generation, Preview/model checks, slicing and PP1 export. Arrange/Auto-prepare affect visible objects and preserve hidden ones. Older projects without visibility data open with all objects visible.

The reset arrow at the top-right of the transform panel resets the active tool in one undo step: Move centers/drops the selected group, Rotate restores zero angles, and Scale restores imported size/shape (100%). Rotation and scale keep geometric centers where possible and correct below-plate intersections. Hidden objects are excluded.
