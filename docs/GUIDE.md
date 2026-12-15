# Resinroom user guide

The full reference. For an overview, see the [README](../README.md).

## Import models

Use Import model, drop one or more model files anywhere in the app window, or drop files onto the Dock icon. The app adds models to the current plate and opens Prepare. Each file becomes one selectable part, with its internal mesh/assembly placements baked into that part.

- **STL / OBJ:** choose source units before import.
- **FBX:** binary/ASCII meshes, polygons, instances and node transforms; embedded units and axes convert to millimetres/Z-up. Animation is ignored; source mesh geometry is imported. Textures/materials and external referenced files are not loaded.
- **STEP / STP:** supported B-rep solids/shells and assemblies are tessellated at a target 0.02 mm tolerance. Embedded SI and conversion-based units are respected. Analytic and supported NURBS surfaces use Truck's CAD tessellator. Unsupported or unmeshed faces report an error rather than knowingly returning a partial shell. Mixed length-unit contexts, non-radian angular units, and STEP files without supported physical units currently report an error.

Imports run sequentially; multiple STL/OBJ files receive individual unit prompts. Cancelling an active import cancels the remaining queue. Files are limited to 256 MB and converted geometry to five million triangles. The FBX/STEP worker has a 65-second wall timeout and can be cancelled. Arrange can lay out separately imported parts after import.

## Supports

Every object has its own supports, which update live. New objects start with supports on, at the level last used; duplicates copy their source. The Supports panel edits the selection. With several selected, values that differ show Mixed and a change applies to that value on each of them.

Automatic supports go straight up to flat undersides. On slopes, most tips lean up to 45° to meet the surface more squarely, so every level reaches the same surfaces, and faces within 10° of vertical get no automatic supports; supports under a part's lowest points and other heavily loaded ones stay straight. Pillars stand on an even, braced **Lattice** grid that crushes and snaps off easily; **Lattice size** under Advanced sets how far apart they are. Choose **Light**, **Medium** or **Heavy** to set contact density and size. Individual values are shown below them; editing one shows Custom. Levels are starting points, tuned so far on Photon P1 test prints.

Supported objects can have different lift heights; objects with supports turned off stay on the physical plate. Nearby objects with different settings are planned separately and treated as collision blockers, so they don't share a raft. If their supports collide, separate the parts or use Apply to all.

**Edit Supports** (at the bottom of the Supports section in the left panel) changes where supports go on one part:

The panel has four icons, with names on hover:

- **Add**: click any surface that faces down or to the side. The tip leans over to meet the surface, up to 45° from vertical, or goes straight up to a flat underside. Added supports stay, even at another level or inside a no-support area.
- **Remove**: click a support to delete it. The planner won't put it back.
- **Paint more**: drag over an area to get more supports there, including on side walls, which get none otherwise.
- **Paint none**: drag over an area to keep supports off it.

**OK** (Return) keeps your changes and **Cancel** (Esc) restores the part as it was when you opened Edit Supports. Adding or removing shows immediately and leaves the other supports where they are. Hold Shift while painting to erase, and use **Clear Custom Edits**, which appears under Edit Supports once a selected part has changes, to clear them. Hold Option to orbit while the tool is active. Changes are saved on the part and follow it through moves, rotations and scaling. Removing or blocking supports is always allowed: the panel warns if it leaves an overhang or a starting island without support, or if an added support can't be built. These warnings are geometric and have not been checked in physical prints.

The **+** at the bottom of the left panel adds optional steps to a part, and the trash icon deletes the selected one (click a step to select it). They never change the imported model, so turning one off or deleting it restores the original:

- **Hollow**: makes the part a shell with the wall thickness you choose. The cavity gets its own supports, and it needs a hole near its lowest point or it can act as a suction cup.
- **Holes**: click **Edit Holes**, then click the part to add a hole at the size you've set, or click a hole to remove it. A hole goes through the wall to the first open space, which in a solid part means right through.

A hole only vents the part once it has printed, so put it near the lowest point of a cavity.

**Auto-prepare** remains a whole-plate operation: it gives all visible objects one newly chosen set of support settings. Undo restores the previous settings.

## Auto-prepare

In Prepare, **Auto-prepare** sits immediately to the right of Arrange. It searches orientations, packs with support clearance and generates supports. Anchors, stabilization, growth reinforcement and ordinary overhang coverage have different local tip/stem sizes; the panel reports their distribution and actual tip range. Its numeric fields are baseline values. Light/Normal/Heavy retain uniform geometry. Model scale and resin/exposure settings stay unchanged. Success is one undo step; failure/cancellation leaves the plate unchanged.

Orientation search evaluates 72 candidates, refines the best 12 using cross-sections, keeps compact alternatives and checks up to 8 distinct layouts for support feasibility. It compares up to 3 valid layouts using geometric orientation scores plus estimated generated support volume. Arrange first preserves orientations; when placement fails it tries rotations, with configured support-pad clearance.

Adaptive analysis streams slices at the chosen layer height with 0.5 mm XY sampling; suspicious combined model/support starts receive 0.05 mm local refinement and a bounded repair attempt. This is geometric analysis, not calibrated peel-force simulation or whole-plate native-resolution certification. Inspect Preview; physical calibration, cosmetic-face constraints, suction/drainage detection and shared-branch routing remain pending. See [the support design and implementation status](../SUPPORTS_RESEARCH.md). Adaptive surface reach follows a sampled topology graph, with coverage-driven contact selection and redundant ordinary-contact pruning. Prepare and Preview flag unreached regions; Preview provides layer/X/Y links. Auto-prepare prefers complete sampled coverage but can return an explicitly flagged layout when its straight-shaft router cannot reach every region. Review those warnings before printing.

## Solid support pads

**Supports → Scraper edge** adds a gentle outward taper to each merged pad, keeping the upper support footprint and solid material beneath the stems. It defaults on and can be switched off for straight walls. No intentional perforations are generated; natural spaces between disconnected pad footprints remain. The density preset preserves this independent setting.

Each connected pad tapers around its own center. The edge is a bounded component taper, rather than a constant 45° local bevel. The 3D preview and printed cross-sections share that taper; the preview uses 32-sided circular tessellation and slicing uses analytic circles. Support material estimates include merged pad volume and approximate rods/braces. Removal and adhesion still require a physical print check.

## Controls

The 3D viewport always uses geometric flat shading for imported models and support meshes. Lighting is derived from transformed triangle faces, ignoring authored or averaged shading normals. This reveals actual mesh facets; it does not change the model or sliced geometry.

**G / R / S** first select/arm Move / Rotate / Scale in Prepare without moving anything; its lower-left numeric panel is always visible with a selection. Press X/Y/Z while its panel is open to start directly on that axis (Shift+axis for a move/scale plane), or press the same tool key again for screen-space/uniform movement: move the mouse without holding a button, then click or Enter to confirm; Escape or right-click restores the starting setup. X/Y/Z lock a world axis, Shift+axis locks a move/scale plane, Ctrl snaps (1 mm, 5°, 5%), and Shift while moving gives precision. Type numbers for exact values, e.g. G → X → 10 → Enter (10 mm), R → Z → 90 → Enter (degrees), S → S → 1.5 → Enter (factor). Backspace edits the typed value. Each confirmed operation is one undo step; focus loss cancels it. Toolbar gizmos remain. Tab cycles Move → Rotate → Scale (Shift+Tab reverses); selection works in every tool. Q/E tool shortcuts are removed; G/R/S use the two-stage panel/instant workflow. A bottom-right key legend follows the active Move/Rotate/Scale tool, including toolbar and Tab selection; X/Y/Z start constrained transforms directly from the active tool. During a modal transform, its G/R/S key releases the axis constraint back to screen space/uniform scale. Escape disarms an idle shortcut or cancels an active transform without hiding controls. The bottom-left panel stays visible for the active Move/Rotate/Scale tool, including during instant transforms and shows live movement deltas in mm, rotation angle in degrees, or per-axis scale factors; idle Scale controls provide X/Y/Z world-axis percentages (including retained stretching), with all transform numeric inputs kept in the lower-left panel rather than the top toolbar. The duplicate banner is removed. Idle numeric panel values commit on focus loss or Enter; multi-selection uses the group gizmo or instant transform. Tab cancels an unfinished modal before switching tools, and text fields keep normal Tab/typing behavior. Repeating the same axis unlocks it. Number fields accept arithmetic such as `180-10`. The switch after the X/Y/Z boxes (or `,`) flips the gizmo between Global and Local axes.

Delete/Backspace removes selected parts in Prepare; ⌘D duplicates them into nearby available plate space. Copies keep size, orientation, height and group offsets, and become the selection. Existing parts stay put; no space means no changes. Placement reserves 5 mm between bounding-box envelopes and a 3 mm plate margin, including pad clearance when supports are enabled. Each operation is one undo step. Text fields retain normal editing behavior.

Hold-drag the orientation cube, Pan, or Zoom button to navigate using a hidden, captured cursor and relative mouse deltas, without screen-edge limits. Release or Escape ends capture; switching apps or closing the window also restores the cursor. Cube clicks still snap to faces and a Zoom click still zooms one step. The cursor remains at the pressed control during capture, so no cursor warping is needed.

Middle-drag or Option-left-drag orbits; Shift pans; wheel/pinch zooms. Drag the orientation cube to orbit or click a face to align. Camera buttons beneath it provide zoom/pan/focus/projection. Left-drag selects a box of parts, Shift adds, Escape cancels. Transform handles have priority over box selection. Numeric values apply on Return. Parts dipping below the plate lift back onto it when an edit finishes.

Move and Scale provide single-axis handles and filled colored plane rectangles (red = YZ, green = ZX, blue = XY). Move's center ring drags in the camera plane; Scale's compact white center ring scales uniformly. Rotation shows front-facing axis arcs and an outer white ring for rotation about the view axis. Scale constraints act on the gizmo's axes (Global or Local), including rotated parts and groups. Control snaps movement to 1 mm, rotation to 5°, and scale to 5% increments, and Shift slows the drag to a tenth, as in Blender and Plasticity; dragging left or right in the X/Y/Z boxes works the same way (Shift slower, Control in 1 mm, 5° or 5% steps); Escape restores the selection's starting transforms. Each drag is one undo step. Numeric scale remains a uniform multiplier.

## Device monitoring

Device shows the printer's camera (where it has one) (off initially), print progress, percentage, elapsed/remaining/total estimated time, printer status/temperature, and recent notifications. Missing telemetry stays unknown. Times use the printer’s reported minutes; total estimate is elapsed plus remaining. Pause/resume/stop refresh the current job and check its state/name before sending; controls wait for reported confirmation and never retry automatically. Stop asks for confirmation. The app never starts a print from Device.

Camera viewing sends the documented LAN start/stop-capture commands and decodes HTTP-FLV/H.264 using native AVFoundation/CoreMedia. It stops when you leave Device, switch printers, disconnect, or turn the toggle off. No FFmpeg dependency or recordings are used in the app. Camera/control compatibility still requires testing on the printer’s firmware. Protocol reference: [P1 LAN research](https://github.com/modrzew/hass-anycubic-photon-p1/blob/main/docs/protocol.md).

Offline checks: `swift Scripts/check-printer-controls.swift` captures outgoing commands without opening a connection. `swift Scripts/check-printer-camera.swift /path/to/fixture.flv` consumes a baseline H.264 FLV fixture without network/window access. A local fixture can be generated with `ffmpeg -f lavfi -i color=c=red:s=64x48:r=10 -t 0.5 -c:v libx264 -profile:v baseline -pix_fmt yuv420p -f flv /tmp/resinroom-camera-test.flv` (FFmpeg is a test-fixture tool only).

## Saved printers

Use the header printer menu to switch between saved printers, connect/disconnect, or choose **Add printer…**. **Manage printers…** opens **Resinroom → Settings… → Printers** (⌘,): name/model/IP/status, Use printer, Edit and Remove. Both Add entry points use the same setup sheet. Removal forgets a saved connection and does not cancel a print; removing the selected printer selects the next saved one when available. Settings and the workspace share one printer store/connection.

Keyboard shortcuts can be reassigned, cleared or restored in macOS Settings → Keyboard Shortcuts (⌘,). Bindings save across launches and update menu commands and viewport hints. Conflicting/reserved keys are rejected. Transform constraints, numeric entry, Enter/Escape and mouse gestures stay fixed. Settings → Updates shows the installed version.

Projects save as **.resin** files containing model geometry, transforms, material settings and support settings/enabled state. Use File → Open Project, double-click a project in Finder, or drop it onto the app window/Dock icon. Open one project at a time; model files can still be imported in batches. Printer credentials and connections are not embedded in projects.

Objects have an eye toggle: click once to hide/show, or drag across eye controls to paint the same visibility state across multiple objects in one undo step. Hidden objects remain in the list and .resin project, but are excluded from the viewport/picking, support generation, Preview/model checks, slicing and PP1 export. Arrange/Auto-prepare affect visible objects and preserve hidden ones.

**⌥G / ⌥R / ⌥S** (also in the Edit menu and the X/Y/Z boxes' right-click menu) reset position, rotation or scale in one undo step: position centers and drops the selected group, rotation restores zero angles, and scale restores imported size/shape (100%). The right-click menu also copies and pastes all three values. Rotation and scale keep geometric centers where possible and correct below-plate intersections. Hidden objects are excluded.
