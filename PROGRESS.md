# Resinroom progress and handoff

Updated: 2026-11-01 (America/Los_Angeles).

## Current ownership


Resumed at the user's request on 2026-11-01. G/R/S modal transforms were reviewed, built, regression-checked and launched together with a reversible dark glass panel preview. The running app now contains both features; the October 31 paused checkpoint below is historical. No background agent/build remains. Manual UI feedback and physical print validation remain with the user; no UI automation/capture is authorized. PROGRESS.md/PLAN.md/CLAUDE.md are the shared handoff for Codex, Claude Desktop and humans.

## Constraints

- The user confirmed the printer is idle and authorized hardware testing on 2026-10-28. Check current device state before uploads/control; no computer use remains the preference.
- Repository and working files stay in Dropbox/Tools/Resinroom.
- Private remote: https://github.com/robbietilton/Resinroom.
- Apple silicon, single-vat P1. Main Mac M5 Pro/64 GB; secondary M4/16 GB.
- GitHub Releases and Sparkle are planned; no signing keys or update feed configured yet.
- No computer-use tools, UI automation, or screen capture. Use terminal builds/tests and let the user test the app. The user requests a relaunch after each completed build and (2026-10-28) wants it to discard unsaved changes without prompting; `Scripts/relaunch.sh` does this via `quit.swift --discard`. Keep responses and tool output concise.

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

- STL/OBJ only. OBJ groups are combined; import units are explicit. Basic edge connectivity inspection is implemented; no mesh repair/full topology validation yet.
- Five-million-triangle / 256 MB import ceiling; 512 MB project-open ceiling. Large-model performance has not been benchmarked.
- Picking is exact triangle traversal in a background task, not BVH accelerated. Initial GPU buffer construction still occurs on the main actor and needs profiling.
- Inspector numeric transforms are implemented; G/R/S modal transforms, gizmos are not. Basic bounding-box arrangement is now implemented; polygon nesting and locked parts remain future work.
- JSON project format version 1 stores geometry inline. Autosave/recovery and extensive window-close behavior tests are still needed.
- No support generation/painting, slicing, PP1 codec, printer adapter, Sparkle integration, notarization, or GitHub release automation yet.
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

## Material and mesh-inspection checkpoint — 2026-10-28

- Added on-demand background edge inspection (exact-coordinate welding, boundary/non-manifold edges, winding conflicts, connected shells). Results cache by immutable mesh ID. One-million-triangle limit bounds memory; larger meshes are explicitly uninspected. Self-intersections, inverted whole shells, wall thickness, resin traps, and support requirements are not detected.
- Added local Workshop P1 profile loading; no Workshop launch/network traffic. All 42 installed presets parse. ABS-Like 2.0, Pro 2, 3.0, and 16K families sort first. Displays layer height, exposure, bottom settings, temperature, film, and source version/hash.
- Project saves freeze the selected material and full source preset, including presently uninterpreted motion/compensation fields. Selection participates in undo/redo; old schema-v1 projects without material still open. No material parameter is sent to the printer or used for slicing yet.
- Added graceful relaunch scripts per the user's request. They respect unsaved-change dialogs and do not force termination or inspect the UI.
- Validation: 21 tests pass, including the actual 42-preset installed library; arm64 Debug app builds. User visual testing remains pending. No printer connection made.
- Next substantial milestone: evaluate/build a pinned PrusaSlicer SLA worker and local PP1 conversion path, then integrate actual support generation. Continue document recovery and large-mesh performance work alongside that. Do not build placeholder support UI before a working engine exists.

## Inspector simplification — 2026-10-28

Printer identity now leads the right panel, with the material dropdown directly below. Installed P1 presets load once automatically in the background without blocking editing or replacing a saved project selection. Removed load/reload controls and the empty-selection mouse tip. Missing/unreadable profiles show an inline message without opening a dialog. Validation: arm64 Debug build passes; git diff --check passes.

## Panel swap — 2026-10-28

Properties/inspector panel (printer, material, selection) moved to the left; Objects list moved to the right. Added a divider between the printer and material sections. Validation: `bash Scripts/build.sh` succeeds; app relaunched gracefully via `Scripts/relaunch.sh`. Awaiting user visual check.

## Viewport tools and transform gizmo — 2026-10-28

User confirmed the grid fix and the panel swap. Transform fields moved out of the properties panel into a tool strip along the top of the viewport: Select/Move/Rotate/Scale (Q/W/E/R), numeric fields for the active tool (apply on Return), Center and Drop to plate. Selected part shows a constant-screen-size gizmo: axis arrows (move), axis boxes (uniform scale about bounds centre), axis rings (rotate about bounds centre, world axes). Shift snaps 1 mm / 15° / 5 %. Esc cancels a drag. A full drag is one undo step. Pivot-preserving rotate/scale and Z·Y·X Euler extraction live in `Transform` with tests. Single selection only; multi-object selection/gizmo is not implemented yet.
Validation: `bash Scripts/test.sh` 23 tests, 0 failures; `bash Scripts/build.sh` succeeds; `swift Scripts/check-shader.swift` passes; relaunched gracefully. User test: select a part, drag each arrow/ring/box, Shift-drag, Esc mid-drag, Undo/Redo, type values in the strip.

## Phase 0: known-good PP1 inspection — 2026-10-28

Source (read-only, user-provided, not committed): `~/Dropbox/Everyday/2026/2026-06-09-Input-AI-Gamepad-Controller/3D-Print/case-board1-v2.pwscene.pp1` (125 MB), exported by Workshop 4.2.1 (macOS), two OBJ parts (one auto-supported), ABS-Like Resin 2.0 / NFEP / normal_print.

- Container is a plain ZIP (no encryption): `anycubic_photon_resins.pwsp` (full machine + resin JSON incl. `active_resins`), `print_info.json` (time/volume/weight/cost, options), `software_info.conf`, `lcd_function.json` (model list, RERF off), `layers_controller.conf` (per-layer JSON: exposure_time, layer_minheight, layer_thickness, zup_height, zup_speed), `preview_images/preview_{0,1,2}.png` (224×168, 336×252, 800×600), `layer_images/layer_N.pw0Img` (1220), `calc_layer_volumes.data` (binary), `scene.slice` (binary, magic `ANYCUBIC-PWSZ`, "AnycubicPhotonWorkshop Exports").
- Layer codec confirmed by exact pixel count on layers 0 and 600: byte-oriented PW0 RLE. High nibble = 4-bit grey; codes 0x0/0xF take a 12-bit run (low nibble + next byte), other greys take a 4-bit run in one byte; run = pixel count (no +1). Row-major, 13,312 px per row × 5,120 rows; decoded image matches the preview. 16 grey levels present (`anti_count` 16).
- Job used bottom layers 1 (25 s), normal 2 s, 0.05 mm, lift 9 mm @ 6 mm/s, 1220 layers to 60.95 mm. Embedded machine: `xy_pixel` 16.8 µm (×13312 = 223.64 mm), `xy_pixel_y` 24.8 µm vs `print_ysize` 125.976 mm (24.605 µm) — Y pitch still unresolved; `rotate_z` 180; profile says image format `pwszImg` while files are `.pw0Img`.
- Unknown: `scene.slice` and `calc_layer_volumes.data` binary layouts, whether firmware requires them, and image-to-plate orientation/mirroring. Decoding scripts were ad-hoc in the session scratchpad; a Swift decoder + tests are not written yet.

## Phase 0: printer discovery — 2026-10-28

Mac at <mac-ip> (en0, gateway <router-ip>, eero). mDNS browse showed no printer service; ARP-cached hosts did not answer on TCP 18910/9883/80/6000/3030. No full subnet scan, upload, or control attempted. Next: get the printer IP (and firmware version) from its screen, then read-only probe that host.

Next concrete task: Swift PP1 reader (ZIP + PW0 decode + layer JSON) with a round-trip test, then a minimal asymmetric calibration PP1 writer cloned from this file's structure, reviewed with the user before any print.

## Phase 0: printer LAN probe — 2026-10-28

From the user's photos of the printer screen: Photon P1, system/application firmware v5.0.6.7 (app build -19005666), Wi-Fi, IP <printer-ip> (DHCP, may change), server location Global, LAN Mode menu present (state not confirmed). CN/serial and the access token are deliberately not recorded here.

Read-only probe (ping, TCP connect checks, two HTTP GETs; nothing uploaded or controlled):
- Only TCP 18910 is open (`Server: httpd/1.3.2`). 9883 (Anycubic LAN MQTT on other models) closed; 80/443/1883/8883/7125/3030 etc. closed.
- `GET /info` → 200 JSON: deviceName/modelName "Anycubic Photon P1", modelId "131", deviceType "lcd", ctrlType "net", env "prod", zone "cn", `ctrlInfoUrl` = `http://<ip>:18910/ctrl`, plus `cn` and a `token`. The token is a credential: never log or commit it; read it at runtime.
- `GET /` and `GET /ctrl` → 404. `/ctrl` probably expects a POST (on other Anycubic LAN-mode printers this returns local MQTT broker details); not attempted.
- Live print state is therefore not yet readable. Likely needs LAN Mode enabled on the printer (which on other models starts the local MQTT broker and may disable cloud control). That is a user decision on the printer itself.

Next: user decides whether to enable LAN Mode; then re-check for 9883 and, with approval, attempt the `/ctrl` handshake read-only. In parallel (no hardware): Swift PP1 reader with tests.

## Phase 0: LAN Mode handshake — 2026-10-28

User enabled LAN Mode on the printer (screen: "LAN mode is on - <printer-ip>"). Afterwards `/info` reports `ctrlType: "lan"` and TCP 8883 opens (TLS, self-signed cert issued by "TLS Project Dodgy Certificate Authority", CN = printer IP). Unlike Kobra notes (9883), the P1 broker is 8883.

Signed credential handshake works (scheme per MIT-licensed stribor/anycubic_kobrax `lan_credentials.py`): `POST <ctrlInfoUrl>?ts=<ms>&nonce=<6 alnum>&sign=md5(md5(token[0:16]) + ts + nonce)&did=<uuid hex upper>` with empty body → `{"code":200,"data":{"info":<base64>,"token":<iv>}}`; AES-128-CBC/PKCS7, key = token[16:32] (ASCII), IV = data.token (ASCII). Unsigned JSON/form bodies return code 19002. Decrypted fields: deviceType, broker (`<ip>:8883`), clientId, deviceId, username, password, cacrt, modeId 131, modelName, ip, mac, fileUploadUrl (`http://<ip>:18910/upload/`), rtsp (empty), accountDeleteUrl. No client cert/key fields on P1 (Kobra returns devicecrt/devicepk). Credentials are only in the session scratchpad; never commit/log them. Note: Xcode's python3 gets "No route to host" on the LAN (macOS Local Network permission); curl/nc work.

Topics seen in Workshop libraries: printer reports `anycubic/anycubicCloud/v1/printer/public/{modeId}/{deviceId}/#`; commands `anycubic/anycubicCloud/v1/slicer/printer/{modeId}/{deviceId}/{type}` with JSON `{type, action, timestamp(ms), msgid(uuid), ...}`.

Paused before connecting to MQTT because the user may start a print with Anycubic software. Next: native Swift MQTT-over-TLS read-only client (subscribe to reports, then `status`/`info` query only), run when the printer is idle or with the user's OK during a print. No upload/control yet.

## Phase 0: read-only MQTT status — 2026-10-28

Working read-only status path verified on the P1 (firmware v5.0.6.7, LAN Mode on, printer idle):
- MQTT 3.1.1 over TLS to the bundle's `broker` (`<ip>:8883`), clientId/username/password from the decrypted `/ctrl` bundle; CONNACK 0. Probe accepted the self-signed cert unconditionally; the app should pin the bundle's `cacrt` instead.
- The broker ACL rejects every wildcard filter (`#`, `+`, trailing `/#`) with SUBACK 0x80, and rejects the cloud printer ID. It accepts only exact topics with the bundle `deviceId`: `anycubic/anycubicCloud/v1/printer/public/131/<deviceId>/{status,print,properties,info}/report` (all granted QoS 0).
- Without any query, `properties/report` arrives every ~5 s: `{"type":"properties","action":"report","state":"done","code":200,"data":{"resin_temp":21.17}}`.
- Publishing `{"type":"status","action":"query","timestamp","msgid","data":null}` to `anycubic/anycubicCloud/v1/{slicer,web}/printer/131/<deviceId>/status` produced `status/report` `{"action":"workReport","state":"free","data":null}`. An `info` query to the slicer topic produced no reply on `info/report` within ~19 s.
- Probe was an ad-hoc Swift script (Network.framework) in the session scratchpad; no upload, print, motion, or settings command was sent.

Next: native `PrinterLink` in the app (handshake + MQTT read-only status, credentials kept in memory, CA pinning), then the Swift PP1 reader; file upload (`fileUploadUrl` `/upload/`) only after a reviewed calibration PP1 and explicit user approval.

## Live printer status in the app — 2026-10-28

Properties panel printer section now shows read-only live status over LAN Mode: status dot + state (Idle/Printing/…/errors), resin temperature, any `print/report` scalar fields, last update time, IP field with Connect/Disconnect. Host and auto-connect preference persist in UserDefaults; reconnects with 5→60 s backoff and treats >45 s of silence as a dead link.
- `Sources/ResinroomCore/AnycubicLAN.swift`: signed handshake, AES-CBC bundle decode (credentials redacted in `description`), exact report topics, status query, minimal MQTT 3.1.1 framing/streaming parser, `PrinterReport`. Tests in `AnycubicLANTests.swift` (independent md5 vector, encrypt→decrypt round trip, partial-read framing, malformed length, report flattening).
- `App/PrinterLink.swift`: only ever contacts the user-entered IPv4 host (ignores advertised ctrl URL/broker host); TLS pinned to the printer-supplied `cacrt` (basic X.509 chain, anchor-only, no hostname check because the leaf names an IP); sends only CONNECT, SUBSCRIBE, PINGREQ, DISCONNECT and status queries. Credentials in memory only.
- Info.plist: `NSLocalNetworkUsageDescription`, `NSAllowsLocalNetworking`. First connect may trigger the macOS Local Network prompt; denial surfaces as an error with the Settings path.
Validation: `bash Scripts/test.sh` 27 tests, 0 failures; `bash Scripts/build.sh` succeeds; shader check passes. Live harness compiled from the same core sources and TLS verify logic against the idle P1: handshake ok, pinned trust true, CONNACK 0, SUBACK all granted, status `free`. The app UI itself was not exercised by the agent (no UI automation). `print/report` fields during an actual print are unverified.
User test: enter <printer-ip>, Connect, allow Local Network if asked; expect Idle + resin temperature updating every ~5 s; Disconnect; relaunch (should auto-connect).
User verification (2026-10-28): first Connect failed while the macOS Local Network prompt was pending; after Allow, Disconnect/Connect showed Idle. Expected behaviour (auto-retry would also have recovered after ~5 s).

## PP1 reader — 2026-10-28

- `Sources/ResinroomCore/ZipArchive.swift`: read-only ZIP via memory-mapped file; central directory (handles Workshop's data-descriptor entries with zero local sizes), stored + raw DEFLATE (Compression `COMPRESSION_ZLIB`), CRC-32 and size verified per entry, per-entry memory limits. Rejects ZIP64, encryption, multi-disk, duplicate names.
- `Sources/ResinroomCore/PP1File.swift`: machine (resolution, declared X/Y pixel µm, print size, rotate_z), per-layer table (height, thickness, exposure, lift height/speed), print summary, active resin, software version, preview names, lazy `layer(i)` → `LayerRaster` (8-bit grey, row-major, lit count/bounds). Validates layer-table indices, count, and one image per layer. `PW0` decode/encode with strict pixel-count checks.
- Tests (`PP1FileTests.swift`): PW0 round trip incl. 12-bit/4-bit run splitting and malformed input; synthetic Workshop-style ZIP (deflate + stored, data-descriptor flags) through `PP1File`; CRC corruption rejected. Optional real-file test via `RESINROOM_PP1_SAMPLE=<path> bash Scripts/test.sh`.
- Validation: `bash Scripts/test.sh` 30 tests, 0 failures, 1 skipped (no sample env). With `RESINROOM_PP1_SAMPLE` set to the user's `case-board1-v1.pwscene.pp1` (v2 sample no longer at its path), all 30 pass; first/middle/last layers decode at 13,312 × 5,120. Optimized decode of a full layer: 1–9 ms.
- Encoder output decodes identically but is not byte-identical to Workshop (ours ~15% smaller): Workshop splits adjacent runs of the same 4-bit level (likely from finer internal grey), and white runs never exceeded 3676 in the sample. Not required for correctness; revisit only if firmware turns out to depend on it.
- `scene.slice`, `calc_layer_volumes.data` still uninterpreted; required-ness for firmware unknown.

Next: decoded-layer preview in the app (open a .pp1, scrub layers), then the asymmetric calibration PP1 writer cloned from the Workshop structure for user review before any upload.

## PP1 layer preview window — 2026-10-28

File → Open Print File… (⇧⌘O) opens a read-only Print Preview window: decoded layer image (max-pooled 8× so thin supports stay visible, shown at the physical print-area aspect because P1 pixels are not square), slider + ←/→ stepping, Workshop preview thumbnail, job info (resin, layers, height, print time, volume, exporter), per-layer Z/thickness/exposure/lift and exposed area (declared pixel size), screen resolution/pixel size. Decoding is serialized and catches up to the latest slider position, so at most one full-resolution layer (~68 MB) is in memory. Image is raw LCD orientation (before rotate_z 180).
Validation: `bash Scripts/test.sh` 31 tests (1 skipped without sample env), 0 failures; build succeeds; headless harness on the same core code + CGImage path rendered layer 792/1585 of `case-board1-v1.pwscene.pp1` correctly (decode 4 ms, downsample 35 ms, lit count 18 ms, optimized). The window UI itself was not exercised by the agent. Relaunched gracefully.
User test: ⇧⌘O, choose a .pp1, drag the slider and use ←/→.

## Calibration PP1 writer — 2026-10-28

Format facts confirmed against the user's Workshop exports (cross-checked with the GPL OpenVat `docs/FORMAT_PWSZ.md` description; no code copied):
- `scene.slice`: 0x184-byte header (magic, version ints 3,3,0,0, f32 1.0, layer count @0x64, model bbox 6×f32 @0x68, zero pad), `<---`, count, 64-byte record per layer (f32 z-centre, f32 rasterized area mm², 4×f32 bbox mm, i32 contours, i32 0, f32 0, 28 zero bytes), `--->`.
- `calc_layer_volumes.data`: magic 0x20251024, f32 0.2, i32 1, i32 R, 48-byte slabs (i32 first layer, f32 z, f32 height, 8×f32 0, f32 volume mm³). Estimates only (Workshop's come from the mesh).
- **Y pitch resolved: Workshop rasterizes at 24.8 µm** (scene area = lit px × 16.8 × 24.8 exactly; mm bbox ÷ pixel span = 24.797 µm). `print_ysize` 125.976 is 1 mm short of 5120 × 24.8 = 126.976 (likely a profile typo).
- **Model-space mapping resolved:** column = x/0.0168 + 6656, row = y/0.0248 + 2560 (pixel centres, row 0 = −Y). Physical plate orientation (rotate_z 180) still needs the print.

Code: `ZipWriter` (always deflate like Workshop; sizes in local headers), `PW0.encode(runs:)`, `PlateRaster`/`PlateRect`/`EncodedLayer.rasterize` (hard-edged, pixel-centre rule, union of rectangles, emitted as runs without a full-frame buffer), `PP1Writer` (copies template pwsp + software_info verbatim, per-layer settings from template layer i (clamped to its last), regenerates previews, layers_controller, lcd_function, print_info, scene.slice, calc_layer_volumes), `WorkshopJSON` (Workshop's 4-space sorted output with `25.0`-style floats), `CalibrationPattern` (L: corner (+20,+10) mm, 40 mm arm +X, 30 mm arm +Y, 5 mm bars, 2 mm base + 2 mm step on far half of the X arm). Dev tool: `swift run -c release --scratch-path "$TMPDIR/Resinroom-tool" ResinroomTool calibration <template.pp1> <out.pp1>` (writes, then re-reads and verifies every layer).
Tests: 35 pass (ZIP writer round trip, pixel-centre rule + overlap union, write→read through `PP1File` incl. scene/volume/lcd checks, Workshop JSON formatting).
Generated `~/Downloads/resinroom-calibration-L.pp1` (31 KB, not committed) from `case-board1-v1.pwscene.pp1`: 80 layers × 0.05 mm = 4.00 mm, layer 0 25 s then 2 s, lift 9 mm @ 6, ABS-Like 2.0 profile, base 325.54 mm² (exact 325), step 100.15 mm² (exact 100), ~9 min estimate, 0.85 ml. Independent Python check: CRCs ok, all entries deflated, entry order identical to Workshop, pwsp byte-identical, layer-0 JSON text identical to Workshop's apart from values, all JSON parses, layers decode to expected pixel counts.
Not yet done: physical print (needs user review + approval), firmware acceptance unknown, LAN upload not implemented.
Measurements to take after printing: where on the plate the L sits and which way its arms point (viewed from the front, plate up); X arm length (expect 40.00 mm), Y arm length (expect 30.00 mm), bar width (5.00 mm), base height (2.00 mm + bottom-layer squish), step height (+2.00 mm).

## Crash recovery — 2026-10-28

Unsaved plates are snapshotted ~4 s after each change (debounced, serialized background write, atomic) to `~/Library/Application Support/Resinroom/Recovery/unsaved-plate.resinroom` (outside Dropbox). The file is removed on save, on successfully opening another project, and on a confirmed quit (save or Discard). On launch with an empty plate, Resinroom offers Restore/Discard; a restored plate opens as untitled and dirty, with empty undo history. Existing quit/open discard confirmation unchanged; closing the main window quits through the same confirmation.
Validation: `bash Scripts/test.sh` 35 tests pass (1 skipped); build succeeds; relaunched gracefully (no recovery file present, so no prompt). Not exercised by the agent (no UI automation).
User test: add a sample block, wait ~5 s, force-quit Resinroom (Activity Monitor → Force Quit), relaunch → expect the Restore prompt; Restore brings the block back. Then Save, quit, relaunch → no prompt.

## Mesh slicer — 2026-10-28

`Sources/ResinroomCore/MeshSlicer.swift`: world-space triangles sorted by zMin; each layer cut at mid-height with a half-open vertex rule; segments oriented from face normals (solid on the left); per-row crossing buckets at pixel centres; non-zero winding fill (overlapping parts union, inward-wound holes stay open); outline count by endpoint chaining. Hard edges only: no supports, antialiasing, or shrinkage compensation. Rejects empty plates and parts below the plate.
Tests (`MeshSlicerTests.swift`): block slices to exactly 60,000 px on a 0.1 mm grid with exact bounds and 1 outline; frame with hole = (400−100)×100 px, 2 outlines; overlapping blocks union = 350×200 px; below-plate/empty rejected. 38 tests pass.
Real meshes via `ResinroomTool slice <template.pp1> <out.pp1> <model.obj>` (release, all layers re-read and verified): airpod-case.obj 20,632 tris → 366 layers, 26.33 ml vs true mesh volume 26.31 ml (independent Python), slice 1.7 s, 126 MB RSS; v1-right.obj 5,276 tris → 156 layers, 20.57 ml vs 20.88 ml true. Investigated: exact mid-layer cross-section integral (Python) = 20.547 ml, so the raster matches geometry within 0.1%; the 1.5% is layer-height sampling of this model's 21 flat terraces at 0.05 mm (10× finer sampling gives 20.89 ml).

## Export .pp1 from the plate — 2026-10-28

Toolbar **Export .pp1** / File → Export Print File… (⌘E), File → Choose Print Template…. First export asks for a Workshop P1 `.pp1` to use as the template (path remembered). Confirmation states: no supports (parts must rest flat), template file + resin + bottom/normal exposure + lift, material picker not applied yet, plate orientation unverified until the calibration print. Slicing runs in the background with percentage progress and Cancel; the written file is then re-read, every entry CRC-checked and every layer decoded ("Verifying print file…") before reporting success.
Core `PlateExport.export` (shared with `ResinroomTool slice`): refuses empty plates, parts outside the build volume, and parts whose bottom is >0.01 mm above the plate; parallel layer slicing with progress/cancellation. Test: floating/outside refused; resting block exports 80 layers and layer 40 reads back at 30×20 px on the 1 mm test template. 39 tests pass. Real OBJ through the shared path: airpod-case 366 layers, 26.33 ml, 1.1 s export.
The app UI path was not exercised by the agent. User test: add a sample block (or import a flat-bottomed part), Drop to plate, Export .pp1, choose `case-board1-v1.pwscene.pp1` as template, save, then open the result with ⇧⌘O.
Known gaps: supports, antialiasing, shrinkage compensation, material-picker → exposure mapping, generated pwsp (template copied), LAN upload, physical validation.

## Multi-object selection and group gizmo — 2026-10-28

Selection is now a set. Viewport: click selects one, Shift-click toggles, ⌘A (viewport focused) selects all; Objects list supports ⌘/Shift-click multi-select. Gizmo pivots on the union bounds centre and moves/rotates/scales every selected part together (rotate/scale use the pivot-preserving `Transform` helpers per part); Esc restores all starting transforms; one undo step per drag. Duplicate/Delete act on all selected; Center moves the group as a unit (lowest point to plate); Drop lowers each selected part. Tool strip numeric fields and mesh checks remain single-selection; with several parts the strip and properties panel show a count and overall size.
Validation: build succeeds; 39 tests pass; shader check passes; relaunched. UI not exercised by the agent.
User test: add three sample blocks, Shift-click two, drag Move/Rotate/Scale handles, Esc mid-drag, Undo/Redo, ⌘A, Duplicate, Delete, Center, Drop.

## Material picker drives export — 2026-10-28

When a material is selected, export uses its preset: `PP1Writer.LayerSettings` = layers < `bott_layers` at `bott_time`, rest at `exposure_time`, thickness `zthick`, lift `zup_height` @ `zup_speed`; presets with `transition_type` ≠ 0 or per-layer mode are refused (all 42 installed factory presets are type 0, 1 bottom layer, multi-state lift). The embedded profile's `active_resins` is swapped by a minimal text substitution (only the quoted id changes; fails if the preset isn't in the template's profile), so the firmware sees the chosen preset's motion stages. With no material selected, the template's layer table is used as before. The export dialog names the material, layer height, exposures and lift.
Validation: 42 tests pass (2 real-data tests skipped without env). With `RESINROOM_PP1_SAMPLE` + installed Workshop: the preset rule reproduces all 1,585 layers of the user's Workshop export exactly, and re-activating its own resin leaves the profile byte-identical. Tool: v1-right.obj with `Anycubic@standard_resin@NFEP@high_quality_print` → 259 × 0.03 mm layers, 20 s / 1.5 s, profile differs from the template only in `active_resins`, CRCs ok. Build ok; relaunched.

## Antialiased slicing — 2026-10-28

`MeshSlicer.layer(…, antialias: true)`: 4 sub-scanlines per pixel row, non-zero winding spans per sub-row, exact horizontal coverage accumulated per column, rounded to 4-bit grey (16 levels, like Workshop's exports). `litPixels` stays the non-zero pixel count (what Workshop stores in scene.slice). App export now antialiases by default; the calibration L stays hard-edged. Added fast `LayerRaster.litPixels`/`coveredPixels` loops.
Tests: pixel-aligned block identical to hard-edged output; 0.4-px shift gives exact edge greys (153/102); a 17°-rotated block's summed coverage = 600 mm² within 0.2%. 44 tests pass.
Real meshes (release tool, every layer re-read): airpod-case 366 layers, grey-weighted 26.31 ml = true mesh volume 26.31 ml (hard edges 26.33), export 2.3 s; v1-right 20.55 ml vs exact mid-layer staircase 20.547 ml, export 3.3 s. One antialiased P1 layer ≈ 20 ms vs ≈ 1 ms hard-edged.
Pitfall found: per-pixel closures in Swift 6 top-level (main-actor) code ran an executor check per call and made the tool's verification take >10 min; keep pixel loops in ResinroomCore.

## Where things stand / next — 2026-10-28 (end of session)

Working and verified by automated checks: viewport tool strip + multi-object gizmo, crash recovery, read-only live printer status (LAN Mode), PP1 reader + layer preview window, PP1 writer, calibration L file (`~/Downloads/resinroom-calibration-L.pp1`), mesh slicer (hard or antialiased), plate export with the selected material preset. Not yet exercised in the UI by the agent; user manual tests are listed per section above.

Next, in order:
1. **User:** print `~/Downloads/resinroom-calibration-L.pp1` (USB or Workshop LAN; ~9 min, ABS-Like 2.0 settings). Before printing, optionally open it with ⇧⌘O in Resinroom, and in Photon Workshop to see whether Workshop accepts it. Report: did the printer accept/print it; where the L sits and which way the arms point (viewed from the front); X arm 40.00 mm, Y arm 30.00 mm, bar 5.00 mm, heights 2 + 2 mm.
2. Apply the measured physical orientation to `PlateRaster`/viewport (or confirm identity) and record it; then mark exports as orientation-verified.
3. LAN upload to `fileUploadUrl` (`http://<ip>:18910/upload/`) — protocol not yet probed; needs explicit user approval for the first upload.
4. Supports (evaluate PrusaSlicer SLA worker per PLAN.md) before claiming general printability; generated pwsp instead of template copy; shrinkage compensation (`material_scale_xyz`).

## LAN upload research — 2026-10-28 (parked)

User reported the printer is busy printing (LAN Mode off for it): no printer contact of any kind until they say it is idle.
- P1 bundle advertises `fileUploadUrl` = `http://<ip>:18910/upload/`.
- MIT ChestnutLabs/printer-protocol-orchard `protocols/anycubic.md` (Kobra FDM): multipart `POST <fileUploadurl>` with file field `gcode`, a `filename` field, header `X-File-Length: <bytes>`; success `{"code":200,"data":{"gcode":<stored>}}`; printing then needs a separate MQTT `print:start` (filename, md5). ianloic/anycubic-orca-plugin notes Kobra URLs carry `?s=<token>` (401 without).
- Workshop builds its form through libcurl mime at runtime; P1 field names are not visible as strings.
- Not implemented: the P1 field names/URL form are unverified and an upload is a write to the printer. Plan: when idle and approved, one upload-only test of `resinroom-calibration-L.pp1` (no `print:start`), then check the result via MQTT `file` reports / printer screen.

## Release builds by default — 2026-10-28

Found the user-facing app was an unoptimized Debug build: antialiased slicing measured 2,231 ms/layer at -Onone vs ~20 ms optimized (hard-edged 7 vs ~1 ms), so exports would take minutes. `Scripts/build.sh`, `run.sh`, `relaunch.sh` now default to Release (`RESINROOM_CONFIGURATION=Debug` to opt back in). Verified the Release build compiles every module with `-O` (no `-Onone`), built, and relaunched; the app now runs from `…/Build/Products/Release/Resinroom.app`. macOS may ask for Local Network permission again for this binary. Printer auto-connect was already off, so the relaunch made no printer contact while it is printing.
Relaunch after this checkpoint was NOT completed: the running app had unsaved changes, so the graceful quit showed its discard dialog to the user; no force-quit. The new Release build loads on the user's next quit/launch.

## Relaunch discards unsaved work; gizmo crash fix — 2026-10-28

- User instruction (2026-10-28): relaunches should close Resinroom and discard unsaved changes without prompting. App now observes the distributed notification `com.robbietilton.Resinroom.discardAndQuit`: it aborts any open modal dialog, cancels running jobs, clears the recovery snapshot, and terminates. `Scripts/quit.swift --discard` posts it (falls back to terminating builds that predate the handler, then removes their recovery file); `relaunch.sh` uses `--discard`. AGENTS.md updated. Verified: new build closed and relaunched in ~1 s via the handler (new PID, no fallback).
- **Crash fixed:** the user's 11:32 crash report (SIGABRT, `_swift_reportExclusivityConflict` in `ViewportView.dragParameter` from `mouseDown`) — grabbing any gizmo handle crashed. `drag?.reference = dragParameter(point:)` held write access to `drag` while `dragParameter` read it; Swift enforces exclusivity at runtime in optimized builds too. Now computed first, then assigned. Reproduced the exact pattern in a standalone -O program (old traps with "Simultaneous accesses…", fixed runs). This means the gizmo checkpoints above were never usable until now; the user should re-test handle dragging.
Validation: Release build ok; 46 tests pass; relaunched via the discard handler.
User verification (2026-10-28): gizmo handles work in the fixed Release build.

## Requests — 2026-10-28

- User confirmed FBX and STEP import are needed eventually (already PLAN.md Phase 4: ufbx for FBX, Open CASCADE for STEP).
- Next agreed milestone: supports. Step 1 is a PrusaSlicer SLA-support feasibility build (native arm64, outside Dropbox). This machine reports 10 cores / 16 GB (likely the M4); no cmake/ninja installed yet — installing them and the multi-GB dependency build needs the user's go-ahead.

## Printer setup flow — 2026-10-28

Per the user's design: fresh installs start with **no printer**; the left panel shows "No printer" + **Add Printer…**. The sheet asks for the model (only Anycubic Photon P1 for now), then shows the LAN Mode instructions (Settings → Network → LAN Mode, note the IP; LAN Mode blocks the cloud app), a name and an IPv4 field with validation. **Add** saves, selects, and connects (read-only status). The printer menu in the panel switches between saved printers, adds another, or opens **Edit** (rename, change IP; Remove with confirmation, "Nothing on the printer changes"). Connect/Disconnect sets the printer's per-printer auto-connect, so launch reconnects only printers the user left connected.
`App/PrinterStore.swift` (`PrinterModel`, `PrinterConfig`, `PrinterStore`, UserDefaults `printers.v1`); `PrinterLink` no longer persists its own host/auto-connect. The earlier prototype's single `printerHost` migrates once into a saved P1 with its previous auto-connect value (this user's: <printer-ip>, off — so no printer contact on relaunch). To see the empty first-run state, remove that printer via Edit.
Validation: Release build ok; relaunched via discard handler; migrated record inspected in defaults. UI not exercised by the agent.
User test: Edit → Remove the migrated printer → panel shows Add Printer… → Add → pick Photon P1 → enter IP → Add → status connects (needs LAN Mode on; fails gracefully with LAN off) → printer menu → Edit name/IP → Disconnect → relaunch (stays disconnected).

## Deferred after checking — 2026-10-28

- Shrinkage compensation: all 42 installed P1 factory presets have `material_scale_xyz` = (1, 1, 1) (40 with mode 1, 2 without the field), so it would change nothing today; implement when user presets with non-unit factors matter.
- Picking BVH: lower priority now that the app is an optimized build; revisit with measured click latency on multi-million-triangle plates.

## Supports feasibility (in progress)

PrusaSlicer pinned at tag `version_2.9.6` (tag object 37388c3…, commit b028299c770b8380ee81c921a2867d522f288123, 2026-06-25), cloned to `$TMPDIR/Resinroom-prusa/src` (outside Dropbox). cmake 4.4.5 + ninja 1.13.2 installed via Homebrew (user approved). Deps superbuild: Release, arm64, macOS 14.0, `CMAKE_POLICY_VERSION_MINIMUM=3.5` (CMake 4), excluding wxWidgets|GLEW|OpenCSG|CURL|OpenSSL; 22 packages incl. Boost, TBB, CGAL, OpenVDB, OCCT (also useful for STEP), install prefix `build-deps/destdir/usr/local`; log `build-deps.log`. Next: configure PrusaSlicer with `SLIC3R_GUI=OFF`, build the CLI, run SLA export with supports on a real model, time it, inspect the output.
Deps attempt 1 (11:53–12:02) failed: (a) CMake 4 rejected Blosc's `cmake_minimum_required` because the `-DCMAKE_POLICY_VERSION_MINIMUM` cache value did not reach ExternalProject sub-builds — fix: export `CMAKE_POLICY_VERSION_MINIMUM=3.5` in the environment; (b) gmplib.org unreachable — gmp-6.2.1.tar.bz2 fetched from ftp.gnu.org into `downloads/GMP/`, SHA-256 matches PrusaSlicer's pin (eae9326b…4d7c). Attempt 2 running.
Deps attempts 2–4: MPFR's `autoreconf` needed GNU autotools (installed `autoconf automake libtool` via Homebrew) and then `makeinfo` for its manual (installed `texinfo`; `MAKEINFO=true` does not override the generated Makefile). Deps then completed: 101 libs, 501 MB (Boost 1.83, TBB, OpenVDB, CGAL, OCCT/TKSTEP, Qhull, NLopt, GMP/MPFR, …). PrusaSlicer's top-level CMake requires GLEW and CURL even with `SLIC3R_GUI=OFF`, so those two deps were added (OpenSSL still excluded). PrusaSlicer configured `-DSLIC3R_GUI=OFF -DSLIC3R_STATIC=ON -DSLIC3R_BUILD_TESTS=OFF`; CLI build running (`build-slicer.log`). Build env needs `CMAKE_POLICY_VERSION_MINIMUM=3.5` and texinfo on PATH.

### Supports feasibility result — 2026-10-28: PASS

PrusaSlicer 2.9.6 CLI (`SLIC3R_GUI=OFF`, static, Release, native arm64, 89 MB) built at `$TMPDIR/Resinroom-prusa/build/src/prusa-slicer`. Final link needed `-DCMAKE_EXE_LINKER_FLAGS="-framework Foundation"` (libslic3r's MacUtils.mm uses NSFileManager; the GUI build links it implicitly). Total from clone to working binary ≈ 35 min on this 10-core/16 GB Mac.
Run (no PrusaSlicer source changes): `prusa-slicer --printer-technology SLA --export-sla --supports-enable --pad-enable --support-object-elevation 5 --bed-shape 0x0,223.6416x0,223.6416x126.976,0x126.976 --max-print-height 230 --display-width 223.6416 --display-height 126.976 --display-pixels-x 13312 --display-pixels-y 5120 --display-orientation landscape --layer-height 0.05 --initial-layer-height 0.05 --exposure-time 2 --initial-exposure-time 25 --center 111.82,63.49 -o airpod.sl1 airpod-case.obj` (default bed is tiny; without the P1 bed the CLI reports "Nothing to print").
Result on airpod-case.obj (20,632 tris): support points → support tree → pad → 505 layers in **8.7 s wall** (62 s CPU), peak RSS 888 MB; `.sl1` = ZIP of `config.ini`/`prusaslicer.ini`/`config.json` + 13,312 × 5,120 PNG layers; printTime 3,799 s, usedMaterial 31.7 ml. Visual check: layer 5 is a solid pad, layer 60 shows ~150 pillar cross-sections.
Integration plan: run the CLI as a separate worker process (keeps AGPL code out of the app binary; distribution needs an AGPL source-offer decision before any public release), read its `.sl1` PNG layers, and re-encode them into P1 `.pp1` with `PP1Writer` (PW0, scene.slice, volumes, material). Must first verify PNG row/column orientation and mirroring against Resinroom's `PlateRaster` mapping using an asymmetric part through both pipelines. Then: support preview in the viewport (export support mesh), settings UI, cancellation, progress.

## PrusaSlicer supports in export — 2026-10-28

**Orientation (critical):** sliced an asymmetric L (corner +20,+10 mm) through PrusaSlicer with `--dont-arrange --no-supports-enable --no-pad-enable` and compared to Resinroom's raster. PrusaSlicer PNG layers are Resinroom's P1 raster **rotated 180°** (PNG row 0 = +Y, column 0 = +X); after rotating, 2 of 781,346 pixels differ (edge rounding). A first harness wrongly flipped rows after a CGContext draw and suggested a mirror only — caught by re-checking with raw PNG rows (would have placed supported parts at −Y). `--display-mirror-x` does not change PNG output. PrusaSlicer SLA defaults enable supports and pad.
Code (`Sources/ResinroomCore/Supports.swift`): `PrusaSupports.stl` (world-space binary STL shifted to bed-corner origin), `arguments` (P1 bed/display/layer height, supports + pad, elevation, `--dont-arrange`), `run` (separate process, progress from "NN% =>", cancellation terminates it, last log lines on failure), `SL1Archive` (config.ini, ordered PNG layers, count check; raw 8-bit grey PNG rows only — other formats refused rather than converted with an unverified orientation; 180° rotation; 16-level quantization), `PlateExport.exportWithSupports` (temp dir, PrusaSlicer 0–50 %, parallel layer conversion 50–100 %, `PP1Writer` with template/material settings; parts may float, must fit with elevation).
App: export dialog checkbox "Generate supports with PrusaSlicer" (default on when the engine is found); File → Choose Support Engine…; engine lookup: chosen path → `~/Library/Application Support/Resinroom/SupportEngine/prusa-slicer` (installed copy of the static 2.9.6 CLI, sha256 prefix 1cd60fa5ae94c1cb, no non-system dylibs) → `$TMPDIR/Resinroom-prusa/build/src/prusa-slicer`.
Validation: 49 tests (STL bed origin round trip; synthetic SL1 rotation/quantization/bounds/size check; real-engine end-to-end with `RESINROOM_PRUSASLICER` — pad wider than part, top layers only the part, part centred where placed); all pass, including against the installed copy. Tool `supports` on airpod-case.obj with the user's Workshop template: 505 layers, 31.50 ml incl. supports vs PrusaSlicer's own estimate 31.67 ml, export 26.5 s, peak RSS 2.3 GB (parallel 68 MB PNG decodes; watch on 16 GB); supported model layer XY bounds within 2–4 px of the unsupported slice (no mirror/shift); visual check of pillar and model layers. App UI not exercised by the agent.
Not yet: support preview in the viewport, support settings (density, tip size, elevation), manual support editing, physical print with supports. Licence: PrusaSlicer is AGPL-3.0; it runs as a separate process and is not bundled — decide on source-offer/distribution before any public release.
User test: put the AirPods case (or any model) on the plate, Export .pp1 with "Generate supports" checked, then ⇧⌘O and scrub: pad → pillars → part.

## Decision: own lightweight supports — 2026-10-28

User found the 85 MB PrusaSlicer engine too heavy (66 MB stripped, 26 MB compressed; most of it is OCCT/OpenVDB/CGAL/FDM code, not supports) and prefers our own SLA-only support generation inside this repo. PLAN.md updated with the decision. Plan: raster-based supports in Swift — island/overhang detection on a coarse planning grid from our own slices, support points, straight pillars (landing on the pad, or on the part when blocked), cone tips, bracing, pad; drawn into the same scanline spans as the part. PrusaSlicer integration stays only as a temporary local benchmark and will be removed once ours is validated (user to confirm). STEP: will need a scoped lightweight importer (common CAD surface types, clear refusal otherwise), not OCCT.

## Own SLA supports — 2026-10-28

PrusaSlicer integration removed from the app, core and tests (`Supports.swift`, `SupportsTests.swift`, Choose Support Engine…). Resinroom's own generator, `Sources/ResinroomCore/SupportGenerator.swift` (~250 lines, no dependencies):
- **Contacts from the mesh:** (1) lowest points and edges (vertices with no lower neighbour, and edges joining two) placed first; (2) downward faces flatter than `overhangAngle` (45° from horizontal) sampled at half the spacing; points kept ≥ 0.75 × spacing apart in 3D via a hash grid (stacked shelves each keep their own points).
- **Pillars:** straight down using XY-bucketed ray casts. Centre ray decides "inside a part" (first surface below faces down → skip contact, e.g. touching parts); rim samples at the pillar radius only consider upward faces (a sloped contact face isn't its own obstacle). Lands on the pad or on the first part surface below (tip at both ends); skipped if a part surface is within one tip length.
- **Drawing:** `MeshSlicer.rasterize` now unions arbitrary discs into each scanline (hard and antialiased paths, behaviour-neutral refactor), and `layer(…, lift:, discs:)` raises the part. Pad (1 mm) = discs of max(pillar+margin, 0.75 × spacing) under pad-landing pillars so neighbours merge into one slab; pillars r 0.5 mm; cone tips 1.2 mm long to r 0.2 mm; part lifted 5 mm above the pad.
- Export dialog: "Generate supports" checkbox (remembered), states that the supports are unproven in prints.
Validation: 51 tests pass, including flat bottom fully covered (max distance to a tip < 0.75 × spacing + 0.3 mm, all to the pad), stem + cap (cap overhang supported, none inside the stem), floating cap landing on the base with tips at both ends, tilted 20° (face-supported) vs 60° (only the lowest edge, spanning its full 30 mm), export read-back (pad wider than part, thin pillars, part alone above the tips). An earlier per-layer raster planner was replaced: its 0.4 mm/layer allowance was ~83° and undersupported curved undersides. Real models (release tool, every layer re-read): airpod-case 221 pillars (13 on the part), planned 0.01 s, export 2.8 s, 240 MB peak, 28.8 ml incl. supports; v1-right 1,511 pillars flat as-is (large downward terraces), 7.1 s, 590 MB. Visual checks: continuous pad, evenly spread pillars, tapering tips.
Known limits: no bracing (tall pillars may be weak), no viewport preview, no density/tip/elevation settings UI, no manual edits, no hollowing; contour counts in scene.slice for support layers are approximate. Needs a physical test print before being trusted.
Local PrusaSlicer files deleted on the user's OK (2026-10-28): `$TMPDIR/Resinroom-prusa` (3.7 GB incl. deps and source) and `~/Library/Application Support/Resinroom/SupportEngine` (85 MB). Homebrew build tools (cmake, ninja, autoconf, automake, libtool, texinfo) are still installed.

## Support preview and settings — 2026-10-28

Properties panel **Supports** section: Show toggle (saved), presets Light / Normal / Heavy (Custom when edited), and spacing, tip diameter, pillar diameter, lift above pad, overhang angle (stored as radii; validated ranges, tip narrower than pillar). Settings persist (UserDefaults JSON) and export uses them; export refuses out-of-range values. While shown, supports re-plan 0.25 s after any change to parts, settings or material (generation-guarded background task; drags don't queue plans), the viewport draws pillars/tips/pad as a 10-sided preview mesh, and the plate is drawn lowered by the lift so parts appear on their supports exactly as printed (parts, selection and gizmo coordinates unchanged). The panel shows support count, how many land on the part, and estimated resin.
Core: `Settings` Codable + presets + `isValid`; `Plan.mesh()` (plate space, short pillars collapse to tips without zero-area faces); `SLASupports.volume`. **Determinism fix:** local minima came from a dictionary whose order varies per process, so the same plate got 218 vs 221 pillars on different runs; minima are now sorted (airpod-case: 229 on every run).
Validation: 55 tests pass (presets/validation, preview mesh z from −lift to the part underside, short-pillar mesh, determinism); release timing: airpod-case plan 14 ms + mesh 21k tris <1 ms; v1-right 1,548 pillars, plan 15 ms + 155k-tri mesh 1 ms. Shader check passes; relaunched. UI not exercised by the agent.
User test: add a model → Supports → Show → parts rise onto pillars; switch Light/Heavy and watch counts change; edit spacing; move a part (supports follow shortly after); Export .pp1 with supports and compare in Print Preview.

## Bracing — 2026-10-28

Each pillar links to its two nearest neighbours within `braceSpan` (6 mm, and > 2 pillar radii apart); a pair is braced when their shared straight section (above pad + 0.5 mm, or a part tip, to 1 mm below the lower tip) is ≥ `braceMinHeight` (6 mm). Rods (r 0.35 mm) zig-zag at 45° between the pair. Each rod is sampled every 0.5 mm, at its centre and ±(radius + 1 mm): dropped if any sample is inside a part (first surface above faces up) or has a part surface within the margin above/below. Layers: a rod's 45° cut is an ellipse ≈ three overlapping discs along the rod; preview: cylinders. Settings gained `bracing`, `braceRadius`, `braceSpan`, `braceMinHeight` with tolerant decoding (older saved settings keep their values); panel checkbox "Brace tall pillars"; summary shows brace count.
Validation: 59 tests (45° rods ending on pillars and within the shared section; short pillars and bracing-off give none; stem + cap: no rod within the stem; older settings JSON loads; mesh valid; slice has 3 discs per rod). Real models: airpod-case and v1-right flat → 0 braces (≈2 mm shafts, correct); airpod-case tilted 40° → 183 pillars up to 29.4 mm, 1,001 braces, planned 74 ms; slice at z 12 mm shows diagonal rod sections between pillars. Release build ok; relaunched.

## Three-tab workspace — 2026-10-30

- Added top-level Prepare, Supports, Device tabs. Properties remain left; object list remains right in model views. Device hosts the existing printer management/status panel; Prepare/Supports show the selected printer identity above materials. Support settings live in Supports, which enables the existing support preview on entry.
- Prepare contains Model / Slice preview views. Slice plate uses the existing validated PP1 export pipeline, then opens the exported file directly in Prepare. File → Open Print File also routes here; the separate preview window was removed. Re-exporting to the same path refreshes the preview. Plate/material/support-setting edits mark a previously exported plate preview stale.
- Mesh edge checks now run automatically in background on import/open/recovery, serially per unique immutable mesh ID. Caches survive transforms/duplicates; removed meshes cancel superseded work. Prepare lists all parts' status/bounds warnings; per-part details remain available. Failed/oversized checks report uninspected status; there is no manual Check button.
- Opening a print file automatically scans all decoded layers for empty exposures, screen-edge contact and decoding failures while layer scrubbing remains available. Warnings jump to their layer. Scan keeps at most one full-resolution raster per worker, cancels on file changes, and caps displayed warnings at 200 (total count retained). Preview rendering has its own bounded raster. These are basic checks only: island/cavity/mechanical support checks remain unimplemented and are labeled accordingly.
- Validation: 62 tests executed, 2 existing optional integrations skipped, 0 failures; added empty/interior/all-four-edge raster tests. Final Release app build and git diff --check passed. User visual testing is manual. No new printer control operations added.

## Corrected tab responsibilities — 2026-10-30

User corrected the tab names and responsibilities: Prepare / Preview / Device. Removed the Supports main tab and moved support settings back into Prepare beside model editing and printer/material properties. Preview now owns Slice plate, decoded PP1 layers and all model/slice check results. Successful exports and File → Open Print File route there; Prepare no longer contains a secondary Model / Slice preview switch. Mesh analysis continues in background as geometry arrives, but results are displayed in Preview.

Device continues to show existing printer status/progress fields and printer management. Pause/stop/resume and camera are explicitly future work in Device. Island detection is also still future work in Preview; the existing empty/edge/decode checks are not island analysis. Do not invent control buttons or claim these features are working.

Validation: Release build passed; no geometry/codec code changed. User visual testing remains manual. Relaunch requested after checkpoint.

## Automatic current-plate preview — 2026-10-30

- Preview now prepares a template-independent PlateSlice automatically when entered or when geometry/material/support settings change. No importer, template chooser, export confirmation, or save dialog is required to view the plate's layers. Empty plates prompt the user to add models in Prepare.
- PlateSlice uses the existing MeshSlicer/SLASupports geometry and actual material layer height (0.05 mm default when no resin is selected). It includes support lift/pads/pillars/braces when Generate supports is enabled in Prepare. The Generate supports setting is shared with export; Show remains a viewport visibility toggle.
- Layer stack/count is prepared in the background; individual cross-sections are rasterized on demand, serialized and latest-request-wins while scrubbing. No full-resolution stack accumulates in RAM. Display uses a 1664×640 raster over the nominal 223×126 mm plate; it is a reduced-resolution geometric preview, not a full-resolution PP1 validation. Full-resolution print export is still separate and requires the verified template workflow.
- Scrubber has previous/next, slider, exact layer entry, total layers and Z-height details. Current-layer empty/edge warnings are shown; island detection remains pending. Existing .pp1 inspection remains in the File menu as a secondary flow.
- Revision cache avoids rebuilding an unchanged plate, cancels superseded preparation, and regenerates after settings changes. Export no longer dictates the primary preview state.
- Added PlateSlice tests for template-free area/count, support lift, material layer height, out-of-bounds parts and invalid inputs. Final validation: 65 tests executed, 2 optional integration tests skipped, 0 failures; Release build and git diff --check pass.

## Centered header tabs — 2026-10-30

Prepare / Preview / Device are centered across the full app header independently of the right-side actions. Removed the brand and project text to the left of the tabs. Release build and git diff --check pass.

## Header logo restored — 2026-10-31

Restored the original cube mark and Resinroom wordmark at the far left. Main tabs remain centered independently of the logo and right-side actions; project-title text remains removed. Release build passed.

## Arrange tool placement — 2026-10-31

Moved Arrange (automatic plate layout) from the app header to the move/rotate/scale tool row, directly beside the tool picker. Its spacing/margin behavior and disabled states are unchanged. Release build passed.

## Arrange alignment — 2026-10-31

Moved Arrange after the flexible spacer at the far right of the transform toolbar. Release build passed.

## Main tab styling — 2026-10-31

Replaced the native segmented picker with custom centered tabs: larger horizontal/vertical padding, 14 pt selected-tab corners, 20 pt outer corners, and the existing green accent with dark text for selection. Preserves keyboard-focusable buttons and selected accessibility traits. Release build passed.

## Compact tab bar — 2026-10-31

Reduced tab vertical padding from 12 to 7 pt and header vertical padding from 16 to 8 pt for a shorter top bar. Horizontal spacing, green selection, and rounded corners remain. Release build passed.

## Remove tab border and footer — 2026-10-31

Removed the outer stroke around the main tab group and the entire bottom parts/triangles/keyboard-shortcuts status bar, including its divider. Release build passed.

## Import button styling — 2026-10-31

Restyled the header Import model button in dark grey with primary text, 10 pt vertical padding, and 12 pt continuous corners. Removed green fill. Release build passed.

## Camera orientation cube — 2026-10-31

Added a native orientation cube overlay in the viewport top-right, synchronized directly with the actual camera during normal orbit, keyboard views, and view commands. Dragging the cube orbits without transforming geometry. Clicking a visible face snaps to front/back/left/right/top/bottom in orthographic mode, preserving the orbit target and distance. A right-click menu exposes all six directions. Home, frame-selected, and projection controls sit below the cube; the old flat Top/Front buttons were removed.

Projection, visible-face culling and convex face picking are in ResinroomCore/ViewCube.swift with tests covering six snaps, oblique face centers, a full azimuth sweep and near-pole views. The overlay renders locally with AppKit, without scene reloads or broad SwiftUI observation for every mouse movement. Camera-only actions do not modify project geometry or dirty state.

Validation: Release build passed; 68 tests executed, 2 existing optional integrations skipped, zero failures. No computer-use testing; user visual validation remains manual.

## Compact camera controls — 2026-10-31

Reduced the orientation cube from 112 to 80 pt with proportional drawing scale, and moved home/frame/projection buttons to its left, vertically aligned with the cube. Release build passed.

## Camera controls top alignment — 2026-10-31

Top-aligned the camera buttons with the gizmo and reduced its size by another 10% (80→72 pt; draw scale 20→18), keeping right/top margins. Release build passed.

## Preview modes, island overlays and estimates — 2026-10-31

- Added Split (default), Slice, and 3D Slice modes with one shared layer scrubber. Split uses a resizable divider. 3D mode reuses MetalViewport and its camera cube, clips model/support triangles above the selected height, and draws the exact displayed raster as a horizontal colored section. Red island regions appear on both 2D and 3D sections. Preview suppresses model gizmos/picking and shares camera position across viewport instances. File-only inspection has no source mesh, so it retains the 2D slice view.
- Added 8-connected raster island analysis: a current-layer component with no exposed-pixel overlap on the previous layer is flagged; the first layer anchors to the plate. Scrubbing analyzes current/previous layers for red highlighting. A cancellable background pass checks all layers, records clickable warnings (first 200), and computes exposure-weighted resin volume including supports/pads. No full raster stack is retained.
- Analysis is at 1664×640 display resolution for current plates and 8× reduced resolution for opened PP1 files. Thin features/contacts may be lost or merged. Zero detected islands is NOT proof of printability; full-resolution island validation, cavity/peel/strength checks remain future work. Warnings describe detected raster regions, not a physical-strength assessment.
- Time is an approximate preset exposure/rest/lift/retract calculation; no material selected uses explicit baseline defaults (2 s normal, 25 s bottom, 5 mm lift at 3 mm/s, 2 s rest). Firmware release behavior/heating is not modeled. Volume is calculated after the background scan; material cost uses editable USD/litre, persisted locally. A missing/zero price shows Enter resin price rather than inventing a cost. Opened PP1 uses file summary timing/volume where available.
- Header action now says Send to printer with tab-height padding and matching rounded styling. It is disabled with an explanatory tooltip because current PrinterLink is read-only and the P1 HTTP upload/auth/verification path is not implemented. Full-resolution Export Print File remains in File menu. Research reference https://raw.githubusercontent.com/modrzew/hass-anycubic-photon-p1/main/docs/protocol.md lists upload auth as unknown; do not guess an upload/start operation or claim sending works.
- Validation: 74 tests executed, 2 existing optional integrations skipped, zero failures. Tests cover attached/detached/diagonal regions, first-layer and empty-gap semantics, analysis dimensions, volume/cost units and timing behavior. Metal shader/pipeline compile passes. Final Release build and git diff --check pass after camera-sharing and cleanup. No UI automation or test print performed.

## Support raft surface union and Prepare printer status — 2026-10-31

Confirmed the print pipeline already unions analytic support-disc spans with model spans before pixel exposure. Overlapping pads do not double-expose pixels and do not require a 3D Boolean for Resinroom PP1 output. The flicker was from the preview emitting a separate coplanar cap for each overlapping pad, with interpolated normals.

Replaced those pads with one unioned 2D polygon footprint (CoreGraphics nonzero-winding normalization) extruded once. Caps use non-overlapping trapezoid triangulation; perimeter walls exclude internal overlap boundaries. Holes and disconnected islands are retained. Removed hidden bottom caps of bed-landing pillars at the pad-top junction. No z offsets/depth bias, no expensive general 3D Boolean, and no changes to the analytic slicing geometry. This remains a display mesh, not a claim of a manifold support STL suitable for downstream mesh Boolean/export; any future support-mesh export needs its own solid/topology validation.

Added PrinterStatusBadge beside the selected printer name in Prepare: Offline / Connecting / Online / reported Idle or active state, with a colored dot and detailed status tooltip. It observes PrinterLink directly so updates are live, and adds no new network/control operations.

Validation: 78 tests executed, 2 existing optional integrations skipped, zero failures. New tests cover duplicate/overlapping cap coverage, disconnected pads, ring holes, and equality of duplicate-disc print raster exposure. Release build and git diff --check passed. User visual test: rotate over overlapping bases, then observe the status badge beside Photon P1.

## Integrated window header — 2026-10-31

Removed the separate native title strip using the hidden-title-bar window style and extended the workspace into the top safe area. The main header is 56 pt high, with space reserved for the real macOS traffic-light controls before the Resinroom logo. Tabs remain centered independently. Empty header areas support native window dragging through an AppKit background view.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: traffic lights and logo share the main header without overlap, tabs switch normally, and empty header space drags the window. Next: user visual confirmation, then continue full-resolution island validation and printer-transfer protocol investigation from the existing backlog.

## Supports panel layout and single enable switch — 2026-10-31

Supports now has an 18 pt semibold heading with one unlabeled switch. Removed the separate Show/Generate controls: the heading switch controls generation for both Prepare display and sliced/exported output, using the existing persisted exportWithSupports preference. Changing it schedules or clears the viewport plan and invalidates the slice revision. The previous independent showSupports preference is no longer used. Parameter rows use matching 78 pt numeric fields, trailing text alignment, fixed-width units, right-aligned controls, and subtle dividers; the preset and bracing controls follow the same row layout. Settings are disabled when supports are off.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: heading/field alignment and toggling supports off/on across Prepare and Preview. Shared backlog remains full-resolution island validation and printer-transfer protocol investigation.

## Prepare panel limited to print settings — 2026-10-31

Removed selected-object names, dimensions, and selection summaries (including the calibration-block geometry summary) from Prepare's left panel. It now contains only printer, material, and support settings. Geometry summaries and mesh diagnostics remain available in Preview. Removed the trailing divider below Prepare settings.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. Manual check: select the calibration block or multiple parts and confirm the left panel stays focused on print settings. Next backlog remains full-resolution island validation and printer-transfer investigation.

## Preview viewport space and diagnostics — 2026-10-31

Removed Preview's Sliced layers header and entire left sidebar. Model/mesh diagnostics now share the existing right-hand scroll panel with estimates and layer checks; model selection buttons still reveal detailed mesh results. Removed the Preview mode bar. Split (default), Slice, and 3D Slice are now compact icon-only overlay buttons at the viewport's top-left, with green selection, tooltips, and accessibility labels. Kept the shared bottom layer scrubber; workspace operation progress/cancellation appears as a floating bottom overlay rather than a header.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: switch all three icons, scrub layers, select a model in right-side checks, and confirm Prepare's layout is unchanged. Next backlog remains full-resolution island validation and printer-transfer investigation.

## Matching header action buttons — 2026-10-31

Matched Send to printer to Import model: 16 pt horizontal / 10 pt vertical padding, 12 pt continuous corners, dark-grey fill, and matching hit shape. Send remains disabled until wireless transfer is implemented. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Next: manual visual confirmation; existing slicing/transfer backlog unchanged.

## Vertical camera navigation controls — 2026-10-31

Moved camera controls into MetalViewport so Prepare and 3D Preview share a vertical stack beneath the orientation cube: zoom, pan, focus, projection. Zoom supports vertical dragging (up zooms in) and click-to-zoom-in; pan supports dragging in both axes, using the existing camera navigation math. Focus frames selected parts, or all parts when none are selected. Projection toggles perspective/orthographic and reflects the current/restored camera state in its icon and tooltip. Removed the viewport Home/reset button. Native buttons include tooltips/accessibility labels and do not edit model transforms.

Validation: final `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: drag zoom/pan beneath the cube, focus a selection, and toggle projection in Prepare and 3D Preview. Existing slicing/transfer backlog unchanged.

## Circular camera buttons — 2026-10-31

Changed the four 32 pt viewport camera buttons to circular backgrounds (16 pt radius), shared by Prepare and 3D Preview. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Manual visual check remains with the user; existing slicing/transfer backlog unchanged.

## Plasticity-inspired orientation gizmo — 2026-10-31

Restyled the 72 pt orientation widget with solid grey side faces, a warm tan top, and colored X/Y/Z axis lines and circular labels following the actual camera basis. Removed the circular backdrop and tiny face-name text. The hovered face now shows a lighter inset quadrilateral and a pointing-hand cursor to indicate face snapping. Reduced the cube drawing scale to leave room for the axis markers without increasing the widget footprint. Face hit testing uses the matching scale; face snapping, right-click six-view menu and drag orbit remain unchanged. Axis markers are orientation labels, not new snap targets.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: orbit, hover each visible face for the inset, and click to snap in Prepare/3D Preview. Existing slicing/transfer backlog unchanged.

## Remove header branding — 2026-10-31

Removed Resinroom's logo/text and their leading spacer from the main header, retaining native traffic lights, centered workflow tabs, and right-side action buttons. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Prepare settings cards and matching headlines — 2026-10-31

Printer and Material headings now match Supports at 18 pt semibold. Printer, Material, and Supports each use a shared rounded-card style (14 pt continuous corners, subtle grey fill, 12 pt internal padding). Replaced inter-section dividers with 12 pt gaps; parameter dividers inside Supports remain. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Manual visual check remains with the user; existing slicing/transfer backlog unchanged.

## Build plate front designation — 2026-10-31

Added a mint FRONT label and a short accent along the plate's -Y edge, matching the orientation cube's Front convention. Text is rasterized once with CoreText into a mipmapped texture and composited in the existing plate shader, so it follows the plate through orbit/zoom and introduces no coplanar text geometry or z fighting. Shared by Prepare and 3D Preview; print geometry/raster output is unchanged. This identifies the app's logical front; physical printer orientation still needs hardware validation.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-shader.swift` (Metal shader/pipeline compilation), and `git diff --check` passed. No UI automation. Manual check: FRONT is legible along the grid edge when orbiting/zooming and agrees with the cube's Front view. Existing slicing/transfer backlog unchanged.

## Printer card hierarchy — 2026-10-31

Added a Printer headline matching Material/Supports, with the selected printer name (Photon P1 fallback) in smaller text and its existing live status pill on the row below. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Unified blue accent — 2026-10-31

Added AppTheme in ResinroomApp.swift with one shared blue RGBA value for SwiftUI and Metal. Replaced green accents in tabs, view-mode buttons, headings, support switch, online/idle status, model selection, slice sections, and the FRONT plate marker. Applied the shared tint to the window's SwiftUI hierarchy and changed selected-button text to white. Metal receives the same accent through a matching added uniform on Swift/Metal sides, avoiding a separate shader color constant. Axis colors and semantic warning/error colors remain distinct.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-shader.swift` (Metal shader/pipeline compilation), old-green-accent search, and `git diff --check` passed. No UI automation. Manual check: consistent blue throughout Prepare/Preview/Device and correct plate/selection rendering. Existing slicing/transfer backlog unchanged.

## Gizmo rear-axis occlusion — 2026-10-31

Corrected axis-marker draw order: rear-facing markers render before the cube faces, so overlapping portions are occluded. Front-facing markers render after the faces. Rear markers outside the silhouette remain visible, allowing all three labels when their positions permit. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Manual check: orbit through the reported view and confirm Y no longer floats over a nearer face. Existing slicing/transfer backlog unchanged.

## Upright external FRONT label — 2026-10-31

Corrected the label texture's vertical UV direction after user visual feedback. Moved FRONT to a separate transparent quad at Y -75…-67 mm, leaving a 4 mm gap beyond the plate's -63 mm front edge. The label shares plate lowering/orientation but has no overlapping plate surface. Enabled standard alpha blending for smooth text edges and discarded transparent texels. The blue front-edge marker remains on the actual plate; grid/print dimensions are unchanged.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-shader.swift`, and `git diff --check` passed. User visual check: FRONT is upright from the front-facing view and sits outside the grid. Existing slicing/transfer backlog unchanged.

## Distinct card header bands — 2026-10-31

Refactored PrintSettingsCard into a shared header/content container. Printer, Material, and Supports now have full-width lighter header bands, 18 pt semibold headings, separate body padding, and one rounded outer clip. Supports' enable switch sits in the header band. This matches the user's supplied example without adding inter-section dividers.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. User visual check: header/body contrast and rounded top corners across all three cards. Existing slicing/transfer backlog unchanged.

## Printer metadata moved out of viewport — 2026-10-31

Moved Single vat and the nominal 223 × 126 × 230 mm build dimensions beneath Photon P1 in Prepare's Printer card. Removed the top-left Prepare/printer/dimensions text overlay from the viewport. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Smaller settings headlines — 2026-10-31

Reduced shared Printer/Material/Supports headings from 18 to 16 pt semibold. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Inline vat designation — 2026-10-31

Printer row now reads “Photon P1 • Single Vat” (using the selected printer's name), with the live status pill alongside and dimensions beneath. Removed the separate vat line. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## 14 pt section headlines — 2026-10-31

Set shared Printer/Material/Supports headings to 14 pt semibold per user request. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Compact transform toolbar alignment — 2026-10-31

Removed the transform picker's oversized fixed-width wrapper so it uses its natural width at the toolbar's 12 pt left inset. Removed “Select a part to transform it” and its empty-state divider. Selected-object numeric controls and far-right Arrange remain. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Missing supports on compound rotations — 2026-10-31

Reproduced the user's single-tip failure with four corner-balanced calibration-box rotations: the strict 45° face-normal cutoff rejected every downward face, leaving only the lowest vertex. Added the regression before the fix and confirmed failure. Replaced the hard cutoff with continuous density reduction: downward faces at/below Overhang angle retain full density; steeper faces retain more widely spaced contacts, up to roughly four times the base spacing near vertical. Upward/truly vertical faces remain excluded. Lowest-point/edge priority, downward landing checks, on-part contacts and braces remain. Added cancellation checks within large face-sampling loops and a tooltip explaining the angle setting's density role. The same planner serves Prepare, Preview and supported print export.

Validation: `bash Scripts/test.sh` executed 81 tests, 2 existing optional integrations skipped, zero failures (79 passed); installed library validation checked 42 P1 presets. Regressions cover four compound rotations retaining distributed contacts, no density collapse at 44.9/45/45.1°, and angle-dependent density without losing steep-face attachment. Existing overlap/clearance, export readback, determinism and bracing tests pass. `bash Scripts/build.sh` Release build and `git diff --check` passed.

Manual check: rotate the calibration block through the previously failing orientations and compare underside coverage. Supports remain unvalidated in physical prints; this fixes geometric contact omission, not a mechanical/peel-strength guarantee. Next: full-resolution island validation and physical support calibration, plus the existing printer-transfer investigation.

## Automatic lift out of the build plate — 2026-10-31

Added BuildPlate.raiseToPlate for edited objects: finds the lowest actual transformed mesh vertex, raises only when below Z=0, and preserves rotation/scale/XY. Numeric transforms apply the correction before committing; gizmo drags allow temporary intersection but lift on release, in the same undo step. Multi-selection lifts as one group to preserve offsets; intentionally elevated models retain their height. No-op corrections create no undo step. Import already centers/drops models; project loading and explicit Drop behavior are unchanged. Existing worldBounds/build-volume checks remain conservative transformed bounding-box checks, separate from this exact mesh-floor calculation.

Validation: `bash Scripts/test.sh` executed 84 tests, 2 optional skips, zero failures (82 passed). New regressions cover rotation/scale correction, unchanged XY/orientation, group spacing and unselected objects, positive height/idempotence, and actual vertex contact versus an empty bounding-box corner. `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation. Manual check: rotate or move below the plate and release, try a negative numeric Z, then undo/redo; test a multi-selection and an intentionally floating model. Existing slicing/transfer backlog unchanged.

## User-supplied application icon — 2026-10-31

Added App/Assets.xcassets with AppIcon.appiconset using the user's supplied cyan/purple/pink resin-printer artwork. Preserved the original 1024 px PNG exactly and generated the required macOS 16–1024 px variants with sips (all 10 1x/2x slots). Added the asset catalog to Xcode resources and configured AppIcon for Debug and Release. No artwork regeneration or redesign.

Validation: `bash Scripts/build.sh` Release build, `plutil -lint Resinroom.xcodeproj/project.pbxproj`, and `git diff --check` passed. Verified the built bundle contains AppIcon.icns, Assets.car, and CFBundleIconFile metadata; all icon slots reference existing files, and the 1024 px source matches the supplied image's SHA-256. No UI automation. Existing slicing/transfer backlog unchanged.

## Explicit Dock icon at launch — 2026-10-31

User still saw a generic Dock icon after reopening and targeted Launch Services re-registration. Confirmed the running app path is the new Release build, both CFBundleIconFile/CFBundleIconName are AppIcon, and NSImage decodes the bundled .icns successfully with four representations. Added explicit NSApp.applicationIconImage assignment from that resource in applicationDidFinishLaunching, avoiding reliance on development-bundle icon cache refresh. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. No global Dock/cache reset or UI automation. User visual confirmation pending; existing slicing/transfer backlog unchanged.

## Replacement rounded app icon — 2026-10-31

User confirmed the Dock icon works and supplied replacement orange/red R artwork. Preserved it in Artwork/AppIcon-source.png. Added Scripts/generate-app-icon.swift to deterministically regenerate all seven PNG sizes for the existing ten macOS icon slots. Artwork sits inside an inset rounded rectangle with transparent outer margins (64 pt inset, 200 pt corner radius on a 1024 pt canvas), fixing the previously square silhouette. Existing explicit Dock-icon loading remains.

Validation: `swift Scripts/generate-app-icon.swift`, Release build (`bash Scripts/build.sh`), and `git diff --check` passed. AppKit bitmap checks verified all sizes, zero alpha at canvas and rounded corners, and opaque artwork inside the mask. No UI automation or artwork regeneration. Existing slicing/transfer backlog unchanged.

## Updated R icon artwork — 2026-10-31

Replaced Artwork/AppIcon-source.png with the user's latest, tighter-framed R artwork and regenerated all icon sizes with the same approved rounded mask and transparent padding. `swift Scripts/generate-app-icon.swift`, Release build (`bash Scripts/build.sh`), and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Glass chamber icon variant — 2026-10-31

Replaced the icon source with the user's red/orange glass-chamber artwork and regenerated all sizes using the approved rounded mask/padding. `swift Scripts/generate-app-icon.swift`, Release build (`bash Scripts/build.sh`), and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Frosted amber app icon — 2026-10-31

Replaced the icon source with the user's frosted amber rounded-square artwork and regenerated all macOS icon sizes with existing transparent padding/mask. Icon generation, Release build (`bash Scripts/build.sh`), and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Selected amber icon revision — 2026-10-31

Updated the icon source to the user's latest amber image (attachment 66ac9a7b), preserving its transparency and using the existing icon generator/padding. Icon generation, Release build (`bash Scripts/build.sh`), and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Reddish-orange accent and darker viewport — 2026-10-31

Changed AppTheme's shared accent from blue to reddish orange (0.96, 0.24, 0.075), affecting workflow/mode selection, section accents, toggles, selected geometry, layer sections and FRONT marker. Applied both tint and accentColor to the SwiftUI window hierarchy. Darkened the Metal viewport background and plate fill, with dimmer grid/border colors to keep the plate readable without the previous bright slate appearance. Axis and warning/error colors retain their semantic meanings.

Validation: Release build (`bash Scripts/build.sh`), Metal shader/pipeline check (`swift Scripts/check-shader.swift`), and `git diff --check` passed. User visual check: orange accents and darker Prepare/3D Preview surroundings. Existing slicing/transfer backlog unchanged.

## Continuous app-icon crop — 2026-10-31

Updated icon packaging to clip the artwork to SwiftUI's continuous rounded rectangle instead of ordinary circular corners. Uses an 824 pt footprint with 100 pt margins and a 185 pt continuous corner radius on the 1024 pt canvas. Added 5% artwork bleed within that clip so the image's existing rounded edges do not define a competing outer silhouette. Source artwork remains unchanged; regenerated all sizes.

Validation: icon generation, Release build (`bash Scripts/build.sh`), `git diff --check`, and AppKit bitmap checks for every size/transparency passed. Inspected only the generated asset file (no live UI capture/automation). User Dock visual confirmation pending. Existing slicing/transfer backlog unchanged.

## Darker UI and neutral controls — 2026-10-31

Added a shared darker AppTheme.background for Workspace/Preview. Default SwiftUI buttons now use a shared neutral dark-grey style with white labels, pressed feedback and disabled opacity (including Add sample block). Empty-state file/sample actions use this style too. Material and support-preset dropdowns override orange tint with grey/white styling. Explicit custom workflow/mode buttons, primary styled actions, and orange switches retain their existing selection semantics.

Validation: Release build (`bash Scripts/build.sh`) and `git diff --check` passed. No UI automation. User visual check: darker chrome, neutral material/preset dropdowns and sample buttons. Existing slicing/transfer backlog unchanged.

## Exact background colors — 2026-10-31

Set main UI background to #000000, Metal viewport background to #0F0F0F, and plate fill to #151515. Converted the requested sRGB grey values to linear values for Metal's bgra8Unorm_srgb target so they encode to the requested display colors. Grid/border and existing card/control styling remain separate from these base fills. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Selection silhouette outlines and lighter plate — 2026-10-31

Replaced selected-model fill tint with an external reddish-orange silhouette outline; normal model shading remains (existing out-of-volume warning fill still applies independently). A reusable per-drawable-size R8 mask renders selected objects against the completed scene depth, then a screen-space pass expands only the visible silhouette by 1.5 logical points. Hidden objects are not outlined through occluders; multiple selections share the mask. Transform gizmos render afterward. Mask allocation is reused, and extra passes run only with a selection in Prepare. Added sRGB-to-linear accent conversion for the shader accent so the outline/FRONT marker match the UI's orange. Plate fill changed to requested #1D1D1D with correct linear conversion.

Validation: Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Expanded `swift Scripts/check-shader.swift` to compile base/mask/outline pipelines and perform small offscreen GPU renders verifying depth rejection of hidden selection, exterior outline pixels, unchanged interiors and requested outline thickness. All checks passed; no UI automation/capture. Manual check: single/multiple selection, overlapping models, orbit/zoom, and transform handles. Existing slicing/transfer backlog unchanged.

## Sidebar palette matched to reference — 2026-10-31

Updated shared settings cards to #232323 headers and #151515 bodies. Material/preset dropdowns and support numeric fields use #262626 backgrounds with white text; fields use a plain inner editor so a native bezel no longer competes with the requested fill. Shared regular buttons also use this control background. Support property separators extend to the card edges and use #303030, darker than the reference's lines. Main black UI and orange active-state accents remain.

Validation: sampled only the user-supplied image file (no UI capture); Release build (`bash Scripts/build.sh`) and `git diff --check` passed. User visual check: card contrast, neutral controls and darker property separators. Existing slicing/transfer backlog unchanged.

## Exact header and separator shades — 2026-10-31

Set shared panel headers to #1D1D1D and support property separators to #242424 per user request. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing slicing/transfer backlog unchanged.

## Dropdown widths and alignment — 2026-10-31

NeutralDropdown now expands its content/background to the offered width, making the material selector fill the card's padded interior. Support preset uses the same 78 pt width as numeric inputs with a matching empty 22 pt unit column and 4 pt gap, aligning both dropdown edges with the input boxes below. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. User visual confirmation remains manual. Existing slicing/transfer backlog unchanged.

## Viewport box selection — 2026-10-31

Added left-drag marquee selection in Prepare: a drag of at least 4 logical points draws an orange box and selects intersecting model geometry on release. Shift adds to the starting selection; ordinary box selection replaces it (an empty box clears it). Escape cancels. Plain clicks still perform nearest-triangle picking, now on mouse-up so a potential box drag does not change selection prematurely. Transform-handle drags keep priority; Option navigation and middle-button navigation remain. Preview remains read-only. Multi-selection uses existing object list, group transform and silhouette outlines.

New ResinroomCore.BoxSelection clips actual transformed mesh triangles to the marquee and Metal depth range in homogeneous coordinates, avoiding projected-bounds false positives and behind-camera selection. A conservative bounds broad phase skips unrelated objects. Selection is intentionally through geometry (includes occluded parts), runs off the main thread, supports cancellation, and discards results if plate geometry changed. The marquee overlay is a local passive NSView rather than broad SwiftUI updates during dragging.

Validation: `bash Scripts/test.sh` executed 90 tests, 2 existing optional skips, zero failures (88 passed). Six new regressions cover multi-part/depth selection, all four drag directions, triangle/box intersections without contained vertices, empty areas inside bounds, near/far/behind-camera clipping, cancellation and empty/offscreen boxes. Release build (`bash Scripts/build.sh`), offscreen GPU/pipeline checks (`swift Scripts/check-shader.swift`), and `git diff --check` passed. No UI automation. Manual check: drag around several parts, Shift-drag additional parts, Escape, single clicks, and drag a transform handle. Existing slicing/transfer backlog unchanged.

## Collapsible Objects sidebar — 2026-10-31

Objects now starts collapsed, giving the viewport its space. A sidebar.right icon at the right of the Prepare tool strip opens it. When expanded, the same icon replaces the object-count label in its header and collapses it again. Removed the whole Workspace Preview / Add sample block footer; retained the object list and duplicate/delete controls. Empty-plate sample import remains available in the viewport. Expansion state is local UI state, not persisted to projects or preferences.

Validation: Release build (`bash Scripts/build.sh`), removed-footer text search, and `git diff --check` passed. No UI automation. Manual check: launch collapsed, expand/collapse using the icon, and select/duplicate/delete from the expanded panel. Existing slicing/transfer backlog unchanged.

## Window/Dock import and FBX/STEP support — 2026-10-31

- Model import now accepts STL, OBJ, FBX, STEP and STP through Import model, file drops anywhere in the main window, and AppDelegate file/URL-open handlers used by Dock/Open With. Registered the real macOS STL/OBJ/FBX identifiers and an imported STEP type in Info.plist. Cold-launch file requests wait until Workspace attaches. Import model accepts multiple files; all entry routes share a sequential queue. STL/OBJ prompt for source units, with sheet dismissal coordinated before advancing. FBX/STEP read embedded units automatically. Errors pause the queue until dismissed; cancelling an active import clears the rest. Each file becomes one part, retaining internal instance/assembly placements; Arrange can separate newly imported parts.
- Added a bundled ~3.8 MB arm64 model-import helper: ufbx 0.11.5 for binary/ASCII FBX, and Truck pinned at 1ca3214e537004d466addbd85d6375807147a426 for STEP B-rep tessellation. This is CAD import only; Swift slicing/supports remain independent. No Open CASCADE, PrusaSlicer, installed Blender/CAD app, Rosetta, or runtime Rust dependency. STEP analytic/available NURBS surfaces and assemblies tessellate at target 0.02 mm tolerance; conversion-based inches and SI units convert to mm. FBX instances/node transforms, axes and mirrored winding are baked into geometry. Animations are ignored (source mesh pose); external files/textures are not read.
- Worker output is bounded binary STL, revalidated by the existing Swift mesh reader. Limits: 256 MB input, five million triangles, 65-second wall timeout, worker CPU/data limits, ufbx allocation caps, cancellation kills/reaps the worker, bounded error-log reading, temp-file cleanup. Known unsupported/missing STEP faces/tessellations fail rather than knowingly returning a partial shell. Mixed length-unit contexts, missing supported physical units, non-radian angle units and other unsupported STEP entities report errors; this is not universal coverage of every STEP schema. Supported curved/assembly fixtures pass.
- Xcode builds/copies/signs the helper automatically. ImportHelper/Cargo.lock pins dependencies; third-party notices ship in App/ThirdPartyNotices.txt and the app bundle. Build/test docs and PLAN updated, including the replacement of the earlier planned hand-written STEP importer with this small CAD-only worker. Rust is a build-time requirement; a stable toolchain is currently isolated in /private/tmp/resinroom-cargo and /private/tmp/resinroom-rustup. Cargo caches and output stay outside Dropbox under /tmp/resinroom-import-build.

Validation: `bash Scripts/test.sh`: 100 executed, 2 existing optional skips, zero failures (98 passed), with 42 installed P1 material presets validated. Ten new importer tests cover ASCII/compressed-binary FBX, centimetres/node translation, reflection winding, STEP/STP, metres/inches, cylinder/torus hole, assembly placement, malformed/unsupported geometry, cancellation before/during worker execution, and timeout. Also exercised cone/sphere/torus/assembly CLI fixtures, checked standalone bundled FBX and STEP execution with an empty environment, arm64/system-only linkage, deep/strict app code-sign verification, plist/script syntax, `swift Scripts/check-shader.swift`, and `git diff --check`. Final Release build passed.

No UI automation/capture was used. Next manual validation: single/multiple window drops, warm/cold Dock drops, cancelling/skipping unit prompts, and representative user FBX/STEP files. Import format limitations are in README. Existing full-resolution island/support-print validation and wireless-transfer backlog remains.

### Finder registration follow-up

Final OS metadata verification found STEP still resolving dynamically: the custom 3D-content type lacked public.data conformance, which Finder/open-panel lookup expects. Corrected both imported model declarations, incremented CFBundleVersion to 2, and confirmed STL/OBJ/FBX/STEP/STP all resolve to declared file-data types. Runnable builds now install/update ~/Applications/Resinroom.app via Scripts/run.sh, verify its signature, unregister the temporary build as an Open With handler, register the stable app, and launch it. The destination must carry Resinroom's bundle identifier before it can be updated. Both run/relaunch scripts retain the user's discard-unsaved development workflow. Source stays in Dropbox; build caches stay temporary.

Validation: final Release build, run/relaunch shell syntax, diff checks, and actual Launch Services lookups passed for all five extensions. The installed copy was launched; manual window/Dock drop interaction remains for the user, with no UI automation.

## Full-hand pan icon — 2026-10-31

Replaced the viewport pan button's hand.draw symbol with hand.raised.fill, showing an open full hand. Shared by Prepare and 3D Preview. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing backlog unchanged.

## Paired projection grid icons — 2026-10-31

Projection toggle now uses matching native vector template icons inspired by the supplied Blender references: a square 3×3 grid for orthographic mode and a receding trapezoid grid for perspective. Both show the current camera mode; the tooltip/accessibility label describes the switch action. Existing circular button background and camera behavior remain. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing backlog unchanged.

## Flipped outline pan hand — 2026-10-31

Changed pan to the unfilled hand.raised symbol and vertically mirrored its template image, per user request. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing backlog unchanged.

## Dropdown arrows pinned to trailing edge — 2026-10-31

Replaced the borderless-picker styling modifier with a shared NeutralDropdown menu component: selected text, flexible spacer, and a fixed trailing up/down chevron inside the existing grey rounded background. Material remains full width; Preset keeps the numeric-field width and unit-column offset. Source-units and Device printer selectors use the same component. Embedded inline pickers preserve native selection/checkmarks and existing bindings; the segmented transform tool control is unchanged. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Manual visual/menu interaction confirmation remains with the user; existing backlog unchanged.

## Default orthographic viewport — 2026-10-31

Camera now starts in orthographic projection, including Home resets. Projection toggling and sharing the user's current camera between Prepare/3D Preview remain. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Existing backlog unchanged.

## Subtle viewport background gradient — 2026-10-31

Added a screen-space Metal background pass fading from black at the top to #1D1D1D charcoal at the bottom in Prepare/3D Preview. It stays fixed while orbiting and renders before geometry with depth writes disabled. Build-plate fill remains #1D1D1D. Extended offscreen shader checks to verify gradient direction and brightness alongside selection-mask/outline behavior. Release build (`bash Scripts/build.sh`), `swift Scripts/check-shader.swift`, and `git diff --check` passed. Existing backlog unchanged.

## Upright pan hand with left thumb — 2026-10-31

Corrected the outline hand transformation to horizontal mirroring instead of vertical mirroring. Fingers now point up and the thumb is on the left. Verified the isolated generated symbol asset (no live UI capture), Release build (`bash Scripts/build.sh`), and `git diff --check`. Existing backlog unchanged.

## Restore native dropdown styling with trailing arrows — 2026-10-31

User rejected the custom Menu redesign. Restored Source units and Device printer selectors to their pre-redesign controls. Material/Support preset now use native borderless NSPopUpButton controls inside the previous #262626 rounded background with 8 pt horizontal / 4 pt vertical padding. A popup-cell subclass reserves title space and draws the up/down arrow at the actual trailing edge instead of next to the text; the native menu/keyboard selection behavior is retained. Material stays full width and Preset stays aligned to 78 pt numeric inputs. Values remain keyed by IDs, including distinct menu options with duplicate displayed titles and saved material profiles. Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Manual appearance/menu interaction confirmation remains with the user; existing backlog unchanged.

## Dithered viewport gradient — 2026-10-31

Added pixel-locked monochrome dithering in display space before decoding to the sRGB render target. Variation is limited to one 8-bit display level to break up dark gradient bands while preserving the existing black-to-#1D1D1D colors, without animated noise or colored speckles. Extended offscreen GPU checks to verify adjacent shades, neutral RGB, and average brightness.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-shader.swift`, and `git diff --check` passed. No live UI capture/automation; user should inspect the gradient on their display. Existing backlog unchanged; next step is manual visual confirmation.

## Blender-style constrained transform handles — 2026-10-31

Move/Scale now have X/Y/Z handles plus outlined YZ/ZX/XY plane rectangles, highlighted/filled on hover. Single-axis scaling now constrains that axis rather than uniformly scaling the whole model. Move has a camera-plane center ring; Scale has an outer uniform-scale ring. Rotation uses front-facing colored axis arcs and an outer view-axis ring. Drawing and picking share the handle shapes, including plane interiors and tips; nearly end-on linear handles and edge-on rectangles are hidden. Rotation uses actual ray/axis-plane angles, with projected front-arc picking when the plane is edge-on. Gizmos retain constant screen size, group pivot, Shift snapping, Escape restore, single-step undo, and raise-to-plate on release.

Transform now persists an optional full linear deformation for exact world-axis stretching of rotated parts/groups (including shear), without baking/resampling source meshes. Existing project transforms decode unchanged; save/reopen preserves new deformation. Subsequent rotate/uniform-scale retain it. All bounds/picking/support/slicing consumers already use the transform matrix; Metal lighting now uses cofactor normals for nonuniform transforms. Numeric scale remains a uniform multiplier.

Validation: `bash Scripts/build.sh` Release build passed; `bash Scripts/test.sh` executed 105 tests, 2 optional skipped, zero failures, and validated 42 installed P1 material presets. Five new tests cover axis/plane constraints, singular views, angle wrap, exact rotated-part world scaling/inversion, legacy decoding/new serialization, and subsequent rotation/scaling. `swift Scripts/check-shader.swift` and `git diff --check` passed. No live UI capture/automation. Next: user manual checks of handle picking/drag feel in ortho and perspective, group transforms, Shift/Escape/Undo, and Preview after constrained scaling; existing printing backlog unchanged.

## Focus icon center circle — 2026-10-31

Added a centered outline circle to the existing viewfinder/crop-mark symbol for the shared Prepare/3D Preview focus camera button. Keeps the current corners, template tint, circular button background and focus behavior. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No live UI capture/automation. Next: user visual check; prior gizmo/manual printing backlog unchanged.

## Auto-prepare orientation/layout/support workflow — 2026-10-31

Added Auto-prepare immediately right of Arrange in the Prepare toolbar. Operates on the whole plate, evaluates 48 deterministic orientations per part using up to 2048 distributed triangle samples, and scores broad horizontal faces, downward projected area, approximate support height, height and footprint. Retains existing model scale/deformation, IDs, mesh data, resin selection, exposure profile and valid custom support settings. Tries six score/compact shelf-layout strategies, reserving support-pad radius plus 3 mm plate margin and 5 mm separation between support envelopes. Includes support lift in build-height fit. Builds the actual support plan/preview mesh before committing, checks contacts and final support bounds, then enables supports. No fit/error/cancel leaves the plate unchanged; stale results cannot overwrite newer plate/settings revisions. Runs in a detached worker, reports phases, and provides Cancel. Camera returns to the whole plate on success.

Workspace undo history now captures support enablement/settings along with geometry/material, so one Undo restores the complete pre-Auto-prepare setup and Redo restores the suggestion. Existing move/arrange/import history uses the same snapshot. Reuses the successful support plan instead of immediately generating it again. Ordinary support preview updates still follow manual edits.

Validation: `bash Scripts/build.sh` Release build passed. `bash Scripts/test.sh` executed 111 tests, 2 optional skipped, zero failures; validated 42 installed Photon P1 material presets. Six new tests verify tilt/determinism, whole-plate pad clearance, exact dimensions after existing nonuniform deformation, true support-lift fit failures, cancellation at entry/during search, invalid inputs, and no-fit packing rollback. `git diff --check` passed. No UI automation, screenshots, or printer operations.

Limitations: heuristic suggestions, not PreForm's proprietary algorithm or an optimal/physically validated setup. No cosmetic surface preferences, automatic hollowing/drain holes, suction-cup analysis or per-layer island-driven orientation search. Current shelf packing can reject plates that manual nesting could fit. Review in Preview; supports remain unproven in prints. Next: user manual test with a representative model/batch, Cancel and Undo/Redo (especially starting with supports off), then review layers/islands; physical support/calibration testing remains outstanding.

## Keep initial keyboard focus out of support fields — 2026-10-31

Viewport now sets itself as its window's initial first responder and requests keyboard focus once when attached. This prevents AppKit from automatically selecting the first editable sidebar field (Support Spacing) on launch/Prepare entry; scene updates do not repeatedly reset focus. Clicking a text field still edits normally, and native keyboard/accessibility navigation remains available. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots; user should check launch and returning to Prepare, then click/edit Spacing. Prior Auto-prepare manual/print validation backlog remains.

## Native Apple icon silhouette instead of approximate rounding — 2026-10-31

User reported the custom continuous rounded rectangle still looked unlike other Mac icons. Removed the hand-tuned SwiftUI corner radius from `Scripts/generate-app-icon.swift`. Added a reusable minimal macOS Icon Composer mask document under Artwork, based on Xcode's installed template structure. The generator invokes Apple's bundled Icon Composer `ictool` (not the `xcrun ictool`/asset compiler wrapper) to export the macOS silhouette, then uses its alpha to clip the original artwork. No extra glass/color effects are copied from the exporter. Retains the standard 824/1024 tile and 100 px margins for the legacy ICNS catalog; 10% source bleed prevents the artwork's original rounded edges creating a second competing outline. Artwork source remains unchanged. Instructions are in Artwork/README.md. No GUI tool was opened.

Validation: `swift Scripts/generate-app-icon.swift` passed alpha containment, opaque-interior, transparent-margin/corner checks and regenerated all seven PNG sizes. Inspected the generated asset only, without a live UI capture. `bash Scripts/build.sh` Release build passed. Decoded the built AppIcon.icns with iconutil; all four emitted ICNS renditions have alpha exactly matching the verified generated assets. `git diff --check` passed. Next: user Dock appearance confirmation; prior Auto-prepare/manual print validation backlog remains.

## Joined, antialiased transform gizmos with matching axis colors — 2026-10-31

Replaced Metal gizmo triangle-strip drawing with a transparent, non-interactive native vector overlay above the scene. Plane rectangles are single closed NSBezierPaths with mitered joins, so corners meet without gaps. Axis/ring strokes use joined paths and coverage antialiasing at native backing scale; arrowheads use single closed fills and scale boxes use one projected convex-hull fill, avoiding internal triangle seams. Drawing projects the same world-space shapes used for picking; transform constraints and drag math are unchanged. The overlay repaints only the old/new gizmo bounds and lets all pointer events reach the viewport/camera controls. Prepare and 3D Preview share it; Preview's empty selection keeps transform handles hidden.

Orientation cube and transform handles now share one exact AppKit RGB palette (existing camera-gizmo colors). Removes the previous pale Metal appearance caused by treating display RGB values as linear values on the sRGB target. Hover highlight remains yellow. No global scene MSAA or extra full-frame Metal render targets were introduced.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-gizmo.swift` (native offscreen corner coverage, hollow rectangle, antialiased pixels, scale-tip hull at 1×/2×), `swift Scripts/check-shader.swift` (selection/gradient GPU regressions), and `git diff --check` passed. No live UI capture/automation. Next: user visual/drag verification of plane squares, move/rotate/scale edges and shared colors while orbiting; prior Auto-prepare and physical print validation backlog remains.

## Delete/Backspace, Cmd-D and nearby free duplicate placement — 2026-10-31

Prepare now handles both macOS delete key codes (Backspace/Delete and forward Delete) in the viewport, plus native delete commands from the Objects list/workspace. Added Edit → Duplicate Selected with Cmd-D and a viewport fallback. Keyboard actions leave NSTextView/field-editor text editing alone. Busy operations, Preview/Device, and active transform interactions guard against object edits. Existing Duplicate/Delete buttons use the same operations and now advertise shortcuts.

Replaced the fixed +10 mm duplicate offset with SceneDuplicator. Keeps source mesh identity/data, rotation, scale/deformation, height, and relative group offsets; assigns new part IDs and selects the copies in one undoable change. Existing objects never move. A bounded center-space sweep finds a nearest free XY position for the duplicated selection's bounding-box envelope, checking obstacle/plate edges and merged forbidden intervals. Reserves 5 mm separation and 3 mm plate margin; expands both copies and obstacles by current support-pad radius when supports are enabled, and checks lifted height. Verifies final Float geometry after the Double search. No fit/error leaves the plate untouched. Conservative group envelopes can reject placements where separate manual nesting would fit; no polygon nesting is claimed.

Validation: `bash Scripts/build.sh` Release build passed; `bash Scripts/test.sh` executed 117 tests, 2 optional skipped, zero failures, and validated 42 installed Photon P1 material presets. Six new tests cover transform/mesh preservation and new IDs, nearest gap with occupied neighbor, 14 repeated duplications, group/support clearance, plate-edge placement, full-plate/invalid-input/height rollback. `git diff --check` passed. No UI automation/screenshots/printer actions. Next: user checks Delete/Backspace in viewport/Objects list, Cmd-D repeatedly, Undo/Redo and normal text-field editing; prior physical print validation remains outstanding.

## Captured relative camera navigation — 2026-10-31

Orientation-cube orbit, Pan and Zoom buttons now begin a shared relative mouse session on press. Uses the public foreground CGAssociateMouseAndMouseCursorPosition API to disconnect cursor position from hardware movement, hides the cursor once, and reads NSEvent deltaX/deltaY. Cursor remains pinned at the pressed control; no coordinate wrapping/warping, screen-edge checks, event taps or Accessibility permission requests are involved. The first 3 points of accumulated relative movement distinguish a drag from a click; the threshold-crossing delta is retained. Cube click-to-face and Zoom click-to-step remain. Middle/Option viewport navigation and model-transform drags are unchanged.

Release reconnects/unhides exactly once (local mouse-up monitor plus idempotent control handlers). Escape, app deactivation/termination, key-window loss/closure, viewport detachment or a new capture session cancel and clean up; cancellation suppresses click actions. Only one viewport can own capture. Camera controls reset highlight on cleanup. Escape also has a viewport responder fallback.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-relative-mouse.swift` and `git diff --check` passed. Fake-driver checks cover threshold/click state, 20,000 uninterrupted deltas, invalid motion, balanced release and repeated cancellation, session handoff, restart and failed capture. These checks do not hide/move the actual pointer, inject events or automate the live UI. Prior 117-test core baseline unchanged. Next: user manually hold-drags cube/pan/zoom past screen edges, releases/Escapes/Alt-Tabs to confirm cursor recovery, then checks face-click and zoom-click behavior. Existing physical print validation remains outstanding.

## Geometric flat shading for all viewport meshes — 2026-10-31

User clarified that the print-inspection viewport should always be flat shaded, ignoring authored/smoothed normals across all import formats. The renderer now interpolates world-space positions and derives a camera-facing geometric triangle normal using fragment derivatives, evaluated before discard/divergent branches. Lighting is uniform across planar triangles and changes at real mesh edges; works with existing projects, transforms/nonuniform deformation, supports and Prepare/3D Preview without reimporting. Keeps two-sided lighting and avoids duplicating triangle vertices or increasing mesh-buffer memory. Import/geometry/project data and the slicing pipeline are unchanged. Smooth normals affect lighting only, not print geometry; no claim is made that flat shading simulates resin cure or pixel effects.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-shader.swift`, and `git diff --check` passed. Extended offscreen GPU checks verify constant planar-face lighting despite deliberately varying source normals, source-normal/winding independence for two-sided lighting, and distinct but individually uniform lighting across an angled hard edge. Existing selection/gradient checks also pass. No live UI capture/automation. Next: user checks the Blender cube or existing saved project in the new build; prior shortcut/capture/physical-print manual checks remain outstanding.


## Paused checkpoint: Blender-style G/R/S modal transforms — 2026-10-31

User asked to pause for sleep before final delivery of this task. Work is saved as a checkpoint; no further work should run until they resume. The previously running Resinroom was left alone, without discarding/relaunching it.

Implemented but awaiting final review/manual test: G/R/S start modal Move/Rotate/Scale from non-text Prepare focus (including Objects list); mouse movement previews without holding a button. X/Y/Z are world-axis locks; Shift+axis excludes an axis for move/scale; repeating the same lock clears it. Numeric entry, negative move/rotation, decimal/comma input, Backspace, Ctrl snapping and incremental Shift precision are supported. Enter/left click confirms; Escape/right click/focus loss/window detachment restores starts. Positive scale only. Each interaction uses existing begin/preview/end history for a single undo step and final raise-to-plate. It temporarily shows the matching gizmo and a transient native hint, then restores the previous toolbar tool. Q/W/E remain; R is now modal Rotate, S modal Scale (toolbar help updated). Local-axis double presses, trackball rotation and numeric expressions are not implemented.

Core math: Sources/ResinroomCore/KeyboardTransform.swift. Native routing/session/hint/cleanup: App/MetalViewport.swift. A scoped initial key monitor skips NSTextView editors, command/control/option-modified keys, Preview/Device, busy work, active mouse/gizmo/camera drags and key repeats. Active modal monitor consumes pointer/key input, holds the camera reference fixed, restores the window's prior acceptsMouseMovedEvents value, and cleans up on cancellation. Cmd shortcuts cancel modal before continuing normal dispatch. Native toolbar controls remain available after modal completion.

Validation already done: latest `bash Scripts/build.sh` Release build passed; `bash Scripts/test.sh` executed 124 tests, 2 optional skipped, zero failures; validated 42 installed P1 material presets. Seven new KeyboardTransformTests cover free/group movement, world-axis/plane constraints in tilted views, precision without jumps, snapping, numeric/invalid values, pivot rotation/angle wrap, uniform/axis/plane scale and end-on/centered cases. `git diff --check` passed. No live UI automation/capture or printer actions.

Next on resume: review modal native event routing and confirmation/cancellation/undo lifecycle (not manually exercised); relaunch with `bash Scripts/relaunch.sh` when ready and ask the user to try G/mouse/click, R/Z/90/Enter, S/1.5/Enter, G/X/10/Enter, Esc/right click/Undo, text-field typing, and focus-loss cancellation. Ensure the latest build is launched before claiming the shortcuts are delivered. Existing capture/physical-print manual validation remains outstanding. No timed reminder or automatic continuation was scheduled.


## Resumed: finish G/R/S and preview dark glass panels — 2026-11-01

User explicitly resumed both the modal keyboard task and a visual experiment for the blue-highlighted regions in their screenshot (blue was annotation only). Reviewed the keyboard checkpoint and fixed shortcut auto-repeat fallback so holding G/R/S cannot restart an operation immediately after confirmation. Confirming left click now consumes the final pointer coordinates before committing. The existing modal session restores previous tool and mouse-move delivery settings; numeric entry, world-axis/plane locks, incremental Shift precision, Ctrl snapping, confirm/cancel and one-step undo remain as documented. No local-axis/trackball/expression feature is claimed.

Added dark native panel surfaces behind Prepare's settings sidebar, transform bar and expanded Objects panel. On macOS 26+, uses SwiftUI regular Liquid Glass with an explicit translucent black tint over a native dark behind-window sidebar material. This samples behind the window rather than extending/reframing the Metal scene under the sidebars; camera geometry, print/model data and controls are unchanged. Small outer insets and rounded edges distinguish the glass panels. Inner settings sections use subtle translucent neutral fills, retaining readable solid grey fields and the existing orange accent. No blue tint was added. macOS 14/15 use native frosted-material fallback; Reduce Transparency uses opaque surfaces.

The experiment defaults on and is reversible through Viewport → Glass Panels (Preview), persisted as glassPanelsPreview. Turning it off restores the original black containers, exact section fills and spacing. Not a permanent decision to adopt glass. Top-level header and viewport colors remain unchanged.

Validation: `bash Scripts/build.sh` Release build passed. `bash Scripts/test.sh` executed 124 tests, 2 optional skipped, zero failures; validated 42 installed P1 material presets. `swift Scripts/check-relative-mouse.swift`, `swift Scripts/check-gizmo.swift`, `swift Scripts/check-shader.swift`, and `git diff --check` passed. `bash Scripts/relaunch.sh` successfully installed/launched the latest build. No UI automation/screenshots/printer actions. Next: user compares glass with the menu toggle (expand Objects to inspect its material) and tests G → X → 10 → Enter, R → Z → 90 → Enter, S → 1.5 → Enter, Escape/right-click/Undo and normal field typing. Physical print validation still outstanding.

## Match scale/rotate outer ring sizes — 2026-11-01

Scale and Rotate now share a 94 pt outer-ring radius. Reduced scale's axes, plane rectangles and box tips proportionally by 94/110 (about 14.5%) to retain the inner/outer layout. Move and rotation geometry are unchanged. Shared drawing/picking shapes keep hit targets aligned; native stroke widths and usable click tolerance remain. Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-gizmo.swift` at 1×/2×, and `git diff --check` passed. No live UI automation/capture. Next: user compares Scale/Rotate at the same view and checks scale-handle clicks; prior manual/physical-print checks remain outstanding.

## Widen support preset dropdown toward trailing padding — 2026-11-01

Expanded the Preset dropdown from 78 to 104 pt by absorbing its former 22 pt unit-column spacer and 4 pt gap. Keeps the original left edge aligned with numeric inputs while extending to the panel's trailing content padding. Numeric fields, units and native trailing arrows are unchanged. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots. Existing manual/physical-print backlog unchanged.

## Synchronize native gizmos with Metal presentation — 2026-11-01

User observed object gizmos trailing their model during hand-button panning. Metal drawables were presented asynchronously while native vector overlay drawing was deferred to AppKit's display pass. Enabled CAMetalLayer.presentsWithTransaction, disabled implicit actions in an explicit per-frame CATransaction, and synchronously rasterized dirty gizmo/camera-cube overlays before committing the frame. Command buffers now commit and waitUntilScheduled (not GPU completion), followed by drawable.present inside that same transaction, as required by Apple's API. Normal and outline-fallback presentation paths share the helper; no command-buffer present calls remain. Transform overlay is explicitly layer-backed. Retains native antialiased paths, joined corners, palette and current gizmo sizes.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-gizmo.swift` (1×/2× native coverage), `swift Scripts/check-shader.swift` (flat shading/selection/gradient GPU checks), and `git diff --check` passed. This verifies build/pixel regressions, not measured live latency; no UI automation or screen capture used. Next: user fast-pan/orbit/zoom check to confirm the handles stay centered on the model. Prior manual/physical-print backlog unchanged. API reference: https://developer.apple.com/documentation/quartzcore/cametallayer/presentswithtransaction

## Solid support-pad scraper edge; no perforations — 2026-11-01

User asked about angled pad edges/holes, then explicitly asked us to use judgment and said holes were optional. Chose a solid pad with a modest removal lip; did not implement a holes setting. Added Supports → Scraper edge (padBevel), default on, backward-compatible settings decoding, explicit off persistence, and density-preset identification/application that preserves this independent toggle.

SupportRaft now creates a reusable Sendable layout of connected pad-circle components using a spatial hash/union-find. Each component keeps its upper footprint, with a bounded affine contraction at the bottom (at most 0.6 mm per side and 20% overall; bounded further by thickness and stem footing). It is a component taper, not a uniform 45° offset around every local edge. Disconnected pads use separate taper centers. Preview lofts the merged contours once without overlapping cap faces; slices interpolate the same component's circle centers/radii through pad height. Top extents and total height stay fixed, so existing arrangement/duplicate/build-volume envelopes remain conservative. Natural footprint gaps remain, with no new perforations.

Support estimates previously omitted pads/braces despite their description. They now include merged polygonal pad volume integrated through the taper, plus approximate rods/tips/braces (rod overlaps remain approximate). The actual layer-based material estimate automatically reflects the new cross-sections. Rendering still uses polygonal preview tessellation; no claim that the preview mesh is a manifold export solid.

Validation: `bash Scripts/build.sh` Release build passed. `bash Scripts/test.sh` executed 130 tests, 2 optional skipped, zero failures; validated 42 installed P1 presets. Six new tests cover preview-vs-analytic slice cross-sections at several heights (within 1.5% raster-area tolerance for 32-sided circle tessellation), disconnected-component centers, duplicate-pad union volume, solid vertical stem footing, pad-volume integration/toggle response, settings migration/preset identity, actual PlateSlice bottom/top area, and unchanged support contacts. Existing union-pad/geometry/export regressions also pass. `git diff --check` passed. No UI automation/capture/printer operations.

Next: user visually compares Scraper edge on/off, reviews the first pad layers, then physically tests removal and adhesion on a small calibration job. Pads and supports remain unvalidated in prints; no claim of guaranteed easier removal. Perforations can be reconsidered after evidence from physical tests. For reference only, Anycubic's official manual describes perforations as resin saving with reduced build-plate contact, not specifically as a flex feature: https://wiki.anycubic.com/mono4/anycubic_photon_workshop-en-v0.2.0-a.pdf (page 33).

## Neutral import-units dropdown and Cancel button — 2026-11-01

Replaced the import sheet's remaining native SwiftUI Picker with the shared NeutralDropdown (grey background, white title, trailing up/down arrows), keeping ImportUnit bindings and the visible Source units label. Cancel now explicitly uses NeutralButtonStyle for grey/white styling; Escape and the orange Import default action remain. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots. Existing manual/physical-print backlog unchanged.

## Replace legacy tool keys with Tab/A — 2026-11-01

Removed Q/W/E tool-selection handlers and their tooltip references; R remains modal Rotate, S modal Scale and G modal Move. Tab now cycles Select → Move → Rotate → Scale, Shift+Tab reverses, and A chooses Select. Shared Prepare shortcut routing covers viewport/Objects focus while skipping text editors, modifiers reserved for app commands, busy work and active pointer interactions. Tool switches cancel an unfinished keyboard transform before selecting the next tool. Key repeats are consumed without extra cycles/focus jumps. Text fields keep native Tab/typing behavior; Cmd-A still selects all. Toolbar tooltips and README reflect the new mapping.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed; source checks confirm no Q/W/E handlers remain. No UI automation/capture. Next: user tests Tab/A and G/R/S alongside normal text-field navigation; prior manual/physical-print backlog unchanged.


## Docked glass containers over the scene — 2026-11-01

Corrects the previous glass experiment: behind-window sampling and floating outer gutters were not the requested design. Prepare now has one full-bleed Metal scene beneath the actual docked settings sidebar, transform bar and expanded Objects panel. Removed conditional glass padding/rounded outer containers; both modes share the same dimensions. macOS 26 uses a single native regular Liquid Glass surface tinted dark; older systems use NSVisualEffectView with withinWindow blending. No stacked glass/backdrop effects. Inner settings cards keep subtle translucent tonal fills rather than independent glass effects. Existing menu toggle persists; Reduce Transparency still falls back to opaque surfaces.

Added ViewportProjection.extending to remap the original central viewport's projection into the larger canvas. Camera target/framing, native camera controls, transform drawing/picking, ray casting, marquee selection, and pan speed use the same central interaction rectangle. Under-panel geometry remains rendered; pointer navigation/selection must start inside the exposed viewport. Expanded/collapsed Objects width is included. Preview and Device retain their existing layouts.

Validation: `bash Scripts/build.sh` Release build passed after final input-scoping changes. `bash Scripts/test.sh` executed 135 tests, 2 optional skipped, zero failures; validated 42 installed P1 material presets. Five new projection tests cover orthographic/perspective framing, off-viewport geometry and inverse picking, Retina invariance, zero-inset behavior and marquee selection. `swift Scripts/check-gizmo.swift` (1×/2×), `swift Scripts/check-shader.swift`, and `git diff --check` passed. No live UI inspection, screenshots or printer operations. Automated tests validate projection geometry, not the appearance of macOS backdrop compositing.

Next manual check: zoom the plate/model past the exposed viewport edge and compare Glass Panels on/off; confirm the scene blurs behind the docked sidebar without spacing changes. Expand Objects, pan/orbit/zoom, and verify picking/marquee/gizmos remain aligned. Physical support/pad validation and other prior manual checks remain outstanding.

## Select aliases and non-modal Move shortcut — 2026-11-01

A and W now select the Select tool; V switches to Move without starting a modal operation. G still starts immediate modal Move, with R/S unchanged. Tab cycling remains. Shared shortcut routing preserves text editing/modifier guards, consumes repeats and cancels unfinished modal changes before switching tools. Updated tooltips and README.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. Source review confirms the same handler is used for viewport focus, Prepare shortcut routing and active modal sessions. No UI automation or additional geometry tests for this key-mapping change. Next manual check: A/W select, V shows Move gizmo without moving the object as the cursor moves, G starts moving; Escape cancels and typing in fields remains normal.

## Green successful mesh check; island checker clarification — 2026-11-01

Changed Preview's No edge issues found label/icon from the orange app accent to semantic green; edge warnings remain orange. Confirmed existing island checks run automatically over the sliced plate and on the displayed layer. IslandAnalysis uses 8-connected lit regions with no overlap on the preceding layer; first exposure is treated as attached to the plate. Red island masks appear in the raster slice view and affected layers are listed as clickable warnings. This is preview-resolution detection, not full-resolution print certification, cavity analysis or mechanical strength validation. Mesh edge checks are separate.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. Inspected existing SliceAnalysisTests coverage; algorithm unchanged, no new tests for this semantic color change. No UI automation/capture. Next: user verifies green mesh-success status and checks red slice highlights/clickable layer warnings on an island-containing model; prior validation backlog remains.

## Consistent neutral Preview diagnostics hierarchy — 2026-11-01

Rebuilt the right-hand Preview details hierarchy around a shared PreviewDetailsSection card: 14 pt semibold white headings on #1D1D1D, #151515 bodies, 12 pt values/model names, 11 pt secondary notes, 12 pt padding and consistent spacing. Removed orange uppercase section titles and accent-colored warning links; warning entries stay clickable with neutral styling. Successful mesh/current-layer/whole-plate/external-slice results use green. Orange/red island pixels in the slice viewport remain unchanged.

Consolidated duplicated model-name/details/mesh-check blocks into Model checks. Each object shows its name, dimensions, build-volume warning and mesh result once; selecting it exposes its edge counts inline. Model names no longer use title3 or compete with section headings. Neutral dividers separate objects/counts. Selected objects retain a neutral checkmark and list entries still select the object. No slicer/analysis changes.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No new tests for this presentation-only change, no live UI automation/screenshots. Next manual check: inspect panel hierarchy with one/multiple models, select a model to inspect counts, verify successful results are green and warning-layer entries still navigate. Existing print/island validation limits remain.

## Commit transform entries on focus loss — 2026-11-01

Replaced transform-bar draft/onSubmit-only fields with a small native NSTextField bridge. Complete numeric edits now commit on editing end (click another input or Tab) as well as Enter. Workspace tab buttons explicitly end native editing before replacing Prepare. Per-field callbacks build the transform from the current object value rather than keeping an unapplied toolbar draft. Existing Workspace.apply validation, undo and automatic raise-to-plate behavior remain.

Incomplete/invalid/nonfinite numbers revert to the prior display without reaching the model; Escape discards the edit. Tracks actual editing so merely focusing/leaving a rounded display never rounds the underlying full-precision transform or adds undo history. Enter plus ensuing focus-loss notification commits only once. Keeps partial typing intact while editing. Applies to move coordinates, rotation axes and uniform scale percentage.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-fields.swift`, and `git diff --check` passed. New script invokes the actual native delegate directly, with no windows/input injection/UI automation; checks focus-loss commit, Enter deduplication, preservation of untouched precision, invalid/nonfinite input and Escape. No slicing changes. Next manual check: type rotation X=90 then click Y; type another coordinate and switch to Preview without Enter, then return; confirm pose, Undo and native Tab traversal. Previous manual/physical-print backlog remains.

## Left Preview sidebar and top-layer default — 2026-11-01

Moved Preview details to the left at 280 pt, matching Prepare's sidebar, with a 1 pt divider. Moved total layers, layer height and current Z into Print estimate below a divider; removed the separate Layers card and its display-resolution/supports rows. Kept estimate qualifications and island-resolution limitations accurate.

Newly generated plate slices and newly opened PP1 files now initialize the scrubber to their last valid layer (count minus one, bounded at zero). Scrubbing still renders normally, and reopening Preview without a plate revision preserves the user's chosen layer. Full model is initially exposed in 3D slice view once rendering finishes. Existing layer checks continue across every layer independently of the scrubber position.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. Source review checked both slice/open initialization paths and unchanged zero-based slider bounds. No UI automation/screenshots, no new tests for layout/index initialization. Next manual check: enter Preview after model edits and confirm slider at top layer, scrub downward in split/3D modes, compare sidebar width/location with Prepare and inspect consolidated Print estimate. Existing physical-print/manual backlog remains.

## Remove Current plate heading — 2026-11-01

Removed the redundant Current plate heading above the plate diagnostics cards (the string lived in Preview rather than Prepare). The sidebar starts directly with Print estimate; explicitly opened print files still show their filename. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots or new tests for the text/layout removal. Prior manual/physical-print checks remain.

## Try persistent header printer control — 2026-11-01

User approved trying the suggested top-left printer placement. Added compact HeaderPrinterControl after a reserved traffic-light area, across Prepare/Preview/Device: status dot, truncated printer name and disclosure chevron. Click opens a dark popover with existing printer selection/configuration/connection UI, single-vat/build-volume details; an unconfigured app still identifies Photon P1 and offers Add Printer. Removed Prepare's Printer card so Material starts its sidebar. Main tabs remain centered and import/send buttons retain their existing placement.

WindowDragArea aligns the real NSWindow traffic-light buttons vertically with the 56 pt header controls during layout, preserving their native actions; fullscreen positioning remains native. Controls are not replaced or reparented. Header printer button finishes native field editing before opening its popover. No automatic connection/control behavior was added beyond the existing store behavior.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No live UI automation/capture, printer requests, or new tests for this layout trial. Next manual check: judge header spacing and traffic-light alignment at normal/minimum widths, window resizing/fullscreen transitions, open the printer popover, compare all three tabs. This is an aesthetic trial; existing physical-print/manual checks remain outstanding.

## Remove glass-panel experiment — 2026-11-01

User rejected the glass trial and asked to remove it. Removed glass/frosted surface implementations, glassPanelsPreview AppStorage bindings, Viewport menu toggle and README experiment section. Docked sidebar/toolbar/Objects backgrounds are solid black again; settings cards use the existing opaque #1D1D1D headers and #151515 bodies. Existing panel dimensions, printer-header trial, camera/picking projection and other established UI behavior are retained. An obsolete saved preference, if present in defaults, is no longer read and cannot affect rendering. Standard sheet/popover materials are outside this removed panel experiment.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. Source search found no glass preference/surface/toggle references remaining in App or README. No live UI automation/capture, no new tests for surface removal. Next: user evaluates the solid layout; future modernization can be considered independently. Prior manual/physical-print checks remain outstanding.

## Restore native traffic-light placement — 2026-11-01

Removed WindowDragArea's viewDidMoveToWindow/layout overrides that vertically repositioned NSWindow buttons. macOS now owns their normal placement; printer selector/header spacing and native header dragging remain. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots or new tests for this native-placement restoration. Prior manual/physical-print backlog remains.

## Try refined solid sidebar cards — 2026-11-01

User approved trying the suggested refinements after confirming the prior UI was committed/pushed (45f5848). Settings cards now have 12 pt outer radii instead of 14. Shared header grey is #1A1A1A instead of #1D1D1D, reducing contrast against #151515 bodies; Preview cards inherit the same header tone. Support settings use inset separators aligned to content rather than full-bleed row lines, grouped as preset, tip/pillar diameters, placement (spacing/lift/overhang), and brace/scraper toggles. Groups have more breathing room and no separator between each individual setting. Status and the support qualification note sit in a separated 11 pt secondary footer. Field widths, preset geometry, accent and behavior remain unchanged.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/screenshots, no new tests for this styling trial. Next: user compares the quieter hierarchy and density to prior commit; all previous manual/physical-print checks remain outstanding.

## Try flat cards and integrated-unit inputs — 2026-11-01

User approved the first three proposed refinements. Removed separate header background bands from Prepare and Preview cards: a single #151515 surface, 13 pt semibold headings and more separation before content. Retained prior inset group dividers/radii. Dropdowns and support numeric fields now use #202020 resting fills with #2A2A2A pointer-hover feedback; disabled inputs do not brighten. Support fields have a thin orange keyboard-focus outline, muted units inside the trailing edge, and total width 104 pt matching the preset dropdown. Numeric entry stays right aligned; units use a consistent trailing column. Shared native dropdown selection/arrow behavior remains. No collapsible sections or info popover were added in this trial.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No live UI automation/screenshots, no new tests for styling. Next: user judges flat cards in Prepare/Preview, checks field/dropdown right-edge alignment and hover/focus feedback, and confirms unit text remains legible. Prior manual/physical-print checks remain outstanding.

## Match panel dropdown type and merge numeric group — 2026-11-01

Material and Support preset dropdowns now explicitly use 11 pt text instead of the larger native system default. Shared dropdown accepts a fontSize and applies it to both native button and attributed selected title; import-unit sheet retains its prior default size. Removed the divider/group gap between Pillar diameter and Spacing: tip/pillar dimensions, spacing, lift and overhang now form a single numeric group with consistent 8 pt spacing. Remaining group dividers and control geometry are unchanged.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No live UI automation/capture or new tests for font/group layout changes. Next manual check: compare panel dropdown text with nearby values and inspect the merged numeric group. Prior manual/physical-print backlog remains.

## Remove support qualification footer from UI — 2026-11-01

Removed the requested “Resinroom’s own supports aren’t proven…” note from Supports. Support counts/status still display when available; footer divider now appears only when a status message exists, avoiding an empty footer. This UI text removal does not change the documented physical validation status. Validation: final `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation or new tests for text removal. Prior manual/physical-print backlog remains.

## Match header printer/import button styling — 2026-11-01

Printer control now matches Import model/Send to printer with explicit 13 pt regular text, 16 pt horizontal and 10 pt vertical padding, 12 pt continuous corners and the same 8% white fill. Increased disclosure chevron to 10 pt. Status dot, native traffic lights, popover and centered tabs remain. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation or new tests for styling. Next manual check: compare header control height/type balance and long printer names at minimum window width; prior backlog remains.

## Two-stage G/R/S with tool panels — 2026-11-01

User requested Plasticity-style first-press tool/panel, second-press Blender-style instant transform. G/R/S now open their gizmo plus a compact lower-left viewport panel without starting an interaction or changing any transform, even if the toolbar already has that tool selected. A subsequent explicit press of that same key while its panel is open starts the existing modal Move/Rotate/Scale. A different transform key opens that tool's panel without motion. Auto-repeat is consumed. Escape closes the idle panel; A/W/V/Tab close it and select/cycle tools; changing selection, workspace tab or tool dismisses stale panels.

Single-selection panels reuse the existing exact position/rotation/uniform-scale fields and focus-loss commit behavior; the toolbar hides its duplicate numeric fields while the panel is open. Multi-selection panel reports the selection and uses the existing group gizmo/instant mode rather than inventing ambiguous absolute group fields. The idle panel hides during instant transforms and returns after confirm/cancel. Existing axis/plane locks, numeric entry, snapping, precision, one-step modal undo, cancel/focus-loss behavior remain. This is the requested two-stage workflow, not a clone of Plasticity's advanced orientation/pivot controls; no extra unsupported controls shown.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-shortcuts.swift`, `swift Scripts/check-transform-fields.swift`, and `git diff --check` passed. New shortcut checks extract the real routing methods with inert event/window/modal adapters: all three first/second key paths, repeats, reopen, tool switches, Escape, selection/busy/tab/modifier/drag guards. Fixed the older numeric-field check's extraction boundary, which had become stale after the header printer view was inserted. Delegate checks confirm focus-loss/Enter/cancel/invalid-input behavior still passes. No UI automation, synthetic input delivery, screenshots or printer operations.

Next manual check: select a model, G then move the mouse (no transform), edit panel coordinates, G again then X/number/Enter; repeat R/R and S/S, Escape/right-click cancel, Undo, A/W/V/Tab, typing in panel fields, and multi-selection gizmo behavior. Prior physical-print/manual backlog remains.

## Axis guides and matching active-handle emphasis — 2026-11-01

Added thin axis-colored guides spanning the exposed viewport through the gizmo pivot during axis-constrained pointer drags and modal keyboard transforms. Plane constraints show their two included axes; free/view transforms show no world-axis line. Tracks activeConstraint separately from hover, so merely hovering a handle does not show guides. Pressing a handle requests immediate redraw; pointer release and modal confirm/cancel clear guide state. Active handles brighten their existing axis hue instead of turning yellow; inactive handles dim during active transforms.

Guides use the same view-projection and transactional native overlay presentation as gizmos, with a homogeneous screen-direction derivative for orthographic and perspective cameras. Infinite projected lines are clipped to the central interaction rectangle, so they do not extend into docked panels; offscreen pivots still work, and degenerate/end-on/invalid directions are skipped. Move guides follow the live pivot along the same axis; rotation/scale retain their interaction pivot. No model geometry or transform math changed.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-gizmo.swift` (offscreen 1×/2×), and `git diff --check` passed. Extended the drawing check with horizontal/vertical/diagonal, offscreen-pivot, parallel-miss, zero-direction and nonfinite clipping cases; existing closed-corner/AA/tip checks still pass. No live UI automation/capture or printer actions. Next manual check: drag each axis for Move/Rotate/Scale, try G/G/X, R/R/Z and S/S/Y; inspect guide/handle agreement and clearing, plane locks, orthographic/perspective and panning alignment. Prior physical-print/manual backlog remains.

## Contextual transform key guide and direct axis entry — 2026-11-01

Added a noninteractive bottom-right key legend while a G/R/S tool panel is open, including during instant mode. Shows X/Y/Z axes, Shift+axis plane constraints for Move/Scale, G/R/S screen-space/uniform mode, and context-appropriate value/confirm/cancel/close keys. Numeric tool panel footer also mentions direct axis entry.

Pressing X/Y/Z after the first G/R/S now starts the existing modal transform already constrained to that axis; Shift+axis enters a Move/Scale plane (Rotate remains axis-only). The second G/R/S shortcut still starts free/screen-space/uniform mode. During a modal transform its G/R/S key clears an axis/plane lock back to view/uniform, matching the legend. Axis/tool auto-repeats are consumed to avoid lock oscillation. Initial constraints are installed before the first modal preview, so there is no unconstrained intermediate transform. Existing text-field exclusion and routing guards remain.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-shortcuts.swift`, and `git diff --check` passed. Extended inert routing tests across all nine tool/axis combinations, Shift modifiers, axis-key repeat suppression and idle-axis rejection; prior first/second-press/tool-switch/guard cases pass. No UI automation/input delivery/screenshots or printer actions. Next manual check: R → X, G → Y, S → Z, Shift+axis planes, axis guide/highlight agreement, tool key returning to screen space, numeric entry and Enter/Escape; inspect bottom-right legend in each mode. Prior physical-print/manual backlog remains.

## Keep key guide visible for toolbar-selected transform tools — 2026-11-01

Fixed guide visibility being tied to the keyboard-opened transform panel. It now follows workspace.tool whenever Move/Rotate/Scale has a selection, including default Move, toolbar clicks, Tab cycling and V, and remains visible after closing numeric controls. Axis shortcuts now start the active tool's constrained transform with or without an open numeric panel. Select still ignores bare axis keys. Key legend accurately says Open controls when a tool key would open a panel, screen-space/uniform when it would start/release a transform, and only shows Close controls when controls are open. Busy/no-selection states suppress the guide as before.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-shortcuts.swift`, and `git diff --check` passed. Added real-handler/inert-adapter coverage for all three toolbar-selected tools with no panel and explicit Select-axis rejection; existing two-stage and guard cases pass. No live UI automation/capture. Next manual check: select model, choose each toolbar tool, V/Tab, close controls, verify persistent bottom-right hints and X/Y/Z behavior. Prior manual/physical-print backlog remains.

## Single bottom-left live transform panel; remove duplicate banner — 2026-11-01

Removed the native modalHint banner entirely. Numeric tool panel now remains visible during instant transforms, including direct axis shortcuts from toolbar-selected tools. While transforming it shows read-only movement deltas (XYZ mm), rotation angle (degrees, including full turns) or scale factor plus the active constraint. It supports multi-selection readouts too. Idle state retains existing exact-value fields. Modal clicking still confirms, so the panel close icon is hidden/disabled during instant mode; bottom-right key legend remains. After confirm/cancel the panel returns to the final/restored object's idle controls.

Refactored KeyboardTransform to expose its exact snapped Value and use that same Value when applying geometry, avoiding separate UI math or inferred Euler-angle/scale measurements. Invalid typed transforms show a single inline invalid-value message. Session readout is cleared on modal completion. No mesh/slicing algorithms changed.

Validation: `bash Scripts/build.sh` Release build, `bash Scripts/test.sh` (136 tests, 2 optional skipped, zero failures; 42 installed P1 presets validated), `swift Scripts/check-transform-shortcuts.swift`, `swift Scripts/check-transform-fields.swift`, and `git diff --check` passed. Added regression coverage that movement readout equals applied snapped displacement, scale readout equals applied snapped factor, 450° remains 450° rather than a wrapped Euler angle, and incomplete numeric input has no valid readout. No UI automation/capture or printer operations.

Next manual check: G → X then move/type; confirm the lower-left panel stays and reads delta rather than absolute position. Repeat R → axis, S → axis, snapping, confirm/cancel and multi-selection; confirm duplicate banner is absent. Prior physical-print/manual backlog remains.

## Per-axis Scale panel; remove top scale entry — 2026-11-01

Replaced the bottom-left Scale panel's Uniform input with X/Y/Z percentage fields. Added Transform.worldAxisScale, the row norms of its full linear map, so values include uniform scale and retained world-axis deformation rather than reporting only the old uniform scalar. Changing one field applies a world-axis ratio about the selected object's bounds center, matching world-axis gizmos and preserving the other two world-axis stretches. Existing model validation/undo/raise-to-plate behavior still applies. Live modal Scale shows X/Y/Z operation factors using its constraint mask; untouched axes read 1× and free scaling shows the same factor across all three. No Uniform label/input remains in that panel. Removed Scale's numeric area from the top toolbar; center/drop actions remain. Uniform scaling via S's free mode is retained.

Validation: `bash Scripts/build.sh` Release build, `bash Scripts/test.sh` (137 tests, 2 optional skipped, zero failures; validated 42 P1 presets), and `git diff --check` passed. Added rotated/deformed/uniform-scale regression coverage proving axis readout includes the full map and editing one world-axis percentage preserves other axes. No live UI automation/capture or printer operations. Next manual check: S panel's three fields, rotated objects after prior axis stretch, S → X/Y/Z and plane/free live factors, focus-loss commit/Undo and clean top toolbar. Prior manual/physical-print backlog remains.

## Device dashboard, P1 controls and native camera — 2026-11-01

Replaced Device's narrow status-only view with a camera/progress main column and printer/alerts side column. Added camera on/off (defaults off), live progress bar/percent/layer counts, remaining/elapsed/total estimated time and finish-time estimate, current print name/state, status/temperature/IP/last update, official Photon P1 product image, pause/resume/stop and bounded recent notifications. Unknown telemetry shows em dashes; no fake progress/camera/alert-success state. Existing app-wide header printer selector remains the configuration entry point.

P1-specific implementation follows https://github.com/modrzew/hass-anycubic-photon-p1/blob/main/docs/protocol.md: percent 0–100, print_time/remain_time in minutes, pc/printer print query/pause/resume/stop and video startCapture/stopCapture, video report subscription and HTTP-FLV at host:18088/flv. Handshake/status adapter retains its previously verified topic/certificate behavior. Device never starts/uploads a print. Camera/control paths are NEW and NOT hardware-validated in this session. No pause/resume/stop/camera requests were sent to the real printer during development.

Printer controls query first, require an explicit fresh printing/paused report containing a filename and matching queued job identity, and reject changed jobs/states. Buttons wait for actual printer state confirmation, time out with an alert and never retry commands automatically. Stop has a normal in-app confirmation and checks the job identity again after the dialog. Connection/error/state/check-status reports populate in-memory notifications (bounded at 50, view shows 12), with short duplicate suppression and clearing on printer host change. Responses with failure codes cannot authorize a command. Exact freshness/changed-job/ack paths are tested with captured outgoing MQTT messages only.

Camera is native AVFoundation/CoreMedia using AVSampleBufferVideoRenderer (macOS 14+); no app FFmpeg/WebKit dependency, no recording. Explicit enable sends startCapture, waits for initSuccess then opens the local stream. Disable/leaving Device/disconnect stops local playback and, where connected, our requested stream. Reconnect does not silently enable camera. The incremental FLV demuxer caps buffered/tag memory, checks header/tag/codec boundaries, ignores non-video tags and preserves signed composition timestamps. SPS/PPS configure native H.264 format descriptions and compressed sample buffers enqueue immediately to the native layer; decoder/stream errors display inline and enter notifications. The official image is attributed separately in Artwork/README and ThirdPartyNotices; image was inspected from disk, not captured from app UI.

Validation: final `bash Scripts/build.sh` Release build passed. `bash Scripts/test.sh`: 143 tests, 2 optional skipped, zero failures; validated 42 installed P1 presets. Six new tests cover documented telemetry units/unknown values, command envelopes/video subscription, error/check preservation, byte-fragmented FLV timestamps/packets and malformed/oversized streams. `swift Scripts/check-printer-controls.swift` passed: extracts actual link code with MQTT send capture, verifies query-before-control, incomplete/changed/offline rejection, rejection messages, state acknowledgement and explicit camera lifecycle; opens no connection. `swift Scripts/check-printer-camera.swift` passed on a locally generated red 64×48 baseline H.264 FLV (ffmpeg test-fixture generation only): fragmented parsing, actual H.264 format/sample creation/native enqueue and clean stop. This is an offscreen native queue check, not verification of displayed pixels or the real P1 camera. `git diff --check` passed. No UI automation/screenshots or real hardware control testing.

Next manual/hardware validation: inspect Device layout, connect P1 in LAN mode (avoid competing Workshop clients), enable camera and confirm actual video, then disable/leave tab and confirm stream cleanup. During a deliberate test print inspect percent/minutes/layers/alerts; use pause/resume only on that chosen test job and test Stop only when intentionally ending it. If firmware's pc topic/report shape differs, capture sanitized fields and adjust adapter; do not weaken freshness guards or claim success from a send alone. Wireless job upload and prior physical support/pad validation remain outstanding.

## Pin Device progress to bottom — 2026-11-01

Moved the print progress card outside all scrolling content into a persistent full-width bottom drawer, with a divider above it. Percentage/bar/layers, remaining/elapsed/total/finish estimate and pause/resume/stop remain visible without scrolling. Camera fills the remaining top-left height rather than insisting on a large aspect-ratio-derived card; native video still preserves aspect ratio within its bounds. Only the top-right printer/alerts column scrolls. No telemetry, camera or control behavior changed.

Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No new tests for layout-only changes or UI automation/capture. Next manual check: Device at minimum/default window sizes, scroll long alert history and verify progress/controls stay pinned; prior live P1 camera/control and physical-print validation remain pending.

## Full-height Device sidebar on left — 2026-11-01

Moved printer details/alerts into a docked 280 pt far-left sidebar matching Prepare/Preview. Its scroll region extends to the bottom of Device. Camera and pinned progress now occupy a separate right-hand column; progress remains outside scrolling content at that column's bottom, rather than extending under the sidebar. No data/camera/control changes. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No new tests for layout-only change, no UI automation/capture. Next manual check: left sidebar extends beside bottom progress, progress remains visible at minimum window height, camera fits remaining space. Prior live P1 and physical-print validation remains pending.

## Align Device card tops — 2026-11-01

Matched Camera's top inset to Printer's 12 pt inset and explicitly top-aligned the Device columns. Horizontal spacing/bottom drawer remain. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No new tests or UI automation for this padding adjustment. Prior live P1/manual checks remain pending.

## Quick printer menu and Settings → Printers — 2026-11-01

User approved using the header for quick switching/Add/Manage and Settings for full configuration. Replaced the header's status popover with a compact native menu listing saved printers with a selected checkmark, current connection status/connect-disconnect, Add printer… and Manage printers…. Selecting the already active printer does not reconnect unnecessarily. Header retains its custom neutral appearance/size; unconfigured label is Add printer.

Added native SwiftUI Settings scene with a Printers section (standard macOS Settings menu/⌘,), opened by Manage printers. PrinterSettingsView shows each saved name, model, IP, selected marker and real status for the active connection; inactive printers say Not connected rather than implying discovery. Rows provide Use printer, Edit, Remove and selected connection controls. Both Add entry points and Edit reuse PrinterSheet; removal has an explicit confirmation that retains its target until the action. Existing edit-sheet removal remains within configuration. Removed the obsolete PrinterStatusView popover implementation. Settings/workspace inject the same PrinterStore/PrinterLink, so no competing second connection or new persistence schema was introduced. Existing add/update/remove/selection persistence and host validation are unchanged.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-fields.swift` and `git diff --check` passed. No new tests for UI presentation wrappers around unchanged store operations; no UI automation/screenshots or manual add/remove/connection operations. Next manual check: header quick-switch/Add/Manage, ⌘, → Printers, empty state, edit/save, confirmed removal/cancel and app restart persistence. Check removal/switch while Device camera is open uses existing disconnect cleanup. Prior live P1/physical-print checks remain pending.

## Larger header printer name with adjacent arrow — 2026-11-01

Increased header printer name from 13 pt regular to 16 pt medium and disclosure chevron to 11 pt. Removed the name's reserved 130 pt frame so the arrow follows the actual name; capped the whole label group at 190 pt to retain truncation for long names without spreading the name/arrow apart. Preserved native quick-menu actions/padding. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation/new tests for typography. Next manual check: normal/long printer names and minimum window header spacing; prior validation backlog remains.

## White printer disclosure arrow — 2026-11-01

Changed header printer chevron from secondary grey to white. Validation: `bash Scripts/build.sh` Release build and `git diff --check` passed. No UI automation or new tests for color-only change. Prior validation backlog unchanged.

## Explicit native trailing printer arrow — 2026-11-01

User reported the prior arrow placement was still wrong. Replaced SwiftUI Menu label layout with NativePrinterSelector, a native NSPopUpButton whose custom PrinterSelectorCell draws the 16 pt name/status dot and white chevron explicitly at the trailing edge (22 pt center inset). Label truncates before the arrow rather than moving it. sizeThatFits enforces the 222×40 pt control frame. Retains quick-switch/Connect/Disconnect/Add/Manage actions and shared setup/settings flow. Menu rebuilds only when saved printers/selection/status change, avoiding resets on routine unchanged telemetry; actions run on main actor. Native pop-up interaction remains AppKit's responsibility.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. New offscreen test draws the actual cell with short/long names at 1×/2× and verifies antialiased white chevron coverage in the trailing-edge region. Initial test's near-opaque coverage threshold was too strict for a 1.5 pt diagonal; final test accounts for antialiasing. No UI automation/capture. Next manual check: arrow location/white color and native menu Add/Manage/switch actions. Prior live P1/manual backlog remains.

## Restore user-specified plain printer selector — 2026-11-01

User clarified the supplied design: no background, larger name, white chevron close after the name on its right. The preceding far-edge/pill interpretation was incorrect. Removed all cell background fills, including pressed fill. Kept native popup functionality and 16 pt medium white title/status dot, but position the 10 pt white chevron with a 10 pt gap after the rendered name. Control width now follows name length (capped at 222 pt for long-name truncation) instead of reserving a fixed empty area. Added this explicit reference constraint to AGENTS.md to prevent reintroduction in a later session. No alternative design is being substituted.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Offscreen checks now verify the user-approved design: adjacent white arrow for short/long names at 1×/2×, transparent background corners, no short-name far-edge arrow/fill, and compact control width. No live UI automation/capture. Next manual check: compare header directly with supplied reference, including arrow gap and absent pill; prior validation backlog remains.

## Remove V Move shortcut — 2026-11-01

Removed V tool-selection binding and tooltip/README references. G remains Move's two-stage panel/instant shortcut; toolbar and Tab cycling remain. A/W still select. Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-transform-shortcuts.swift` and `git diff --check` passed. Added explicit real-handler check that V leaves Rotate selected and starts no transform; remaining shortcuts pass. No UI automation. Prior validation backlog unchanged.

## Compact printer name → status → chevron with hover affordance — 2026-11-01

User approved the proposed refinement: reduced horizontal chrome, moved the status dot after the printer name and before the white chevron, and added a subtle grey hover background while keeping the rest state transparent. Content starts 10 pt into the control; width is measured name +54 pt rather than +66, with a 222 pt maximum. Maintains 16 pt title and 40 pt vertical click target. Native PrinterSelectorButton owns hover tracking; after native menu tracking returns it recomputes hover from pointer position so the fill does not stick after leaving. Updated AGENTS.md to this latest explicitly approved design, superseding prior dot-left reference.

Validation: final `bash Scripts/build.sh` Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Actual-cell offscreen tests at 1×/2× verify name → green test status dot → white chevron positions, compact short-name width and transparent-rest/grey-hover fill for short/long names. No live UI automation/capture. Next manual check: hover/leave, open/close menu, arrow/dot spacing and long names; existing printer/live-hardware validation backlog remains.

## Remove header chevron and match CTA geometry — 2026-11-01

User chose no chevron. Removed the native cell's white arrow and its reserved width; printer name is followed only by its status dot, with compact horizontal padding and transparent rest/grey hover states. Introduced HeaderControlMetrics shared by Import model, Send to printer and the native printer selector: 40 pt control height and 12 pt continuous corners. Native hover fill now draws the same SwiftUI RoundedRectangle continuous path as the CTA rather than a different circular-radius path. Updated latest design constraint in AGENTS.md. Quick-menu actions unchanged.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Actual-cell tests at 1×/2× verify trailing dot, absence of chevron, rest/hover fill and compact name widths using the shared height. No UI automation/capture. Next manual check: compare printer hover height/corners to Import model and verify no arrow remains; prior validation backlog unchanged.

## Compact Scale ring and solid plane handles — 2026-11-01

Resumed the user's pending gizmo request. Scale's uniform white ring is now a 24 pt radius center control instead of the 94 pt outer ring, matching the compact reference proportion. Existing scale axis tips/plane positions retain their current size; Move's 10 pt center ring and Rotate's 94 pt outer ring are unchanged. Ring geometry remains shared between drawing/picking, so the interactive ring shrinks with its appearance. All two-axis plane faces (Move/Scale) now render as filled axis-colored polygons without an outline stroke; existing hover/active brightening and dimming remain. Rotation retains its existing axis/view rings rather than adding undefined plane-rotation handles. Transform math unchanged.

Validation: `bash Scripts/build.sh` Release build, `swift Scripts/check-gizmo.swift` and `git diff --check` passed. Updated offscreen plane tests for solid interior/corner coverage and filled-edge antialiasing at 1×/2×. Diagnosed an existing bitmap Y-coordinate mismatch exposed by the sharper filled boundary and corrected sampling to map AppKit bottom-left points to top-row-first bitmap data. Existing axis-guide clipping/degenerate and scale-tip hull checks pass. No live UI automation/capture or printer actions.

Next manual check: Scale's small center ring still performs uniform scaling, axis/plane handles keep their size, filled plane click targets align in Move/Scale, and Rotate's ring size remains unchanged. Prior physical-print/live-P1 validation remains pending.

## Editable shortcuts and update settings — 2026-11-01

Removed Select from the available workspace tools and Tab cycle; default is Move, then Rotate, Scale. A/W no longer choose Select. Selection/box selection remain available with all tools. An internal Select sentinel remains only to suppress transform drawing in slice preview. G/R/S retain the two-stage open-controls / instant-operation behavior, including direct axis entry and live readouts.

Added Settings → Keyboard Shortcuts, with grouped actions, click-to-record combinations, clear and Restore Defaults. Effective bindings persist in versioned UserDefaults; menu commands, preview scrubbing, native viewport routing and help text read the same catalog. Conflict detection includes reverse tool cycling; X/Y/Z constraints, numeric transform input, Enter/Escape and standard macOS window/text-edit commands are protected. Shortcut capture is foreground/window scoped and stops on Escape, window focus loss or tab departure. Ordinary menu shortcuts yield while editing text. No global input monitoring or UI automation. Native capture tests use inert NSEvents and an isolated defaults suite, leaving real preferences intact.

Added Settings → Updates with actual installed bundle version/build, Development channel, disabled update controls, explicit unconfigured Sparkle status, a public-release-notes placeholder and GitHub Releases link. Current development notes are separately labeled. No Sparkle SDK, appcast, network checks or automatic download/install has been added. Before public releases, integrate signed Sparkle updates and populate real release notes; don't present these disabled controls as operational.

Validation: Release build, `bash Scripts/test.sh` (147 tests, 2 optional skips, 0 failures, 42 P1 presets), `swift Scripts/check-shortcut-settings.swift`, `swift Scripts/check-transform-shortcuts.swift`, `swift Scripts/check-transform-fields.swift`, and `git diff --check` passed. One new validation test exposed that a multi-character special key could satisfy the letter test; fixed to require one printable letter before the passing run. Native handler checks cover removed A/W/V bindings, three-tool cycling, remapped two-stage transforms, repeat guards and axis entry. No UI screenshots/automation or printer operations.

Next manual check: ⌘, → Keyboard Shortcuts; remap G to T, verify first/second press and hints, restart persistence, reject a conflict, clear/reset, normal number/decimal entry in settings and transform fields, and Updates placeholder layout. Prior live P1/physical support validation remains pending.

## Header printer left padding — 2026-11-01

Increased the printer selector name's left inset from 10 to 20 pt to visually balance the trailing status-dot padding per the user's screenshot. Expanded measured control width by 10 pt; preserved trailing padding, 40 pt height and 12 pt continuous hover corners. Long names truncate with the revised available width.

Validation: Release `bash Scripts/build.sh`, updated existing `swift Scripts/check-printer-selector.swift` (short/long names at 1×/2×) and `git diff --check` passed. No UI automation or printer activity. Next manual check: header hover padding balance. Other validation backlog remains unchanged.

## Monitor tab label — 2026-11-01

Renamed the visible Device tab to Monitor and updated the shared UI naming agreement. Internal routing remains unchanged. Validation: Release `bash Scripts/build.sh` and `git diff --check` passed. No tests added for the label-only change. Next manual check: top tab reads Monitor; prior validation backlog unchanged.

## Monitor header camera control and printer spacing — 2026-11-01

Moved camera on/off from the camera card's corner switch to the Monitor tab's top-right header button. It uses the shared 40 pt header CTA sizing, says Turn camera on/off based on real requested state, observes PrinterLink directly and reuses setCameraEnabled. Offline start remains disabled; existing tab-leave/disconnect cleanup is retained. Removed the card switch. Reduced header printer leading reservation from 76 to 60 pt: halves the approximately 32 pt gap after native traffic lights without overlapping them; preserves the printer button's own recently adjusted padding.

Validation: Release build, `swift Scripts/check-printer-controls.swift` (captured sends only; includes camera lifecycle) and `git diff --check` passed. No live camera/printer operations or UI automation. Next manual check: Monitor header CTA toggles camera and card has no switch; header printer gap. Existing live-P1 validation remains pending.

## Correct symmetric printer-button padding — 2026-11-01

User clarified that the previous 20 pt left inset was too large: padding before Photon’s P must match the gap after the status dot. Restored 10 pt on both sides and derive total control width/text space from shared padding, status-gap and dot-diameter constants, preventing asymmetric arithmetic. Preserved the reduced external gap beside traffic lights. Recorded the exact symmetry requirement in AGENTS.md.

Validation: Release build, existing offscreen printer selector checks at 1×/2× and `git diff --check` passed. No UI automation or printer operations. Next manual check: equal internal hover padding before name and after dot; prior backlog unchanged.

## Explicit +7 left inset — 2026-11-01

Applied user's exact follow-up: add 7 to the printer button's internal leading padding (10 → 17 pt), keep trailing padding at 10 pt and external traffic-light gap unchanged. Separate leading/trailing constants now drive width and text placement. Updated shared agreement to the latest explicit adjustment.

Validation: Release build, existing offscreen printer selector checks and `git diff --check` passed. No UI automation or printer actions. Next manual check: requested extra leading space; prior backlog unchanged.

## Transient duplicate printer menu title — 2026-11-01

User screenshot showed an unchecked Photon P1 title above the checked real printer row while connecting. Native pull-down menu construction added a same-name first/title item and relied on AppKit to hide it; status changes could replace the menu during tracking. The title placeholder is now explicitly hidden and disabled. PrinterSelectorButton owns menu tracking and defers replacement until after close/action dispatch, coalescing multiple updates to the latest menu. Action tags/checkmarks and native popup behavior are retained. No printer records were removed or deduplicated: the extra row came from title construction, not discovered printer data.

Validation: Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Extended existing offscreen checks verify exactly one visible row for one printer, hidden disabled title, no replacement during a simulated open-menu delegate lifecycle, latest queued replacement after close, and preserved action tag until deferred dispatch. Existing drawing checks at 1×/2× also pass. Tests call delegates directly without opening menus/UI or connecting to hardware. Next manual check: open header menu through connecting/online changes and select Connect/Disconnect or another printer; ensure no extra title row and actions still work. Prior live-P1 validation backlog remains.

## Printer connection submenus — 2026-11-01

Moved Connect/Disconnect from the root printer menu into each printer's native arrow submenu. Rows show name • compact status (Offline/Connecting/live work state for selected printer; Not connected for inactive entries whose online state is unknown). Selected row keeps its checkmark. Full connection/error detail is retained as a tooltip rather than a long root status row. Unselected printers offer Use printer plus Connect; Connect selects that printer and connects, preserving an offline selection option. Add/Manage remain at root. Submenu commands carry stable printer UUIDs and explicit target/actions, validating printer existence/selection before dispatch; they do not depend on popup selected-index state. Prior hidden-title/deferred-menu-update fix remains.

Validation: Release build, existing `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Extended actual menu-builder checks cover inline status/checkmark, submenu presence, correct Connect/Disconnect label/tag, target and printer UUID for selected/inactive configurations. Existing hidden-title, deferred-update and offscreen drawing checks pass. No UI automation or live printer actions. Next manual check: header row → Connect/Disconnect submenu, selecting inactive printer via Use printer/Connect, and Add/Manage; prior live-P1 backlog remains.

## Remove printer menu tooltip — 2026-11-01

Removed the per-printer status tooltip at user's request. While the selected printer is connecting, its submenu now begins with a disabled grey Connecting… item followed by Disconnect. Other printer actions/status remain unchanged. Validation: Release build, existing offscreen menu checks (extended for no tooltip and disabled connecting row) and `git diff --check` passed. No live printer actions or UI automation. Next manual check: submenu hover has no tooltip; connecting row appears grey. Prior backlog unchanged.

## Manage-only header printer menu — 2026-11-01

Removed Add printer… from the header dropdown; Manage printers… remains and Settings retains its Add controls. Removed the now-unused header Add callback/sheet and its old help tooltip. Validation: Release build and `git diff --check` passed. No tests added for menu-entry removal; no UI automation/printer actions. Next manual check: header menu contains printer submenus and Manage, with Add available through Settings. Prior backlog unchanged.

## Retry-aware printer connection actions and live menu status — 2026-11-01

User correctly identified that a pending connection/retry must offer Disconnect, not Connect. PrinterLink now exposes menu status/action derived from both phase and wantsConnection: Connecting… during handshakes, Reconnecting… after a failed attempt with an outstanding retry, Offline only when not attempting, and actual work status online. Every printer submenu begins with a disabled grey status followed by actions. Inactive saved printers retain Not connected rather than invented reachability.

Resolved a second source of stale status: entirely deferring menus while open froze labels/actions. PrinterSelectorButton now updates existing menu items in place when printer UUIDs and menu structure match (status text/checkmark/action tag/target), preserving item identity and the explicitly hidden title. Structural changes remain deferred until close/action dispatch. Thus an expanded Connect action can become Disconnect during connection/retry without replacing the tracked menu.

Validation: Release build, `swift Scripts/check-printer-selector.swift`, `swift Scripts/check-printer-controls.swift` and `git diff --check` passed. Tests verify expanded menu updates through Offline → Connecting → Reconnecting → Idle with unchanged menu/action identity and correct Disconnect tag; actual PrinterLink retry/offline/connecting presentations are checked with inert state and captured sends. Existing deferred-structure, title hiding and 1×/2× drawing checks pass. No live printer operations/UI automation. Next manual check: expanded submenu tracks live state and Disconnect cancels retry; prior live-P1 backlog remains.

## Single grey printer status, actions-only submenu — 2026-11-01

Removed repeated disabled status from printer submenus per user's latest decision. Root rows keep name • status; attributed menu titles leave the printer name in native text color and render separator/status in secondary grey. Submenus contain only Connect/Disconnect and, for inactive printers, Use printer. Live in-place updates now copy attributed titles too, so retry state and grey styling remain synchronized without replacing tracked menus. No tooltips added.

Validation: Release build, `swift Scripts/check-printer-selector.swift` and `git diff --check` passed. Updated existing checks verify actions-only counts, status-only grey attributes, native name color and live attributed status changes. No UI automation/live printer actions. Next manual check: root status is grey, name stays white, submenu has actions only; prior backlog unchanged.

## Remove Services app-menu item — 2026-11-01

User explicitly requested removing Services from Resinroom's macOS application menu. Replaced SwiftUI's systemServices command group with an empty group using the SDK-supported command placement. No OS settings or other applications changed. Validation: Release build and `git diff --check` passed. No new tests for this menu declaration; no UI automation. Next manual check: Resinroom application menu no longer lists Services. Prior backlog unchanged.

## .resin projects and Finder/Dock/window opening — 2026-11-01

User could save projects but Finder double-click and Dock-icon drops did not open them. Found two concrete gaps: the project UTI was exported but absent from CFBundleDocumentTypes (only mesh formats were registered), and AppDelegate/window drops sent all files to the mesh-only import queue. Added owner/editor project document registration with .resin preferred and legacy .resinroom accepted. New saves default to .resin. Saving an opened legacy file offers a new .resin path, leaving the old file intact. Internal recovery filename stays unchanged for compatibility.

Added shared DocumentFiles routing: one project opens via the same URL-based openProject used by File → Open Project; model batches retain the existing sequential import queue. Dock/Finder open/openFiles and window drops now call unified intake, including queued cold-start delivery. Mixed projects/models and multiple projects are rejected with a clear message. Project open retains bounded read, busy/interaction/import guards and unsaved-change confirmation; commits pending field edits, resets history, switches to Prepare and clears external preview. Recovery offer avoids competing with a currently opening/importing file.

Also fixed missing project state: saves/recovery now include support settings and supports-enabled state alongside geometry/transforms/material snapshots. Optional fields preserve reading existing format-1/2 projects; absent settings load defaults. Invalid saved support settings are rejected, save refuses invalid settings, and support edits mark an existing plate dirty. No printer credentials/connections are stored. Existing serialization tests plus new disk tests verify geometry/transform/support state round-trips for .resin and legacy extensions.

Validation: Release build; `bash Scripts/test.sh` (150 tests, 2 optional skips, 0 failures, 42 factory presets); `swift Scripts/check-project-opening.swift` (actual delegate methods with inert adapters, deferred cold-start single delivery, document-role/preferred-extension plist validation); `plutil -lint App/Info.plist`; `git diff --check` all passed. No Finder/Dock UI automation or printer actions. Relaunch script installs/registers the updated bundle with Launch Services.

Next manual check: Save a plate as .resin, modify it, reopen by Finder double-click and Dock/window drop, confirm discard/cancel behavior and support/material restoration; try a preexisting .resinroom file. No user-supplied saved file was inspected. Prior live-P1/physical support validation remains pending.

Post-install registration check (read-only UniformTypeIdentifiers/CoreServices, no UI): `.resin` resolves to `com.robbietilton.resinroom.project`, preferred extension is `resin`, and default Editor is `com.robbietilton.Resinroom`. Updated build was installed and relaunched successfully.

## Settings visual consistency and bottom-edge scrolling — 2026-11-01

Keyboard Shortcuts now keeps header padding separate from the ScrollView: the scrolling viewport reaches the window bottom, while content padding scrolls inside it instead of creating a fixed blank bottom strip. Explicit fill frames keep the tab body full size. Keyboard Shortcuts and Updates use AppTheme's black background and flat #151515 rounded cards matching Printers, replacing default system-grey GroupBoxes. Matched title (20 pt), body (12 pt), secondary note (11 pt), section heading (13 pt semibold), card inset/corners (16/12 pt) and separators. Shortcut recording/actions and update placeholder behavior unchanged. Corrected Printers' tab-reference note to Monitor.

Validation: Release build and `git diff --check` passed. No tests added for styling/layout-only changes, no UI automation or printer actions. Next manual check: Settings tabs share black background/card hierarchy; Keyboard Shortcuts content scrolls through the window bottom without a fixed padded strip. Prior validation backlog unchanged.

## Header and toolbar button hover states — 2026-11-01

Added shared enabled-only hover/pressed surfaces to workspace tabs, Import model/Send/Monitor camera header CTAs, object-panel toggle, and neutral buttons (including Arrange/Auto-prepare/center/drop). Neutral buttons brighten to #333 on hover and a distinct lighter press; selected tab/tool surfaces keep orange with separate hover/press feedback. Disabled controls retain resting fill/dim state. Existing CTA dimensions/corners retained. Replaced the native transform segmented Picker with three explicit Move/Rotate/Scale buttons to provide per-handle hover feedback, preserving workspace.tool bindings, shortcut hints and selected accessibility traits. Native printer selector retains its existing hover implementation.

Validation: final Release build and `git diff --check` passed. No new tests for reversible styling; no UI automation/screenshots or printer actions. Next manual check: hover/press active/inactive tabs, import CTA, transform tools, Arrange/Auto-prepare with a loaded object, and object-panel toggle; disabled buttons should not light up. Prior validation backlog unchanged.

## Clear transform axis labels — 2026-11-01

Reserved a noncompressing 12 pt width for X/Y/Z labels in TransformBar and increased label-to-field gap from 3 to 6 pt for Move/Rotate/Scale controls. CommitTransformField now honors SwiftUI's proposed size explicitly, preventing native intrinsic-width layout from extending into adjacent labels. Numeric field width and commit behavior unchanged.

Validation: Release build, `swift Scripts/check-transform-fields.swift` and `git diff --check` passed. No new tests for label spacing; existing native delegate checks verify editing behavior. No UI automation or printer actions. Next manual check: axis glyphs remain unobscured in top toolbar/lower-left transform panel including field focus; prior backlog unchanged.

## Transform input hover/centering and panel polish — 2026-11-01

Transform inputs now share PanelInputSurface with the sidebar: #202020 rest and #2A2A2A hover, respecting disabled state. Fixed vertical alignment regression from the previous explicit native sizing: CommitTransformField keeps the proposed width but reports its natural cell height, allowing SwiftUI to center it within the 22/26 pt rounded input rather than pinning text to the top of a full-height native field. Existing field editing/commit logic unchanged.

Also completed the earlier prepared bottom-left panel patch: slim red/green/blue markers inside the leading edge of per-axis inputs and Move/Scale live readouts, units within panel inputs, and an Esc Cancel / OK Enter key-hint footer replacing duplicate instruction text. Top toolbar retains its X/Y/Z labels; bottom-right key guidance remains. Footer is keyboard guidance, not new clickable transaction buttons; existing Enter commit/Escape cancellation behavior remains. No support touchpoint-marker or support geometry changes were requested/applied from the intervening informational question.

Earlier write approval review timed out twice; no repo edits occurred then and the patch was staged in /private/tmp. A later short apply command succeeded, so no workspace reopen is required to finish this change. Validation: Release build, `swift Scripts/check-transform-fields.swift` (focus-loss commit, Enter deduplication, precision, invalid input and Escape) and `git diff --check` passed. No UI automation, screenshots or printer actions. Next manual check: toolbar numbers center at rest/editing, hover fill matches sidebar, bottom-left axis markers/footer. Prior backlog unchanged.

## Offline after three attempts, quiet automatic recovery — 2026-11-01

User wanted a stable Offline indication without losing automatic discovery when powering the printer back on. Added ConnectionRetry policy: wait 5 s after the first failure, 15 s after the second, then 60 s after the third and subsequent failures. Counters cap at three, reset on successful subscription/manual Connect/Disconnect, and automatic retries preserve failure history. After three failures, header/menu/status badges show Offline with a grey indicator throughout background probes (no flashing Connecting/Reconnecting). Monitor explains that checks continue automatically every minute. Disconnect cancels retries; header/Settings/Monitor actions consistently offer Disconnect while connection is requested. Existing generation checks prevent old delayed retries from reconnecting after cancellation or printer changes.

Added a 20 s whole-attempt deadline covering credential handshake/TLS/MQTT subscription so a stalled attempt cannot stay connecting indefinitely. Deadline cancels on stop or successful subscription. Existing connected telemetry refresh/heartbeat behavior unchanged. Retry interval is the wait after an unsuccessful attempt, not a timer that overlaps in-flight connections; one printer link remains active at a time. No new discovery network protocol.

Validation: final Release build, `bash Scripts/test.sh` (151 tests, 2 optional skips, 0 failures, 42 presets), actual-link captured-send controls check, native selector regression check and `git diff --check` passed. Core tests cover 5/15/60 schedule, threshold, capped long-run retries/reset; link checks verify stable Offline during probes, Disconnect availability and online/reset transitions. All tests offline/inert; no live printer actions or UI automation. Next manual check: leave printer off through three attempts, confirm stable grey Offline; turn it on and allow a minute plus connection time; confirm automatic online transition, and Disconnect prevents recovery until Connect. Prior physical/live-P1 backlog remains.

## Persistent lower-left transform controls — 2026-11-01

The lower-left panel now renders from active Move/Rotate/Scale tool plus selection, independently of the optional shortcut-arming state. It stays visible after Escape, after toolbar/Tab tool selection and through modal transform cancellation. Removed its X close control, Esc/OK footer/keycap helper and duplicated multi-selection guidance. Removed Move/Rotate numeric fields from the top toolbar; all numeric transform editing remains in the lower-left panel with existing axis markers/hover/centering. Center/drop, Arrange/Auto-prepare remain in the toolbar.

G/R/S two-stage shortcut arming remains unchanged; Escape disarms an idle shortcut or cancels an active modal transform without changing the active tool or hiding controls. Repeated idle Escape is consumed without affecting the panel. Bottom-right key guidance no longer advertises opening/closing an always-visible panel. Added the explicit layout rule to AGENTS.md and refreshed README.

Validation: final Release build, `swift Scripts/check-transform-shortcuts.swift`, `swift Scripts/check-transform-fields.swift` and `git diff --check` passed. Native routing checks now assert Escape/repeated idle Escape preserve the tool, while first/second press behavior, axis locks and editing regressions remain passing. No UI automation/screenshots or printer actions. Next manual check: select a model, switch all tools via toolbar/Tab/G/R/S, Escape during a drag and idle; lower-left panel remains, top numeric fields/X/footer absent. Prior backlog unchanged.

## Camera icon-only hover opacity — 2026-11-01

Viewport Zoom/Pan/Focus/Projection icons now use white at 70% opacity at rest and 100% when hovered, in both Prepare and 3D Preview via the shared native button. Native tracking areas update tint on enter/exit and refresh from pointer position when layout changes. Circle layer background remains its existing black 18% alpha; hover never changes it. Existing click/relative-drag behavior untouched.

Validation: Release build and `git diff --check` passed. No new tests for hover-only styling, no UI automation/screenshots or printer actions. Next manual check: icons brighten on hover and dim on leave while circle fills remain unchanged; pan/zoom drag still works. Prior validation backlog unchanged.

## Transform button spacing — 2026-11-01

Added a 4 pt gap between Move/Rotate/Scale buttons in the top toolbar, preserving their sizes, selection and hover states. Validation: Release build and `git diff --check` passed. No tests for spacing-only change or UI automation. Next manual check: small visible gaps in the three-tool group; prior backlog unchanged.

## Transform button gap refinement — 2026-11-01

Reduced Move/Rotate/Scale gaps from 4 to 2 pt per user request. Release build and `git diff --check` passed. No new tests for this spacing-only change; no UI automation or printer actions. Prior validation backlog unchanged.

## Lighter workspace tabs background — 2026-11-01

Lightened the shared Prepare/Preview/Monitor tab container from white 4.5% to 8% over black. Selected orange and individual hover/press styles unchanged. Validation: Release build and `git diff --check` passed. No new tests for color-only change, UI automation or printer actions. Prior backlog unchanged.

## Preserve camera through Arrange and Auto-prepare — 2026-11-01

Removed the explicit Home camera command after Arrange and Auto-prepare. Both continue moving/preparing geometry and updating supports/history as before, but leave the current camera target, rotation, zoom and projection unchanged. Renderer already applies camera changes only when the command UUID changes, so no additional renderer behavior was needed.

Validation: Release build and `git diff --check` passed. No new tests for removal of two presentation commands; no UI automation or printer actions. Next manual check: pan/orbit/zoom to a distinct view, run either action and verify view stays fixed while objects update. Prior backlog unchanged.

## Inactive tab hover and Monitor image gutters — 2026-11-01

Completed both interrupted requests. Inactive Prepare/Preview/Monitor tabs now hover black using a per-style hover color override; default button hover, active orange hover and pressed colors are unchanged. Monitor's printer photo now uses the full inner card width at its original aspect ratio instead of the fixed 180 pt fit height, with a subtle 4 pt continuous corner clip. Existing card gutters remain.

Validation: Release build and `git diff --check` passed. No new tests for presentation-only changes; no UI automation/screenshots or printer actions. Next manual check: inactive tab hover black while other hovers remain as before; photo aligns with printer card content gutters and has rounded corners. Prior backlog unchanged.

## Object visibility eyes, drag painting and subtle tab hover — 2026-11-01

Replaced each Objects-row cube icon with a native eye/eye-slash control. Single click toggles one object. Press-drag across eye controls paints the first object's new visibility state onto every eye crossed; revisiting does not toggle again. The source button tracks drags/hit-tests other eye controls in the same workspace, allows native list autoscroll, and finishes on mouse-up, window/app focus loss or removal. Keyboard/accessibility activation still toggles one object. Workspace snapshots a whole visibility stroke and commits one undo step on completion; hiding clears the object's viewport selection. Paint history flushes before ordinary edits/undo/redo/save. Old support mesh is cleared immediately while regeneration for visible objects is debounced.

SceneObject now persists isVisible, defaulting true for legacy projects lacking the field. Hidden objects stay in the Objects list/project/recovery/history, with a dimmed label. Visible-only snapshots drive rendering, picking/box selection/focus, supports, Preview/model checks, slice estimates and print export. Core MeshSlicer/PlateSlice/support/export entry points independently filter hidden objects, including bounds checks, so an out-of-bounds hidden object cannot block or leak into output. All-hidden export/slice is rejected rather than producing a job. Arrange/Auto-prepare process visible objects and merge results by UUID, retaining hidden geometry/transforms; duplicate placement ignores hidden occupancy. Transform starts/center/drop/plate corrections exclude hidden selections.

Also applied the user's approved tab hover: inactive tabs use subtle #242424 and white text on hover, keeping the orange active tab and other hover styles unchanged.

Validation: Release build; `bash Scripts/test.sh` (155 tests, 2 optional skips, 0 failures, 42 factory profiles); `swift Scripts/check-visibility-paint.swift` (actual workspace methods with inert adapters: fixed-state drag, one undo per gesture, single click, selection cleanup/busy guards); transform shortcut regression script; `git diff --check` passed. New core tests cover project visibility round-trip/legacy default, hidden-object exclusion from supports/layers, all-hidden rejection, and identical decoded PP1 layers with hidden objects present for both supported/unsupported exports. No UI automation/screenshots or live printer actions.

Next manual check: eye single click, drag down/up across mixed visible/hidden rows, undo/redo a whole swipe, save/reopen hidden state, verify no hidden models/supports in Preview, and verify new inactive-tab hover. Prior physical/live-P1 validation remains pending.

## Preview support color follows model hue — 2026-11-01

In Preview's 3D/split model viewport, support geometry now uses the same blue-grey base color as its models, darkened by 20% in linear RGB (a subtle perceptual darkening). The model base constant is shared with support tint derivation to avoid mismatched hues. Prepare's existing ivory support color and slice/island overlays are unchanged. Current models share one global viewport color; no per-object material colors or support ownership scheme was added.

Validation: Release build and `git diff --check` passed. No new tests for render-color-only change; no UI automation or printer actions. Next manual check: Preview 3D/split supports match model hue and read slightly darker while scrubbing; prior backlog unchanged.

## Consistent support hue in Prepare and Preview — 2026-11-01

User still saw ivory/yellow supports after the previous Preview-only change. Removed the conditional Prepare fallback so all 3D viewport support geometry uses the model's blue-grey base hue darkened by 20% in linear RGB. This also avoids the old color while a Preview slice height is temporarily unavailable. Slice/island overlays unchanged.

Validation: Release build and `git diff --check` passed. No tests for uniform-color-only change or UI automation. Next manual check: supports are blue-grey/darker in Prepare as well as split/3D Preview; prior backlog unchanged.

## Repair Photoshop-style eye dragging and remove blue highlight — 2026-11-01

User reported eye drag still failed and eye clicks highlighted blue. Replaced the NSButton (which explicitly took first responder) with a custom focus-free NSControl: no focus ring, no button selection/pressed tint, explicit neutral eye drawing and accessibility press action. It ends existing text editing without focusing the eye or selecting a list row.

Moved stroke lifetime/event routing into a retained, app-local VisibilityEyeDrag session instead of the originating row. It monitors only the active drag/up sequence, so SwiftUI recycling/remounting rows no longer ends the stroke. A weak registry supplies visible eye rectangles in the same workspace/window; segment/rectangle intersections paint all eyes crossed between sparse events, including fast upward/downward swipes. Re-entered eyes retain the first eye's target state via existing VisibilityStroke. Mouse-up or app/window deactivation finishes one undo transaction and removes monitors/observers. Autoscroll and accessibility single-toggle remain. This captures user gestures inside the app; tests never inject OS input.

Validation: Release build; full core suite (156 tests, 2 optional skips, zero failures, 42 presets); `swift Scripts/check-visibility-paint.swift`; new `swift Scripts/check-eye-drag.swift`; `git diff --check` passed. New session harness runs actual drag/workspace methods against inert window/event/row adapters, verifying original-row replacement, skipped-row swipes, revisits, single clicks, one undo and release/focus-loss cleanup. Core segment tests cover both directions, outside-column misses and stationary clicks. Initial harness lacked CoreGraphics import; corrected before passing. No UI automation/screenshots or live printer operations.

Next manual check: click eyes without blue focus/row selection; drag both directions across mixed hidden/visible rows, including quick swipes and scrolling, and undo once. Prior validation backlog remains.

## Darker supports — 2026-11-01

Darkened 3D support tint from 80% to 55% of the model's linear RGB, preserving hue in Prepare and Preview. Validation: Release build and `git diff --check` passed. No tests for uniform-color-only change, UI automation or printer actions. Prior backlog unchanged.

## Stable cached supports across object visibility changes — 2026-11-01

User reported all supports disappearing/rebuilding and the plate lifting/lowering when one object was toggled. Removed visibility painting's global support reset. Added SupportPreviewCache keyed by model IDs/mesh IDs/transforms/support settings/layer thickness, deliberately excluding visibility. Existing independent support groups publish synchronously from cache; hiding filters a group's mesh without regenerating others, and showing restores its cached mesh/UUID. Renderer now accepts multiple support meshes and retains unchanged GPU buffers. Hidden-object entries remain cached until their objects are deleted or their signatures change.

Core support planning now partitions independent XY groups using contact/brace/raft interaction bounds. Neighbours whose geometry or bases can interact stay together for collision/raft correctness; only an affected dependency group needs replanning. Each group's pad is disjoint from other groups, avoiding overlapping pad z-fighting. Canonical Preview/export use the same group planning and combine the resulting pillars/braces into one plate plan with merged raft. Plan ownership/components let Auto-prepare seed the preview cache from its existing results instead of re-planning everything after the operation. Geometry/settings changes invalidate only matching keys; deleted dependencies invalidate their group. Cached groups stay displayed if another group is still generating or fails. Obsolete workers are cancelled/generation guarded.

The displayed plate lift is now an explicit policy based on enabled supports, valid settings and visible parts, not whether a temporary mesh exists. Thus missing/in-flight support meshes don't raise/lower the plate. With no visible parts or supports disabled, lift is zero as expected.

Validation: final Release build, `bash Scripts/test.sh` (160 tests, 2 optional skips, zero failures, 42 presets), actual visibility transaction/eye drag regression scripts and `git diff --check` passed. New tests verify stable mesh UUIDs for three independent parts across hide/show, exactly one cache miss on moving one part, dependency grouping/deletion/settings/thickness invalidation, Auto-prepare seeding, cached mesh vs canonical support raster consistency and unchanged lift after hiding one part with no meshes generated. Existing support/raft/inter-part landing/slicing/export tests pass. No UI automation/screenshots or live printer actions.

Next manual check: generate supports for three separated parts, hide/show each (including eye swipes and after Auto-prepare), confirm unaffected supports stay visible and plate is steady. Interacting nearby groups can regenerate together when their physical dependencies change. Prior physical-print/live-P1 validation remains pending.

## Top-right transform reset button — 2026-11-01

Added a small secondary reset-arrow button in the lower-left Move/Rotate/Scale panel's top-right corner, where its close X used to be. It resets only the active component for selected visible objects and commits the whole batch through one Workspace.change/undo step; a no-op creates no history. Disabled during an instant transform; action also guards active gizmo interactions/busy state. Tooltips/accessibility describe the operation.

Move reset centers the selected group's bounds on the plate and drops its lowest point to Z=0, preserving offsets rather than stacking multiple objects. Rotate restores Euler angles to zero while preserving each object's geometric center/scale/stretch. Scale restores imported shape/size (uniform factor 1 and removal of retained nonuniform deformation) while retaining rotation and geometric centers. Rotation/scale reset raises the group only as needed to keep geometry above the plate. Hidden/unselected objects and camera remain unchanged.

Validation: Release build, full core suite (164 tests, 2 optional skips, zero failures, 42 presets), native transform-field regression script and `git diff --check` passed. New tests cover non-stacking group placement, rotation/scale preservation, nonuniform scale restoration, hidden/unselected exclusion and below-plate correction. No UI automation/screenshots or printer actions. Next manual check: reset each tool, multiple selection, Undo, and disabled reset while in instant mode. Prior physical/live-P1 validation backlog remains.

## Compact saved-project image and Finder providers — 2026-11-01

Explicit Save/Save As now renders a clean, fixed isometric 256×256 bed/model PNG on the save worker. It frames visible models, excludes hidden parts/UI overlays, includes ready cached support meshes, uses flat shading and a 4× MSAA offscreen Metal target, and never captures the screen. Mesh buffers are shared by mesh UUID during the render. Thumbnail failure cannot prevent saving geometry. No extra support planning or slicing occurs for an image.

One optional `_thumbnailPNG` field is embedded first in sorted JSON, preserving format 2 and compatibility with existing version 1/2 projects. No sidecars/resource forks/per-file custom icons. PNG is capped at 96 KiB (at most about 128 KiB encoded); a representative angled block produced 24,817 PNG bytes / 33,111 extra saved bytes, with the warm render + file validation around 0.09 s. This is a measurement of that fixture, not a large-model benchmark. Autosave/recovery do not repeatedly generate images. Old projects need an explicit Save to gain a thumbnail.

Added native arm64 ResinroomThumbnail.appex (QLThumbnailProvider) and ResinroomPreview.appex (data-based QLPreviewProvider for Space bar), embedded/sandboxed with read-only selected-file access. Both share a Foundation-only bounded-prefix reader and ImageIO validation (max 256px), never linking/decoding the model core in Finder. Space-bar preview returns the same PNG, not a second stored image. Project UTI now conforms to public.data/public.content instead of public.json, to avoid advertising project geometry as text. Build version is 3. run.sh also unregisters obsolete temporary Debug app registrations.

Validation: Release app + both extension targets build and deep/strict signing verification pass; full core suite 167 tests (2 optional skips, zero failures), 42 presets; `swift Scripts/check-project-thumbnail.swift` verifies real offscreen render, hidden-object exclusion, PNG dimensions/cap, project geometry round-trip and measured size; `swift Scripts/check-project-opening.swift` and diff checks pass. New core tests cover legacy/no-image files, bounded prefix reads without parsing 8 MiB geometry, malformed/oversized data and hidden geometry persistence.

IMPORTANT integration limitation / next task: installed extensions are visible/enabled in PluginKit at ~/Applications/Resinroom.app and .resin resolves to the correct installed editor/type, but a command-line QLThumbnailGenerator request still produced the generic text renderer. Thus Finder icon and Space-bar delivery are not verified complete. Apple's qlmanage thumbnail command with a forced type hung and was terminated (only that test process). Provider registration was refreshed, including removing an obsolete Debug registration, enabling only Resinroom's two extensions, reloading Quick Look and its per-user plugin worker. No databases were deleted and no UI automation/capture occurred. Do not repeat cache resets blindly. Next: user saves a new .resin, checks Finder thumbnail and Space bar; if still text/generic, diagnose modern Quick Look provider selection/activation with a signed bundled API test host or development signing as appropriate. The PNG itself is verified. Physical/live-printer backlog remains unchanged.

## Reset visibility at default transform values — 2026-11-01

Lower-left transform Reset now appears only if any selected visible object has a non-default active component: position/rotation differs from 0,0,0 or displayed world-axis scale differs from 100%,100%,100%. Tiny floating-point residue is ignored. Header height stays fixed when the icon appears/disappears. Existing reset behavior, undo, interaction guards and current arrow.counterclockwise icon are unchanged; alternative icons discussed with the user, no replacement chosen yet.

Validation: Release build and git diff --check passed. UI-only visibility change; no additional tests or UI automation. Relaunched for manual checking. Prior Finder/Quick Look activation limitation and physical-printer backlog remain.

## Center-point reset icon — 2026-11-01

User chose option D from the zeroing icon comparison. Replaced the transform Reset symbol with smallcircle.filled.circle (outlined circle with filled center dot). Default-value visibility, behavior, size, hover and accessibility remain unchanged. Validation: Release build and git diff --check passed; no tests needed for symbol-only change. Relaunched the new build. Prior Finder activation limitation and print-validation backlog remain.

## Preserve camera on model import — 2026-11-01

Removed frameSelection() from Workspace.importModel's successful completion. File-picker, window/Dock drops, Finder model opening and sequential multi-model batches share this path: imported parts are still selected and centered on the plate, but camera target/orientation/zoom/projection stay unchanged. Explicit Focus Selected remains available. Sample-block and saved-project opening behavior are outside this request and unchanged.

Validation: Release build, shared-route inspection and git diff --check passed. No new tests for the single removed camera command; no UI automation. Relaunched for manual testing. Prior Finder preview activation limitation and physical validation backlog remain.

## Reuse support geometry for XY placement — 2026-11-01

Prepare support-cache requests now accept a common XY translation with identical model/mesh IDs, Z, rotation, uniform/nonuniform deformation, support settings, layer thickness and group ownership. Cached geometry stays in its original coordinates; a lightweight MeshInstance carries the current absolute placement offset. The viewport updates only the model matrix, retaining the same mesh UUID, CPU vertex/index arrays and cached GPU buffers. No support planning, raft union, mesh regeneration or vertex rewrite is needed for cached XY moves. Reset Move, axis handles, numeric edits, keyboard transforms, repeated moves and undo all use the same object-change path. Thumbnail rendering also applies these instance offsets.

Z/rotation/scale/settings changes invalidate geometry. Nearby objects with shared contacts/braces/pads can reuse their group when translated together; relative movement or joining/splitting dependency groups still rebuilds the affected group for correctness. Unrelated groups retain their meshes. Existing Preview/export canonical planning is unchanged; new regression compares translated cached support contacts and sliced masks with that canonical plan after a fractional XY move.

Validation: Release build; full `bash Scripts/test.sh` (171 tests, 2 optional skips, zero failures, 42 presets); `swift Scripts/check-project-thumbnail.swift` (also checks placed instances render identically to baked translated geometry); `swift Scripts/check-shader.swift`; git diff --check passed. New cache tests cover unchanged mesh buffers/UUIDs, absolute fractional offsets and undo, XY-only reset, Z/rotation/uniform/nonuniform scale invalidation, rigid shared groups vs relative movement/group splits, and contact/slice alignment. No UI automation/capture or printer actions. Relaunched for user testing. Prior Finder activation limitation and physical print validation remain pending.

## Dock project opening after Discard Changes — 2026-11-01

User reports viewport freezing after dropping test2.resin on the Dock icon and discarding the current project. Read-only reproduction of the actual Downloads file succeeds: 38,846 bytes, two visible 12-triangle models; core decode ~0.005 s and support generation ~0.011 s combined. Saved file was not modified/copied into the repository. A three-second process sample showed an idle main run loop, not an active geometry calculation; the exact native UI stall was not reproduced under UI automation (none is authorized).

Reworked the risky OS-event/modal path: AppDelegate queues external opens to the next main run-loop turn, including cold-start delivery. A pending-open indicator suppresses competing startup recovery prompts. Workspace reserves the opening operation before confirmation and uses a nonblocking discard sheet instead of runModal during project opens; repeated delivery of the same URL is ignored. Cancel keeps current project/history/viewport. Decode runs with scoped URL access off the main thread; cancellation/generation checks prevent stale loads from replacing a newer operation, and errors clear busy state while retaining the previous project.

Project installation now cancels old derived jobs, replaces objects/material/support settings together under an installation guard, clears old support/inspection caches, then starts supports/checks once with saved settings. A document revision recreates the Prepare viewport only on successful document replacement, preventing stale renderer resources/snapshots when loading existing mesh IDs. Selection starts with the first visible model. Normal imports/moves do not reset this identity. Quit confirmation behavior is unchanged.

Validation: final Release build, git diff --check, updated check-project-opening.swift (deferred warm/cold intake and pending-open lifecycle), and new check-project-loading.swift passed. New script runs the actual Workspace open/confirm/install methods with inert native-sheet/window adapters and real file decoding: confirms asynchronous gating, Discard, Cancel, duplicate delivery, saved settings/selection/history, single derived-job scheduling, clean opens, invalid-file recovery and cancellation without overwriting a newer operation. No core algorithms changed; prior 171-test core pass remains applicable. No UI automation or printer commands.

Next manual check: make an unsaved change, drop test2.resin on the Dock icon, choose Discard Changes, then orbit/select and use tabs. Also try Cancel and File → Open Project. Native UI freeze resolution requires this user confirmation; file validity and control-flow checks are verified. Prior Finder image/Space-bar activation limitation and physical print-validation backlog remain.

## Branded native .resin document icon — 2026-11-01

User confirmed the large Quick Look preview is working (screenshot shows the saved bed/models), but Finder's small file icon is still generic. Added UTTypeIcons to the exported project UTI: AppIcon center badge and RESIN label. macOS now generates the standard folded-corner document shape and composites the existing app artwork itself. No hand-drawn sheet, new bitmap asset, sidecar, resource fork, per-file custom icon, or additional project-file bytes. Existing .resin/.resinroom files inherit the type icon without resaving. Model-specific small Finder thumbnails remain a separate issue; this is the requested branded fallback.

App and both Quick Look extension build versions bumped to 4 to refresh registration coherently. Validation: Release build; updated document registration/intake script; git diff --check; deep signing check during relaunch; native NSWorkspace.icon(for: projectUTI) resolved and rendered the actual white document / amber Resinroom badge / RESIN label to /private/tmp/resinroom-document-icon.png. Inspected that generated API image (no screen capture/UI automation). Relaunched the app. Earlier uncertainty about large Quick Look delivery is resolved by the user's screenshot; Dock-open freeze repair still awaits explicit user confirmation. Physical print validation remains pending.

## Document icon follow-up verification — 2026-11-02

Resumed after usage interruption. Confirmed a3bafb9 was already pushed and the build had been relaunched. Verified both the registered project UTI and the user's actual Downloads/test2.resin through NSWorkspace's icon API: both resolve to the native folded-corner document containing the amber app icon and RESIN label. Inspected generated API output at /private/tmp/resinroom-saved-file-icon.png; no Finder UI automation/capture, per-file writes or file-size changes. No additional application code/build was necessary. Finder may retain previously drawn row icons until it refreshes, but the actual file's system-resolved icon is now correct.

## Real-time Metal X-Ray viewport — 2026-11-02

Implemented X-Ray in the existing Metal viewport, reusing cached vertex/index buffers, instance transforms, camera/projection, visibility, and generated supports. A new fifth camera-stack button and editable Option-Z shortcut toggle it in Prepare and Preview's 3D view. Controls: global Density, Exposure (stops), Contrast, Invert, optional detector blur/grain, and a separate density multiplier for a single selected object. These are session/view settings, not persisted project/material calibration or print settings. Default multiplier is 1 for unassigned objects/supports. Standard shaded mode and saved-file thumbnails retain their original rendering.

GPU technique: signed boundary-distance integration, an order-independent equivalent of summing entry/exit pairs for consistently wound closed solids. Every face is rasterized with culling/depth rejection disabled into an RG32Float target; front distances subtract, back distances add. Each object's signed sum is resolved separately (absolute handles globally reversed winding), weighted by its own attenuation, then accumulated in an R32Float optical-depth target. Transmission exp(-tau) is computed in linear space before exposure/contrast and sRGB presentation. Default black background/dense bright mode; Invert gives white-background negative. No alpha transparency, Fresnel/specular/glow, ray tracing, BVH, invented interiors, depth-layer cap, or new framework. Background plate/axes are excluded from the radiograph. Original native camera and transform overlays remain.

Clipping clamps endpoint distances to the retained ray segment, including Preview's Z slicing plane, rather than discarding exit faces. Open/non-manifold/inconsistently wound or not-yet-inspected models use an explicitly labelled 0.5 mm shell approximation with bounded grazing correction. This is not reconstructed solid thickness. Consistently wound cavities subtract empty space; independent overlapping objects add attenuation. Mixed shell orientation, self-intersections and coincident overlapping solids inside a single imported mesh still need repair/interpretation; this is not a voxel union or print-validity test. Edge inspection does not certify those cases. Generated supports use signed integration; overlapping primitives count overlapping material multiplicity.

Performance: lazy X-Ray pipeline/resources; two floating-point targets bounded to a 1536px long edge (~28 MB maximum combined at square aspect). Camera motion uses 768px; a debounced redraw restores 1536px 200ms after settling. No continuous redraw while idle, temporal accumulation or geometry readback. Render cost grows with triangle overdraw and object count (one boundary and one resolve pass per object); many thousands of separate parts will cost more. Signed integration avoids repeated depth-peeling geometry passes; it does not retain explicit intersection lists. Numerical arithmetic is FP32. Technique background: NVIDIA's Rendering Thickness Per-Pixel, https://developer.download.nvidia.com/assets/gamedev/docs/English_Advanced_Shading.pdf .

Validation:
- Release build succeeded; full core suite 171 tests, 2 optional skips, zero failures; 42 installed material presets validated.
- Existing swift Scripts/check-shader.swift passed (normal shading/outline/gradient/hard edges).
- New swift Scripts/check-xray.swift extracts and runs the actual XRayGPU implementation offscreen. Numerical assertions cover cube thickness, nested objects/material multipliers, draw-order independence, overlapping spheres, 0.001-unit thin plate, shell fallback, true hollow cavity, reversed winding, near/far clipping, slice cap, perspective ray length, 3D orbit/zoom invariance, empty/silhouette, Beer-Lambert output and inversion. No UI automation or screenshots.
- Synthetic 72-part ~148k-triangle assembly at 1024 square: latest GPU samples ~8–25ms; earlier runs included cold ~44ms. These are GPU timings, not guaranteed end-to-end UI frame rates. Larger scenes not benchmarked.
- Generated and inspected offscreen PNG /private/tmp/resinroom-xray-mechanical.png: explicit hollow bearing, shaft, crossbar and bolt geometry at millimetre scale; underlying mechanical parts remain visible through the housing. No generated/invented interior geometry in app.
- git diff --check passed. Relaunch and commit/push follow below.

Manual check: toggle the fifth round camera button or Option-Z, orbit/pan/zoom, adjust Density/Exposure, select individual objects for Selected density, switch Invert, then toggle back. In Preview, scrub clipping while in 3D X-Ray. Visual/user performance acceptance and real imported mechanical assemblies remain user checks. Prior saved-project Dock/Discard freeze repair still awaits user confirmation; printer actions were not used.

Final checkpoint: Release build and signing/install succeeded; Scripts/relaunch.sh closed the old app and launched the new build. The existing stale Debug registration warning (-10814) remains harmless. Changes committed/pushed to private main; no printer activity.

## Dock-import viewport stall and A4 icon — 2026-11-02

User reproduced sample block -> Dock model import: outliner changes correctly, but Metal image freezes while native camera gizmo still orbits. Added bounded 2 MB render diagnostics in NSTemporaryDirectory()/resinroom-render.log (counts/events only, no model paths/data). Log shows successful GPU completion/presentation before failure, then scene updates without any draw callbacks. Added coalesced main-queue explicit MTKView.draw requests on scene updates and camera changes, outside the current SwiftUI/native event transaction; this avoids relying solely on paused MTKView needsDisplay delivery after Dock/native-sheet activity. Also uses this for stationary X-Ray refinement. No continuous rendering loop. Exact native user reproduction must still be retested; no UI automation performed.

Approved A4 sphere icon implemented as native template vector: solid crescent highlight and continuous circumference normally, dashed circumference in X-Ray. No gradient. Release build, existing shader regression checks and diff check passed; relaunched. Diagnostics retained for the user's next reproduction.

## Fixed X-Ray appearance and native resolution — 2026-11-02

User removed adjustable visualization UI: deleted XRayControls and both Prepare/Preview placements; Density is now a fixed 4.0 and Contrast fixed 2.5. Sphere icon remains white in both modes (70% resting / 100% hover), with dashed outline indicating enabled; never orange. Removed camera-motion downsampling and stationary refinement timer. X-Ray buffers now match native drawable pixels at all times, without the 1536px cap. Added 4x MSAA to signed boundary accumulation and resolves into the FP32 length buffer before per-object optical accumulation. This increases GPU memory/fill cost at large Retina sizes; no silent quality reduction. Other rendering modes unchanged.

Release build, check-xray.swift numerical GPU regressions and diff check passed. Latest synthetic 72-part 1024px timings ~8–22ms (not an end-to-end frame-rate guarantee). Relaunched for visual testing. Native-resolution buffers use approximately 44 bytes/pixel including the 4x boundary attachment; large windows cost more memory than the prior capped mode. Dock-import diagnostics remain enabled pending user confirmation.

## Keep viewport environment in X-Ray — 2026-11-02

X-Ray now runs after the existing gradient, lowered build plate/grid, FRONT label and axes have rendered. Only model/support attenuation changes: the completed Beer-Lambert radiograph is composited over that scene using its attenuation-derived intensity; surfaces are still integrated as thickness, not individually alpha blended. Pixels without material are discarded, preserving the original background exactly. Fixed density/contrast, full native resolution and 4x MSAA remain. Release build, X-Ray numerical tests, normal shader tests and diff check passed; rebuilt/relaunched for user visual confirmation.

## Neutral matte build plate — 2026-11-02

Removed blue tint from analytic grid and perimeter: equal RGB channels at similar brightness. Plate base was already neutral; shader explicitly keeps it neutral. Added a restrained broad neutral environment-light patch (maximum +0.003 linear intensity) for a subtle matte/diffuse surface appearance. This is soft illumination, not a screen-space reflection of models. Front marker/accent and axis identifiers retain their semantic colors. Shared plate shader covers normal and X-Ray environments. Release build, normal shader pixel regressions and diff check passed; relaunched. No extra render passes/textures or continuous rendering.

## X-Ray Preview current-section overlay — 2026-11-02

Restored the current sliced layer over the 3D X-Ray radiograph at alpha 0.5. Uses the existing section raster: empty pixels discarded, orange section and red island markings retain their colors at half opacity. Draws after radiography so the current layer remains visible while scrubbing. Regular shaded Preview keeps full-opacity section. Release build, existing shader regressions and diff check passed; relaunched for user verification.

## Dimmer plate grid — 2026-11-02

Reduced neutral grid-line linear intensity by 50% (0.083 -> 0.0415). Plate fill, perimeter and FRONT marker remain as before. Shared shader applies in normal and X-Ray views. Release build and diff check passed; relaunched.

## Black plate grid — 2026-11-02

User preferred trying black grid lines over the dimmed grey. Analytic grid target is now neutral black (0 linear RGB); antialiasing still blends edges into the plate. Release build and diff check passed; relaunched.

## Live viewport color palette — 2026-11-02

Added paint-palette button beside Arrange in Prepare toolbar. Popover exposes native macOS color pickers for plate fill, grid, perimeter, background gradient top/bottom and Reset. Updates live through workspace observation/explicit frame requests; saved in UserDefaults, shared with Preview and X-Ray environments. Default grid returns to neutral grey #515151 after user rejected black. Material/print settings and semantic FRONT/axis colors unchanged. Shader uniforms now include grid/edge/background-top colors; full RGB sRGB-aware dithering preserves gradient quality for colored backgrounds. Broad matte plate light follows selected fill color. Release build, updated actual shader pixel regression harness and diff check passed; relaunched.

## Final plate greys / remove palette UI — 2026-11-02

Fixed display-space neutral greys: plate base 6%, grid 20%, outline 30%, decoded to linear for Metal. Existing subtle matte illumination remains on plate base. Removed toolbar palette button, popover, picker view and editable palette state; prior saved plate/grid/outline overrides no longer apply. Retained previously chosen background gradient from preferences, with original black/#1D1D1D defaults. Release build, shader regression checks and diff check passed; relaunched.

## Neutral studio material and cavity rendering — 2026-11-02

Replaced blue-grey object material with equal-channel neutral grey (0.34 linear); generated supports remain darker versions of that neutral material. Stronger directional key/fill shading plus two broad white specular lobes make curved surfaces easier to read. Specular half-vector uses current camera back direction; geometric face normals remain independent of imported shading normals. Out-of-build-volume warning color stays semantic orange.

Added screen-space cavity enhancement using existing scene depth and a depth-tested model/support mask. Reconstructs world positions from inverse view-projection, samples eight directions at two radii, darkens concave features and subtly lifts convex ridges. Radius scales with Retina drawable ratio; rejects distant/background samples to limit halos. Model mask keeps plate/gradient outside effect. One extra model mask pass and fullscreen pass; cached geometry reused. This is local depth-based cavity shading, not full ray-traced AO; hidden geometry contributes no occlusion and tiny subpixel details remain resolution dependent. X-Ray rendering path returns before cavity and retains its existing appearance.

Release build and expanded offscreen check-shader.swift passed: existing source-normal independence/hard edges/gradient/selection tests plus actual cavity pipeline flat-plane neutrality, recess darkening, mask exclusion and grayscale output assertions. Updated selection mask fragment respects clipping and now receives its uniform buffer in both renderer and tests. git diff --check passed; relaunched for user visual confirmation. No UI automation or printer access.

## Rotated model false build-volume warning — 2026-11-02

User reports case-board1.obj falsely outside volume after rotation/supports. Found shared SceneObject.worldBounds transformed the eight local AABB corners, which include empty space around rounded/irregular geometry. This can report false XY overflow or negative Z even when every actual vertex fits; Prepare warning color, Preview, arrange and export shared this conservative bound.

worldBounds now computes exact extrema of transformed mesh vertices. A per-object thread-safe reference cache keyed by full Transform avoids repeated vertex traversals during camera motion, bounds queries, slicing checks and support scheduling. Value copies share cache safely; changing transform recomputes and querying an older copy cannot reuse stale bounds. Mesh is immutable per SceneObject; cache is excluded from Codable. Existing P1 nominal 223x126x230 volume and support lift remain unchanged. PlateSlice now rejects supported total height before support generation as well as retaining final validation.

Added RotatedBoundsTests: rotated diamond footprint fits even though rotated box corners exceed Y limits; Preview accepts it with/without supports; cache works across copied values/translation/rotation/nonuniform scale; true XY overflow and supported-height overflow still fail. Updated prior raise-to-plate test to expect exact worldBounds (its old assertion explicitly described the previous conservative box extending below the actual mesh). Final fresh full test log /private/tmp/resinroom-bounds-final-tests.log: 174 tests, 2 optional skips, zero failures; 42 installed material presets. User's exact model was not located by read-only filename search; actual saved scene/orientation still needs manual confirmation. No personal geometry committed or printer commands used.

Final Release build and relaunch succeeded; checkpoint committed/pushed for user retest.

## Stronger X-Ray with subdued supports — 2026-11-02

Fixed X-Ray density increased to 6.0 and contrast to 3.0. User's ghost mode interpreted as existing X-Ray toggle. Supports now get their own thickness-integrated radiograph composited at 50% opacity after model radiography, leaving the model's attenuation independent of the support-opacity styling. Full-resolution/4x MSAA, plate/background and half-opacity current slice remain. Separate support optical pass has extra cost when supports are present; it intentionally provides visual separation rather than treating supports/model as one physical exposure. Normal shaded support appearance unchanged.

Release build, check-xray.swift regression suite plus new numerical half-opacity pixel assertion, and diff check passed. Relaunched. Fixed values remain without user-adjustment UI.

## Ghost-support bright-dot correction — 2026-11-02

Inspected actual support mesh construction after user screenshot of bright end dots. Plan.mesh omitted base caps for plate-attached pillars (the separate raft does not geometrically close those openings) and both caps on braces. These open surfaces violate signed entry/exit integration, leaving camera-distance residuals at endpoints that saturate white. Added downward base caps to every pillar and correctly oriented low/high brace caps using each rod's existing ring basis. Intersections between closed primitives still add genuine thickness; no voxel union or blurring required. Analytic support discs used for actual slices are unchanged; this fixes display mesh closure in both Prepare and Preview. Half-opacity ghost composition retained.

New SupportClosureTests verifies on-part pillars plus angled braces have zero boundary/inconsistent/nonmanifold edges, and plate pillars have their own downward-facing entry cap. Full core suite: 176 tests, 2 optional skips, zero failures; 42 presets validated. Final Release build/relaunch recorded below; visual artifact confirmation remains with user. No personal model or printer access.

Release build succeeded and app relaunched with regenerated support display meshes. Checkpoint committed/pushed.

## 2D slice Preview front orientation — 2026-11-02

Vertically flipped the SwiftUI 2D raster display in both Split and Slice modes so -Y/front is at the bottom, matching the 3D top view. Flip is display-only; island highlights travel with their image and layer data, export orientation and 3D section mapping are unchanged. Release build and diff check passed; relaunched for manual comparison using the user's asymmetric controller features.

## Restore unrestricted X-Ray tuning — 2026-11-02

Restored top-left X-Ray panel in Prepare and 3D Preview. Density/Contrast start at 6/3; Exposure, Selected density, Invert, Detector blur and Grain available again. Numeric fields replace bounded sliders: no imposed upper limit; density/contrast reject negatives, exposure accepts signed values, finite-number validation uses existing numeric control. Enter and focus loss commit edits. Values are view/session state, not print calibration. Half-opacity supports retained. Release build and diff check passed; relaunched.

## Duplicate when plate is full — 2026-11-02

User clarified duplication must succeed even when no collision-free spot fits: keep the original placement, create an overlapping copy and allow manual rotation/Arrange/Auto-prepare afterward. SceneDuplicator still prefers nearby free placement. If the group cannot fit its support/margin envelope, the spatial search finds no free center, candidate verification fails, or current supported height cannot fit, it now returns copies at their original transforms rather than refusing creation. New object IDs/names, shared mesh geometry, group-relative transforms and original scene remain intact; workspace selects the new copies and records one undo step. Invalid transforms/spacing and the existing 512-part search limit remain errors. Print bounds validation remains at Preview/export.

Updated full-plate/tall-part regression to expect in-place copies and added oversized-group preservation test. Full suite: 177 tests, 2 optional skips, zero failures; 42 presets. Release build/relaunch and checkpoint follow.

Release build completed successfully and latest app relaunched. Changes committed/pushed.

## Visible overlapping duplicate offset — 2026-11-02

User found exact in-place copies invisible. Retained free-space-first placement, but overlap fallback now moves the selected copy/group by up to 5 mm on each XY axis. Chooses positive direction when both offer equal room, otherwise direction with most room; clamps each shift to actual physical plate boundaries. Does not move Z, rotate, scale or move originals. If an axis is already outside/oversized or has zero physical clearance, that axis stays put; the other may still offset. Ignores automatic support/margin envelopes only for overlapping fallback, so a full-envelope plate still exposes copies within physical boundaries. Oversized groups preserve shared offsets/relative transforms. If neither axis has any room, exact overlap remains necessary.

Updated fallback regressions and added corner test verifying inward offset and physical containment. Full suite: 178 tests, 2 optional skips, zero failures; 42 presets validated. Build/relaunch checkpoint follows.

Release build succeeded, latest app relaunched; committed/pushed.

## Auto-prepare orientation and automatic support strengthening — 2026-11-02

User's case-board1.obj was stood nearly vertical, and a deliberately sparse support setup was retained. Old method scored 48 orientations using at most ~2048 sampled triangles and low height/shaft-length weights; it then generated supports using the incoming settings unchanged.

Implemented:
- Search a canonical model-relative frame instead of compounding current manual rotation. Preserve mesh IDs, scale and retained deformation. Evaluate six bases with 0/20/30/40/50/60-degree inclinations and two yaws (72 candidates), using exact transformed mesh bounds rather than empty local-box corners.
- Increase geometric surface sample budget to ~65k (all 45,578 triangles of the case included). Stronger penalties for height, long supported distances and broad horizontal faces. Avoid axis-aligned defaults where inclined alternatives fit. For shallow enclosure-like parts, area-weighted dominant surface normal biases balanced ~40-degree inclination instead of standing on an edge. This is a shape heuristic, not cosmetic-surface identification.
- Refine top 12 fitting candidates using 24 actual slicer cross-sections each. Signed segment area measures peak section size, biggest sampled area change and peak-vs-mean variation; no raster threshold or invented physics. Samples can miss thin inter-layer events; not a full peel simulation/island validation.
- Auto-prepare establishes at least Normal support strength; parts with largest span >=80mm establish Heavy strength. Dense/stronger user settings are preserved. Sparse spacing is reduced, tip/pillar sizes increased as needed and bracing enabled. Existing pad/lift/overhang settings otherwise retained. Packing clearance uses strengthened settings. This preset/size rule is conservative rather than mechanically optimized.
- Workspace installs result.supports.settings with the prepared objects and cached supports; properties now reflect actual automatic choices. Original snapshot captured before settings installation so one Undo restores previous plate/settings. No camera command changes. Tooltip describes changed behavior.

Validation: full core suite 179 tests, 2 optional skips, zero failures; 42 material presets. Added case-sized regression requiring inclined (not flat or near-upright) output, stronger supports from spacing10/tipRadius0.05/pillarRadius0.2/bracingfalse, and more contacts than the sparse plan on the identical chosen geometry. Existing determinism, cancellation, shape preservation, group placement and support-lift tests pass. Near-full-plate height fixture narrowed 115 ->114mm to retain clearance with newly strengthened pad envelope.

Read-only optimized benchmark against user's actual Downloads/case-board1.obj: 3.44s; Euler rotation (-42.105,16.529,7.382), approximately45-degree dominant-surface inclination, bounds147.745x73.034x84.314mm before6mm lift; 5,312 support contacts; spacing2.2mm, tip diameter0.6mm, pillar diameter1.4mm, bracing on. User geometry not copied/committed. Script and metrics in /private/tmp/check-auto-case.swift and /private/tmp/resinroom-case-autoprep.log. Dense result intentionally replaces very sparse input, but contact count/marks require user review.

Release build succeeded, app relaunched. diff check passed. No printer/UI automation. Physical print success, suction/resin traps, cosmetic face selection, actual resin/load calibration and globally optimal orientation/support topology are not claimed. Next user check: run Auto-prepare on the case and inspect the inclination/support properties, then Undo to confirm restoration.

## Wacom / middle-button Blender navigation — 2026-11-02

Middle-button viewport gestures: plain orbit, Shift pan, Command OR Control zoom, Option direction-drag snap to axis view. Uses existing relative mouse capture/hide with configurable release button so the pen/mouse gesture ends on middle-up, Escape, focus loss or window close. Existing toolbar-camera drags retain left-button release. Event handling gates keyCode reads to keyboard events. Falls back to regular drag deltas if OS cursor disassociation fails. No tablet-specific SDK; Wacom must send standard middle button (buttonNumber2).

Snap accumulates 12px relative movement before choosing a face, preventing jitter-triggered changes. Computes camera back/right/up from current yaw/pitch, combines the orbit direction with current facing, then picks the strongest axis. One snap per Option gesture (release Option or middle button to rearm). Uses orthographic axis views; camera target/distance unchanged. Modifier priority Shift > Command/Control > Option > orbit; changing modifiers mid-drag switches operation. Existing Option-left navigation retained and Command added alongside Control for its zoom path.

New CameraSnapTests cover front-relative left/right/top/bottom, changed mapping from side/back/top views, jitter and invalid deltas. Full core suite181 tests,2 optional skips,zero failures;42 presets. check-relative-mouse.swift fake-driver lifecycle/click threshold/release/cancel/handoff/failure checks passed. Physical Wacom interaction remains user test; no input injection/UI automation. Final release/relaunch checkpoint follows.

Final Release build succeeded; latest app relaunched and checkpoint committed/pushed for Wacom testing.

## Repeated overlapping duplicates explore all directions — 2026-11-02

Previous fallback independently chose one preferred XY shift and bounced between occupied positions. Replaced with a bounded 2D candidate search covering physical plate limits, both directions on each axis, diagonals, edges and small steps in tight clearances. Scores proximity to the source and nearest same-mesh copy centers; rejects coincident placements in favor of any noncoincident candidate, and penalizes crowding within 2mm. Maintains original Z/rotation/scale, group-relative offsets and original scene. Free-space-first packing remains unchanged. Existing copies now affect fallback position instead of being ignored. Hidden parts excluded. Finite candidate sampling is heuristic, not continuous polygon packing; zero-clearance models may still need exact overlap.

Added 10-repeat case-sized and near-full-plate tests verifying physical containment and distinct copy centers; corner test accepts movement along either inward axis. Final core suite183 tests,2 optional skips,zero failures;42 presets. Release build and diff check passed; relaunched. No UI automation or printer access.

## X-Ray tuning values and blur/grain review — 2026-11-02

User chose defaults density3.5, contrast2.2, exposure0.25. Applied; Release build and diff check passed, relaunched. Debug UI explicitly retained pending decision on effects. No blur/grain implementation changes made.

Reviewed shader: Detector blur (not directional) averages transmission at center weight4 plus four neighbors weight1 each, one physical drawable pixel away, total8. At Retina this is very small; zero-tau pixels discard before blur, so no outside-silhouette spreading. Grain is deterministic pixel-locked hash noise +/-0.006 linear when enabled versus +/-0.0005 dithering when off, only where material has nonzero tau. These are deliberately subtle aesthetic approximations; blur is not a full detector PSF and grain is not physical quantum noise. Recommendation discussed: keep inspection crisp with effects off; remove aesthetic controls once user chooses. Preserve tiny dithering for smooth tonal gradients.

## Retire X-Ray debug panel — 2026-11-02

Removed XRayControls and its Prepare/3D Preview overlays at user's request after reviewing blur/grain. Fixed chosen appearance: density3.5, contrast2.2, exposure0.25; Invert/Detector blur/Grain off. X-Ray sphere button and editable Option-Z toggle remain, along with half-opacity supports/current slice and native-resolution MSAA. Release build and diff check passed; relaunched. No rendering algorithm changes or additional test suite needed for UI removal.

## Clearer Preview issues and visible island locations — 2026-11-02

User screenshot shows whole-plate warning at layer314 while current slider/view is135; current layer correctly has no island warning. Improved diagnostics to distinguish selected/rendered layer and make warning navigation explicit. Whole-plate/file issue rows now say Go to layer N; action commits field editing, enables Show issues, sets exact zero-based layer and rerenders even if already selected. If currently 3D-only, action opens Split (or Slice for file-only data). A loading/current layer label avoids interpreting the old slice as newly selected.

Added Show issues toggle in 2D slice pane, on by default. Exposed raster remains white, unsupported island pixels red; yellow bounding ellipses with minimum18pt size locate even single-pixel islands. Screen-edge warnings mark the plate rectangle yellow. Legend explains red island pixels/yellow location markers; current-layer island count/status accompanies it. Off gives plain black/white (preserving original antialias values). No green raster fill, since overlap connectivity is not a mechanical safety certification. Image+markers share physical plate aspect and front-at-bottom Y mapping. Layer masks/export and 3D section data are not modified by display locators.

Warnings in Preview/model checks now yellow; analysis/decode failures and out-of-volume errors red; confirmed no-issue messages green. Whole-plate summary says layer issues rather than treating analysis errors as warnings. Decode failures clear stale images and show red failure status. No-island status is suppressed for analysis failures. Model edge-connectivity issues remain warnings (not automated print-failure guarantees).

Fixed render handoff: discard completed images/metadata if user selected another layer while that render was running; immediately render latest requested index. Reset diagnostic image/regions/progress on new plate/file so old geometry cannot linger. Maintain separate marked/plain images for cheap overlay toggling.

IslandAnalysis now returns per-region inclusive pixel bounds and pixel count, computed during existing BFS. Updated core tests verify 1-pixel regions and detached region bounds. Final core suite183 tests,2 optional skips,zero failures;42 presets. New Scripts/check-preview-issues.swift compiles actual PrintPreview class with only native field-focus call replaced by inert adapter, then runs automatic plate checks, warning selection, asynchronous rendering and rapid scrub: verifies exact layer/metadata agreement, nonempty locators, red overlay pixels and plain white counterpart. PASS; no window/input automation or screen capture. Existing Swift concurrency weak-capture diagnostic appears in standalone harness, not a failure.

Release build and relaunch checkpoint follow. User's exact saved orientation/layer314 not recreated; highlighted pixels are still adjacent-layer overlap at display resolution. Empty-layer and mesh-edge warnings may have no island region; the UI now explains/highlights their separate conditions. Physical strength, trapped resin and full-resolution validation remain separate.

Final Release build succeeded; app relaunched with issues overlay/navigation and checkpoint committed/pushed.

## Default viewport studio/cavity/antialiasing refinement — 2026-11-02

Implemented requested follow-up to Blender comparison:
- Lit-mesh uniforms now supply camera right/up/back. Key and fill lights are constructed in this basis, giving stable view-relative studio illumination during orbit instead of world-fixed lights. Neutral base material0.38 linear RGB, darker ambient0.11, stronger key/fill separation and broader specular lobes (exponents20/10) improve sidewall/bevel readability. Imported shading normals remain ignored; true geometric facets remain visible.
- Cavity samples expanded from1.5/4pt to1.5/4/12/28pt with weighted local/broad response, stronger concavity and restrained convex highlight. Bounds/depth/model-mask rejection retained so plate/background stay outside cavity. New convex test caught old UNorm blending clamping factor>1, preventing intended edge brightening. Fixed encoding: darkening in source alpha (destination multiplied by source alpha), additive grey lift for convex edges; outside-mask/flat output is neutral. No glow or global outline.
- Standard shaded scene now renders at full drawable size into a reusable private sRGB color texture, then FXAA-style directional contrast filtering resolves to drawable. Low-contrast/flat pixels bypass filtering, native gizmos/UI bypass the pass. Orange selection outline and rendered plate label receive edge smoothing. No temporal accumulation/motion resolution drop. X-Ray retains its existing separate full-resolution4xMSAA path.

Validation: final Release build; expanded check-shader.swift tests selection/gradient, flat geometric faces/source-normal independence, cavity flat-plane neutrality/concave darkening/mask isolation/grayscale, diagonal-edge partial coverage with unchanged flat pixels, lighting invariance under matched camera/object rotation, and convex edge lift. All passed. New reusable Scripts/check-studio-model.swift renders a supplied local model offscreen with actual embedded shaders and extracted Camera; invoked on user's case-board1.obj (45,578 triangles), verified every output pixel grayscale and GPU completion; generated /private/tmp/resinroom-studio-case.png inspected without capture/UI automation. Approx1.26ms GPU at768x576 for base+cavity+AA fixture (excludes actual scene mask pass/native UI, not a full viewport FPS claim). Personal geometry not copied/committed.

Cost: normal view adds one4-byte/pixel scene color texture and one fullscreen AA pass; cavity grows from16 to32 neighborhood samples. No duplicated GPU mesh geometry. Depth-only cavity remains a view-dependent approximation, not ray-traced ambient occlusion; it can emphasize actual tessellation/mesh defects. Full-resolution performance on larger windows remains user feedback. Existing X-Ray/print data/project thumbnails unchanged. Relaunched for user testing; no printer actions.

## Preview island color consistency / remove ovals — 2026-11-02

Removed all yellow island bounding ellipses and their legend. Island pixels remain red; island count, current-layer warning, individual warning links and whole-plate summary now also red when islands are present. Analysis failures remain red; other unhighlighted general warnings remain yellow, with screen-edge warning/rectangle both yellow. Success remains green. Show issues label now has12pt horizontal/8pt vertical internal padding. Warning navigation and plain-mask toggle unchanged. Island region metadata retained for counts/tests, no longer drawn as ovals. Release build, actual Preview render/navigation/pixel check and diff check passed; relaunched. Updated harness wording to describe metadata rather than removed locators.

## Remove painterly cavity bands — 2026-11-02

User disliked concentric/blobby shading on case recess floors after broad cavity expansion. Cause is the full-resolution screen-space cavity pass's discrete12/28pt neighborhoods, not a low-resolution shadow map. Tightened four sample radii to1/2/3.5/5pt with local weights, keeping occlusion/convex response at creases rather than painting broad floor contours. Camera-relative lighting/specular/AA and X-Ray unchanged.

Release build and all check-shader.swift GPU assertions passed, including new stepped-floor regression: a raised wall7+px away must leave flat floor unchanged (old broad samples could reach it). Actual case check-studio-model.swift passed grayscale/render completion; inspected generated /private/tmp/resinroom-studio-case.png and confirmed broad floor bands removed without UI capture. GPU fixture~1.26ms768x576, not full-viewport FPS. Relaunched for user visual confirmation.

## Tighter Focus Selected framing — 2026-11-02

Replaced longest-world-dimension*2.3 camera distance with camera-space bounds fitting using the actual interaction rectangle aspect ratio. Orthographic fit uses projected horizontal/vertical extents; perspective includes each corner's depth and 45-degree FOV. Selection occupies up to82% of viewport span (9% margin per edge), with near-plane clearance; preserves yaw/pitch/projection and targets selection center. Selection bounds include selected model geometry, not whole build plate. No camera behavior changes to import/arrange/Auto-prepare.

Release build and Scripts/check-camera-fit.swift passed. Harness extracts actual Camera without windows/input: landscape/portrait aspects, orthographic/perspective, varied angles, wide/tall/tiny bounds; verifies containment/depth and tight fit plus unchanged orientation. Relaunched latest app for user visual check. No UI automation or printer access.

## Fit two case-board models in Arrange / Auto-prepare — 2026-11-02

Reproduced with two copies of user's actual case-board1.obj, loaded read-only. Auto-prepare previously discarded all but12 score-preferred orientations before its6 packing strategies; kept all72 fitting candidates and added bounded rank alternatives to those strategies. Only the best12 receive24-section refinement; unrefined alternatives get the maximum1.05 refinement penalty so cheaper scoring does not unfairly beat preferred choices. Still geometric heuristics, not exhaustive joint orientation/nesting or mechanical certification.

Arrange now calls new PlateArranger.arrangeWithRotations: first preserve existing orientations using ordinary layout; only if that fails, try shared rigid in-plane and15/30/45/60/75/90-degree X/Y tilts. Prefer least additional tilt, then lowest maximum height. Never resize/overlap; deterministic finite search. Existing translation-only PlateArranger.arrange remains unchanged for Auto-prepare and callers explicitly preserving orientation. App Arrange now reserves actual configured support-pad clearance and lift (previously ignored). Rotation triggers existing support invalidation/regeneration, while camera is unchanged. Supports are not retuned by Arrange; Auto-prepare still strengthens sparse settings.

Validation: bash Scripts/test.sh passed186 tests,2 optional skips,zero failures;42 presets. New regressions: two150x74x20 parts fit after rotation with pad spacing/margins/lift, identity/scale/determinism, already-fitting tilt preserved; Auto-prepare retains compact alternatives for two case-sized parts. Release build succeeded. Compiled /private/tmp/check-two-case.swift against Release ResinroomCore.o and executed without UI: actual45,578-triangle case copies pass containment, separation, size/identity and pad/lift checks. Arrange spacing4:60-degree X tilt, each150.63x50.89x71.02mm; sparse spacing10:60-degree Y +90yaw, each74.27x89.07x137.15mm due larger pads. Auto-prepare: each150.22x41.35x84.11mm before lift,4,146 contacts, actual pad bounds checked. Both Arrange variants plus Auto-prepare~3.0sec total optimized fixture. Personal geometry not committed. Relaunched for user test. No printer commands or UI automation. Finite shelf/search failure still cannot prove no arbitrary nesting exists.

## More legible thin contact edges — 2026-11-02

User requested a clearer approximately1px rim contour where another surface behind it has similar shading. Added a narrow contact term to the existing cavity pass's innermost1-point neighborhood (Retina backing scale applied). Measures positive departure from the local reconstructed tangent plane in world-pixel units; flat slopes stay neutral. Up to20% local attenuation, independent of the broader cavity distance cutoff so small visible depth boundaries remain legible. Uses existing sampled depth/mask, no extra render target/pass or geometry; existing full-resolution FXAA follows it. X-Ray unchanged. This is a thin screen-space approximation, not a geometry wireframe, nor a promise of exact1physical-pixel width at every angle.

Release build and swift Scripts/check-shader.swift passed, including new stepped-depth contact edge visibility assertion (>4display levels darker at adjacent pixel), existing distant-floor neutrality, flat-plane neutrality, mask isolation, ridge lift and AA checks. Actual case check-studio-model.swift passed all-grayscale/45,578triangle render,~1.47ms GPU768x576 fixture (not full app FPS). Inspected generated /private/tmp/resinroom-studio-case.png without screen capture: stronger recess rim, flat floors retained. Relaunched for user comparison; no printer/UI automation.

## Adaptive support research / architecture decision — 2026-11-02

User requested current research and best approach after questioning blanket Heavy on case-board1. Reviewed primary Formlabs support/orientation docs, Prusa SLA island placement docs, Lychee redesigned auto-support release notes and Cao et al.2025 traction-force constrained supports abstract (publisher PDF403; author-posted abstract available). Sources linked and scope/limits recorded in SUPPORTS_RESEARCH.md. Chosen approach: native layer/component ancestry + essential minima, stabilization, overhang coverage and later growth/load-path reinforcement, with variable per-contact geometry, collision-checked pillars/trusses first and branching afterward. Height taper and object span alone are inadequate. No universal-best or P1 physical validation claim.

Audited current generator: uniform radii consumed by mesh/discs/volume; triangulation-dependent face-centroid sampling; coplanar minima over-seeding risk; no growth/ancestry analysis; Preview connectivity separate from generation. Detailed4 implementation checkpoints, consistency tests, streaming/coarse-to-fine/native-resolution validation, cache/latency expectations and resin calibration plan in research document. Updated PLAN section6 to supersede stale Prusa engine embedding instruction (native own-engine decision remains). Current algorithm,80mm Heavy threshold and app behavior unchanged: this checkpoint completes research/design, not adaptive implementation. Documentation only, diff check; no build/relaunch, printer actions or UI automation needed. Next concrete task: per-contact/segment dimensions and algorithm-versioned recipe consistency before island planner and automatic policy replacement.

## Adaptive support implementation in progress — 2026-11-03

Native AdaptiveV1 recipe and per-contact tip/stem sizes/roles are implemented locally; legacy saved settings decode Uniform. Shared piecewise sections drive preview mesh, analytic discs and volume (also fixes old short internal double-cone inconsistency). Conservative max stem/pad envelopes wired into packing/groups/duplicate/Arrange. New streaming0.5mm XY layer-component ancestry at selected layer height, growth/area heuristics, flat-minimum clustering, physical XY sampling and local role sizing; new independent combined-layer validation with0.05mm ROI refinement and one bounded repair pass. Tapered contact zones intentionally engage model; shaft/shoulder winding probes check clearance. No calibrated force solver/native-resolution global guarantee/branch trees or protected-face painting implemented.

Current validation:12 adaptive tests pass optimized (profiles/volume/export equivalence, legacy/adaptive JSON, asymmetric retriangulation, upper-island/internal anchor, growth reinforcement, mixed geometry closure, XY cache, cancellation/budgets, tiny flat starts, independent combined validation). Earlier full optimized suite196 tests/2skips/zero failures; two more tests added since, final full run still needed. Unoptimized full suite stopped after~5min inside case-sized geometry; use `swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release"` with existing import helper, matching shipped Release optimization. Latest app build succeeds but has NOT been relaunched/committed.

Actual case direct chosen orientation (rounded Euler -42.105,16.529,7.382) plans in~5.5sec,4,711 contacts (54 anchors,459 stabilization,511 reinforcement,3,687 overhang), zero unresolved starts at declared resolution after2 repairs; most tips smaller than anchors. End-to-end Auto-prepare chooses a slightly different exact layout that still reported unroutable starts; investigating before shipping. Opt-in temporary RESINROOM_SUPPORT_TRACE in AutoPreparer prints exact layout and diagnostics; remove after debugging. Fixtures/scripts/logs under /private/tmp/check-adaptive-*.swift and /private/tmp/resinroom-adaptive-*.log. Next: fix end-to-end layout/support selection, verify actual one/two-case plus full tests, update research status, relaunch, commit/push. Working tree intentionally uncommitted; no personal models copied into repo.

## AdaptiveV1 shipped checkpoint — 2026-11-03

Completes the first working adaptive implementation described above; supersedes the interim unresolved end-to-end state. Auto-prepare now enables AdaptiveV1 with Normal baselines (preserves stronger supplied numeric values) instead of using the80mm→Heavy switch. Light/Normal/Heavy remain uniform; missing algorithm key decodes Uniform, new Adaptive preset explicitly enables local sizing, and algorithm identity participates in caches/saved JSON. UI shows anchors, stabilization/reinforcement, total, actual tip range and estimated volume. Numeric fields are baseline values. No camera/import behavior changes.

New native files: AdaptiveSupportAnalysis.swift streams region labels and compact ancestry/growth summaries at actual layer height and0.5mm XY pitch, bounded to20k layers/1m grid pixels/1m region events/2m ancestry links. AdaptiveSupportPlanner.swift merges coplanar minima using full edge endpoints, uses geometric patch bounds rather than vertex-density averages, samples downward surfaces on physical grids, assigns anchors/stabilization/reinforcement/overhang roles and individual dimensions, limits tiny flat-start tips, embeds contacts within local thickness bounds, checks sampled shaft/shoulder clearance using nonzero winding, builds rafts/braces and retains object group ownership. Intended cone contact zones intersect their target surfaces; surface-normal heads/continuous swept collision are not claimed. PointGrid rejects invalid routes before reserving coverage. Legacy source utility remains for uniform recipes.

Shared Pillar.sections defines variable-radius mesh rings, analytic slice discs and frustum-volume integration, including short two-tip internal supports. This corrects the old short-support preview/cross-section discrepancy. Closed caps are retained for X-Ray. Maximum adaptive stem/pad radius is used in packing, grouping, Arrange and duplicate clearance, avoiding undersized envelopes. Cache reuse on XY shifts remains intact.

AdaptiveSupportValidation.swift independently re-slices the combined model/pillars, refines suspected coarse aliases in0.05mm ROIs, attempts one bounded batch of actual surface-snapped anchor repairs, then verifies again; unresolved diagnostics carry locations/count. No “passed” status is inferred from truncating work budgets. These are declared-resolution geometric checks, NOT whole-plate native-pixel or mechanical certification. Native raster export continues through the existing slicer; full-resolution global preparation validation remains later work.

Auto-prepare keeps72 orientations and compact alternatives. It now evaluates up to8 distinct score-ranked fitting layouts, rejects plans with unresolved starts, and compares up to3 valid plans using orientation quality plus estimated support volume normalized by a source-local signed-volume proxy. This is a bounded heuristic, not a force solver/global optimum. Actual two-case fixture's first fitting layout had unrouteable starts, so choosing a validated alternative was essential; errors are not suppressed. Temporary trace instrumentation removed.

Final validation: `export RESINROOM_IMPORT_HELPER="$(bash Scripts/build-import-helper.sh)"; swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release"` passed198 tests,2 optional skips,zero failures,42 presets (~43.7sec test execution).12 new AdaptiveSupportTests cover legacy/new recipe JSON, shared profile mesh/slices/volume, asymmetric retriangulation, tiny-start sizing, upper island/internal supports, growth reinforcement, real combined-layer failure detection, mixed-size closed/wound primitives, export pixel equality, XY cache invalidation/reuse, determinism and cancellation/budgets. AutoPreparerTests now assert Adaptive baseline/local variation instead of blanket Heavy. An earlier full run omitted the native import-helper env and had6 import-fixture failures; rerun with proper helper is the passing result. Debug full run was stopped after5min of unoptimized geometry work; Release tests match the shipped optimizer.

`swift Scripts/check-adaptive-model.swift /Users/robbietilton/Downloads/case-board1.obj` passed actual45,578triangle source with1 and2 copies: identity/scale, model/pad/contact build bounds, mixed roles, no unresolved starts at declared resolution, and valid preview mesh. Final fixture:1 copy~13.0sec,4,043 contacts (60 anchors/494 stabilization/338 reinforcement/3,151 ordinary),~65.55ml approximate support volume,550,934 preview triangles,~8ms mesh construction;2 copies~28.1sec,2,324 contacts (18/308/546/1,452),~22.76ml,290,820 preview triangles,~6ms mesh construction. Ordinary tips0.30mm diameter, stabilization0.40mm, anchors/reinforcement mostly0.60mm with smaller starts clamped to their footprint. Numbers are model/orientation/recipe-dependent, not safety/optimality claims. Reusable harness accepts an external model path; no personal geometry committed.

Final Release build succeeded; relaunch/commit/push checkpoint follows. No UI automation, screen capture, printer commands or physical prints. Research/PLAN/README updated to distinguish this working baseline from pending calibrated mechanics, full native-resolution preparation validation, surface-normal/branched routing and persistent protected-face/manual-contact constraints. Next user check: rerun Auto-prepare on case-board1 (and two copies), inspect contact variation/support count and Preview diagnostics, then save/reopen to retain Adaptive mode. Next engineering work: calibration coupons/comparative P1 prints and native-resolution streaming validation before claiming print-ready mechanical confidence.

Latest validated Release app relaunched successfully for user testing. Adaptive checkpoint committed and pushed to main.

## Temporary standard-material shader tuning — 2026-11-03

User sees fake bevel on a geometrically sharp cube and wants live parameters, retaining the dark overlapping-circle contour. Added expandable Material tuning panel at top-left of Prepare viewport and beneath view-mode icons in3D Preview, hidden in X-Ray. Controls: Cavity darkness(.62), Edge highlight(.19), Cavity radius scale(1), Contact line strength(.20), Line width in points(1), Specular multiplier(1). Previous restores those pre-tuning defaults. Edges only zeros cavity darkness AND convex highlighting, retaining independently chosen contour/width and studio lighting/specular. Copy explicitly copies all6values for user to paste into chat. Sliders cover common ranges, numeric inputs allow0...100, update live, restore invalid text on blur and never grab focus initially. View-only settings persist in UserDefaults studioShadingTuning and do not dirty projects/recompute supports/change print data.

Separated contour from cavity sampling into its own8-direction neighborhood. Setting cavity radius0 no longer disables the overlap line; positive local tangent-plane departure still supplies the dark contact contour. Convex enhancement remains independently adjustable, avoiding artificial bevel illumination when set0. Existing Uniforms layout reused: cavity color xyzw stores darkness/highlight/line/width; options.z radius scale; lit gridColor.w specular multiplier. Base/cavity/AA GPU backend and camera/geometry retained, X-Ray unchanged. Default appearance preserves prior values until the user tunes or clicks Edges only. Adds8depth/mask samples to cavity pass for independent contour control.

Release build and swift Scripts/check-shader.swift passed, including new actual GPU checks that zero cavity/highlight/radius adds no bright convex bevel, the contact contour remains visible with cavity disabled, and all-off preserves base pixels. Existing flat planes, hard normals, cavity bounds, floor halos, ridge/default enhancement and AA checks also pass. Updated actual-model harness uniform parameters and verified check-studio-model.swift on case-board1.obj: all-grayscale45,578triangle render completed (~1.5ms GPU at768x576 fixture, not full viewport FPS). No UI automation/screen capture or printer access. Relaunched latest build for user tuning. Next: user can start with Edges only, tune Contact line/Line width and paste copied values; retire temporary panel once defaults chosen.

## User density / apparent unsupported-overhang audit — 2026-11-03

User screenshots question dense single-case Adaptive supports and an apparently unsupported lip in two-case layout. Read-only investigation; no generator/app settings changed. Reproduced exact current Auto-prepare outputs using /private/tmp/audit-adaptive-case.swift linked against Release core and external case-board1.obj. Single:4,043 contacts,2,317 internal/on-part,6,687 braces,~65.55ml; roles60 anchor/494 stabilization/338 reinforcement/3,151 ordinary. Pose37.921604,13.811319,4.7654133 Euler. Two:2,324 contacts total,1,242 internal,3,396 braces,~22.76ml; roles18/308/546/1,452; both poses-71.32794,7.2976017,1.2013212. Thus images match the actual generator, not a render duplication/flicker.

Additional diagnostic sampled downward triangle centroids and nearest contact distances, weighted by triangle area. Restricting normals to low-angle/downward surfaces (within45deg horizontal), approximately562mm2 of24,126mm2 single-case area and1,289mm2 of10,616mm2 two-case area lie farther than2.8125mm from a tip; largest sampled gaps~4.03/~4.82mm. This is a Euclidean/centroid coverage heuristic, not geodesic coverage, exact unsupported span, load/strength proof or a localization of the screenshot's lip. No claim those areas definitively fail. No printer operations/UI capture.

Code audit confirms remaining limitation: adaptive roles/radii and early growth are implemented, but general downward-face filling remains broad; no proper redundant-contact optimization. Candidate route/clearance rejection has no independent surface-span coverage diagnostic. The combined validator checks layer component overlap, so it can accept a connected region even when it has a long weak overhang/bridge. Dense attachments elsewhere cannot certify the missing region. Primary Formlabs support/orientation docs rechecked: surface inclination and supported spans matter; material-specific self-supporting behavior cannot be inferred from screenshot or no-island result.

Next concrete engineering task: explicit surface/unsupported-growth reach coverage constraints (including rejected/unreachable contacts), located diagnostics, then pruning redundant ordinary contacts while preserving essential anchors/stabilization/coverage and validating combined layers. Do not simply decrease a global preset or claim zero-island means print-ready. Need bounded geometric regression fixtures for connected-but-undersupported lips/roofs and real case comparison, then physical calibration. User response should candidly describe current single-case as over-conservative and two-case as unverified, distinguish tall inclined walls from truly unsupported lips, and avoid certifying either print from its screenshot.

## Build plate underside transparency — 2026-11-03

Plate is now 75% transparent (25% opacity) when the camera eye is below the actual lowered plate plane; its top appearance remains opaque. Grid, outline, FRONT label and plate axes fade together. Normal rendering draws the underside after models/cavity with read-only lessEqual depth, preserving foreground occlusion and selection outlines. X-Ray also overlays the faded plate after its radiograph. No mesh, supports or slicing changes.

Release build succeeded. Offscreen check-shader.swift passed, including new GPU pixel checks for neutral opaque top, visible geometry behind the translucent underside, and occlusion by geometry in front. check-camera-fit.swift passed including below/above/lowered-plane camera opacity checks. No UI automation or printer interaction. Relaunching the built app for user visual testing.

## User-chosen standard shading defaults / darker supports — 2026-11-03

Set StudioShadingSettings defaults to cavity darkness0, edge highlight0, cavity radius0, contact line0.5, line width1.2pt (final user correction), specular2. Existing saved tuning remains respected; renamed Previous button to Defaults so it accurately restores the chosen values. Temporary tuning controls remain available. Discussed roughness/highlight width and key/fill lighting balance as possible next tuning controls; not implemented yet. Support material RGB multiplier reduced from0.55 to0.45 of the neutral model color for a slightly darker appearance, preserving object-related shading. Print geometry and X-Ray unchanged.

Release build and swift Scripts/check-shader.swift passed, including independent contact-contour/no false bevel checks and underside plate transparency checks. Relaunching latest app for manual assessment. No UI automation or printer operations.

## Adaptive surface coverage / contact optimization — 2026-11-03

Implemented the next geometry checkpoint requested by user. New AdaptiveSurfaceCoverage.swift builds a bounded normal-compatible graph on downward-face samples (dominant-plane physical sampling, pitch min0.75mm/spacing*0.375). Quantized shared vertices distinguish connected downward patches and support unwelded meshes/split edges. Graph path distance and patch identity prevent automatic coverage across holes or adjacent independent sheets. Surface reach retains the spacing/slope heuristic: this is not a calibrated unsupported-span or mechanical-load bound. Narrow features, graph resolution, non-manifold intersections and topology at coincident vertices remain limitations.

Planner now selects contacts with lazy greedy set cover (largest number of currently uncovered witnesses), attempts bounded alternative same-surface landings beside obstructions, then removes ordinary contacts only when every influenced witness retains coverage. Essential anchors, stabilization and reinforcement are protected from pruning. Contact geometry/clearance tests and shared slice/mesh profiles retained. Rebuilds contact lookup after pruning; existing independent combined-layer validation and bounded anchor repair still run afterward. No change to legacy Uniform settings/presets. Sampler work20m candidate cells/1m samples, adjacency16m links, candidate influence24m links, contact influence24m combined links, alternative landing20k attempts, plus cancellation and existing layer budgets.

Plan diagnostics now retain unresolved surface-region count and source-world representative points, plus removed-contact count; aggregation across independent groups preserved. Prepare shows incomplete coverage warning in yellow. Preview adds Support coverage section, named status and layer/X/Y links for first12 representative gaps/starts. These links scrub the layer; they are not new island masks/ovals or an automatic mechanical diagnosis. Auto-prepare continues rejecting unresolved layer starts, prefers complete surface coverage, searches up to8layouts when incomplete, and otherwise returns the best explicitly flagged layout for manual review. This fallback is deliberate: straight-shaft routing still cannot solve all regions; do not call it print-ready. Rejected a first row-fill version after real-model comparison showed insufficient density improvement; final contact choice uses set cover.

Validation: bash Scripts/build.sh succeeded (native Release). Full helper-enabled swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release" passed203tests,2optional skips,0failures,42installed material presets; ~77.5s in this run. New tests cover a connected roof that passes layer-connectivity without supports but still gets geometric surface coverage, graph reach around an opening, separate nearby parallel sheets, pruning with every witness/anchor retained, located unresolved routing and cancellation. Existing deterministic/retessellation, tiny anchor, internal support, profiles/slicing/export and Auto-prepare tests passed.

Actual external case-board1.obj (not committed): Scripts/check-adaptive-model.swift passed for1&2parts, identity/scale/bounds, generated mesh, zero unresolved layer starts. Single final result2922contacts (35anchor/212stabilization/284reinforcement/2391ordinary),65.60ml estimated support volume,40surface-gap regions,65contacts removed in final pruning;735028preview triangles (~12ms mesh generation). Two final result2652contacts (18/158/396/2080),22.50ml,178surface-gap regions,85pruned;347332preview triangles (~10ms mesh generation). Single previously4043contacts/65.55ml; two previously2324/22.76ml. These compare Auto-prepare search outputs, not identical fixed poses: single contacts reduced~28%, two increased~14% with new coverage requirements; material use essentially unchanged. Wall times29.5s/58.8s while full test suite also ran, not clean UI benchmarks. Cases still have explicitly reported unroutable sampled regions; zero island starts is not certification. No physical prints or printer commands/UI automation.

Next: manually inspect the located case gaps, separate genuine unreachable lips from sampled/non-manifold artifacts, add normal-oriented/offset/branched contact routing with collision regression fixtures, and calibrate support reach/tip/load behavior on the P1 with chosen resin. Further reducing counts globally or suppressing coverage warnings would hide these limitations. Build is ready for relaunch and user testing; preserve current shading defaults and camera behavior.

## Material highlight width and fill light — 2026-11-03

Material tuning now offers Highlight width (0.5–3) and Fill light (0–2) in Prepare and solid 3D Preview. Both default to 1, matching the existing appearance and preserving older saved tuning values. Width changes the specular falloff and fill scales the secondary diffuse light. Defaults and Copy include both controls.

Release build and `swift Scripts/check-shader.swift` passed. A temporary variant of the shader check also verified rendered pixel responses to both controls and that highlight width has no effect when specular is zero. Next is visual comparison on the user's models.

## Final studio material — 2026-11-03

Applied the user's final renderer values. Cavity darkness, edge highlight and cavity radius are zero. Contact line is 0.5 at 1.2 pt. Specular is 2.0, highlight width is 1.8 and fill light is 1.0. Removed the tuning overlays from Prepare and Preview and removed their preference bindings so the final material applies to existing installations. Release build and `swift Scripts/check-shader.swift` passed.

## Light / Dark appearance — 2026-11-03

Added View → Appearance picker with Dark and Light. Dark is the fallback for missing/invalid preferences. AppearanceSettings persists the selected mode under appearanceMode and applies AppKit appearance for native controls, menus and sheets. Main and Settings windows follow the chosen SwiftUI color scheme. Shared dynamic neutral surfaces and text cover panels, inputs/dropdowns, buttons, printer selector, object eyes and transform helpers. Selected controls retain white labels on the orange accent.

Light viewport uses grayscale display-space values top96%, bottom84%, plate78%, grid59%, outline42%. Camera buttons and neutral transform rings adapt for contrast. MetalViewport explicitly observes colorScheme and redraws when it changes. Light mode uses the existing inverted X-Ray path for dark density against its light viewport. Binary slice and camera image areas retain dark local schemes so overlaid labels remain readable against black image backgrounds.

Release build succeeded. Existing offscreen check-shader.swift passed. Temporary headless appearance check extracted the actual appearance settings/theme and viewport palette implementations, verifying Dark fallback, remembered Light/Dark selections, native text contrast, neutral/ordered Light viewport values and original Dark plate value. No computer use or screen capture. Next manual check is switching View → Appearance while viewing Prepare, Preview, Monitor and Settings. Relaunching the verified build for user testing.

## Preview issue navigation simplification — 2026-11-03

Removed the Show issues toggle and complete top-right status/legend/layer text overlay from the slice canvas. Issue coloring is always present in the slice and 3D section image. Retained actual screen-edge warning geometry. Removed unused toggle state and secondary binary-image generation.

Current-layer, whole-plate, opened-print-file and support-coverage issue entries now use a shared full-width button row with 10pt padding, quiet input-surface fill, hover/pressed feedback, severity icon, layer/location subtitle and trailing chevron. Entire row including padding/issue text activates the existing layer navigation. Model checks similarly make the whole model entry clickable with hover feedback to select it and expand mesh details. Success summaries remain informational.

Release build passed. No UI automation. Relaunching for manual validation of row hover/clicks and clean slice canvas in both appearances.

## Support toggle accent match — 2026-11-03

All three Supports switches now use AccentSwitchStyle with an enabled on-track filled directly by AppTheme.accent, matching the active main tab in Light and Dark appearances. A white thumb, disabled opacity and brief state animation are provided. Native switch accessibility representation preserves toggle labeling/state/actions. This avoids the native switch tint's appearance-dependent color adjustment. Release build succeeded. Relaunching for manual color comparison.

## Light ghost ink correction — 2026-11-03

Removed appearance-based X-Ray signal inversion. Both appearances now use the same attenuation/contrast/exposure signal and alpha. The display pass uses premultiplied black ink in Light mode and white ink in Dark mode. Model and 50%-opacity support passes both receive the chosen ink color. Independent experimental invert support remains in the GPU API, with application inversion disabled.

Release build and Scripts/check-xray.swift passed. Added GPU checks for equal black/white attenuation and per-pixel alpha, zero RGB for black ink, premultiplied white RGB, half-opacity black supports and stronger overlap response. Existing nested/overlapping geometry, clipping, open mesh, orientation and assembly checks passed. Relaunching for user visual comparison.


## UI/UX review implementation (excluding #6) — 2026-11-04

Starting checkpoint 21db29c32c2f093260e13acb4f671588c84f914d was clean and verified equal to origin/main before work. Implemented review items 1–5 and 7. Item 6 is explicitly deferred: main header actions remain Import model / Send to printer / Camera.

Auto-prepare now presents a revision-bound summary of reoriented parts, support contacts and review locations, with Review issues, Undo and dismissal. Undo restores the previous plate and support settings as one operation. Edits invalidate the summary. Arrange now preserves print tilt and searches current placement plus five bounded world-Z quarter-turn patterns; it cannot silently tilt models. Quiet feedback distinguishes Arranged from Already arranged. Detached arrangement results are rejected if the plate changes meanwhile. Camera behavior remains unchanged.

Preview now has one Issues section grouped by Plate, Models, Support coverage and Layers. Full-width hoverable issue rows select the model or jump to the affected layer. Passed checks start collapsed; scope and estimate explanations use disclosures. All affected layer indices are retained for red/amber slider markers and previous/next issue navigation, including beyond the first 200 displayed layer descriptions. Clicking a located issue briefly shows a small crosshair on a real affected pixel; hollow islands use an occupied representative pixel rather than an empty bounding-box center. Support rows show up to 100 representative locations. Mesh edge reports currently have counts, so their rows focus the model rather than pretending to locate specific edges. Light mode warnings use darker amber; unsupported islands remain red in both text and image.

Prepare settings explicitly apply to all visible objects. Docked properties sidebars share persisted 240–360 pt width between Prepare, Preview and Monitor; Objects has its own 180–300 pt width. Sidebars can collapse, resize by dragging their divider, or resize through accessibility actions. Prepare action labels fall back to icons when narrow. Preview mode buttons now use consistent hover feedback. No new rendering framework, printer commands or changes to shader defaults.

Validation: native Release build passed. Helper-enabled `swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release"` passed 205 tests with 2 optional skips and zero failures; 42 installed material presets validated. Arranger regression checks cover Z-only fitting and rejection when tilt would be required. Island-location regression checks a hollow ring. Temporary isolated headless app entry-point checks passed Auto-prepare summary/Undo, unchanged camera, Arrange no-op and stale-result rejection, layer navigation/latest-render behavior and reset on source change. `swift Scripts/check-camera-fit.swift` passed across aspect ratios, projection types, angles and sizes. `git diff --check` passed. No UI automation or screen capture. These checks do not certify physical support strength or print success.

Next manual check: review summary/Undo after Auto-prepare, drag/collapse the docked sidebars, and click/navigate Preview issues in both appearances. Continue support-routing and physical resin calibration work from the previous handoff separately; incomplete coverage remains visible.


## Per-object support scope — 2026-11-04

Added Supports scope dropdown: Plate default / Selected objects. The header toggle, presets and numeric/boolean parameters edit the chosen scope. Selected edits create complete stored object overrides; Use plate default clears selected overrides. Multi-selection flags mixed values, changes only the edited parameter per object and preserves other recipe values. Aggregate stats explicitly say Plate total. Empty selection disables object editing. Fields commit before scope/selection changes. Plate controls remain the defaults for new/inheriting objects, not a master switch that suppresses explicit enabled overrides.

SceneObject now stores optional ObjectSupports(enabled/settings). Duplication, existing history, save/load and recovery preserve it. Projects containing overrides write format version 3, with readers accepting 1/2/3; projects without overrides keep version 2. This prevents older builds silently ignoring the new print settings. Invalid override settings are rejected on load/save and invalid transient lift input cannot create nonfinite viewport transforms.

SupportScene resolves per-object settings, independent physical lift and a shared display origin. Preview, PP1 export, prepared-model rendering, picking/box selection, transform gestures, model focus and saved thumbnail geometry use that positioning. Unsupported objects stay on the actual plate beside supported objects at different lifts. The slicer has an internal source-origin offset while its public initializer still rejects below-plate geometry. Removed the old implicit z>0 section clamp so lower objects in a mixed-height plate are not lost.

Support preview requests partition effective recipes before spatial grouping. Distant unaffected cached groups retain mesh identity after another object's edits. Mixed plans retain child settings for sections, rafts, mesh generation and volume instead of reinterpreting every pillar through one profile. Nearby models belonging to other recipes or with supports disabled are collision blockers. Sampled shaft/tip and brace intersections reject planning/output rather than knowingly routing through them; checks have cancellation and a 4m-point per-request work bound. This is conservative validation, not a new rerouting algorithm or physical certification. Differently configured rafts are separate solids unioned by slicing; automatic branching/advanced cross-recipe routing remains future work.

Arrange/duplicate clearance now uses the largest active effective recipe. Auto-prepare remains explicitly whole-plate: it replaces visible object overrides with its new adaptive default recipe, and Undo restores previous overrides. Updated its hover description and README to state that behavior. Header CTAs from deferred UI item #6 remain unchanged.

Validation: final native Release `bash Scripts/build.sh` succeeded. Helper-enabled `swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release"` passed 214 tests, 2 optional skips, zero failures (~79s); 42 installed material presets validated. Nine new ObjectSupportsTests cover legacy/new project round trips, override-preserving duplication, invalid settings/input, mixed lift and disabled-object plate contact, explicit-on with plate default off, per-profile sections/volume/mesh, unaffected cache identity, cross-recipe blockers and actual PP1 export. The export test independently positions physical geometry and compares every decoded output layer, and rejects floating unsupported parts. Initial mixed-height regression exposed the slicer's old below-zero/source clamp; fixed and reran the full suite.

Temporary isolated headless app checks using actual App sources passed scoped/mixed edits, preservation of unedited parameters, on/off and inheritance, Undo/Redo, displayed-to-saved gesture conversion, explicit-on/default-off preview and project persistence. No windows, screenshots, UI automation or printer commands used. `git diff --check` passed. Reopening the verified build for manual testing.

Next manual check: select one object, choose Selected objects, try its preset/lift/toggle, then switch selection and confirm independent values. Test Use plate default, duplicate and save/reopen. Review mixed scenes in Preview. Physical calibration and improved blocker-aware routing remain separate tasks.


## Layer-grouped Preview findings and optional location Xs — 2026-11-04

Consolidated all support-coverage and slice findings for the same layer into one stable `layer-N` issue row. Its title is the one-based layer number; detail summarizes finding types with repeated counts, without a separate row for each XY location. Layer severity is the strongest contained finding. Model/plate-level issues remain separate because they have no layer location. Issue navigation and slider marks use those same grouped layer identities, including layers beyond the bounded detailed scan-message list. Layer rows use LazyVStack. Removed the first-100 support-location display cutoff; grouping retains all reported locations.

The 2D slice pane now draws small yellow diagonal Xs at reported locations, with a thin black backing for contrast over exposed white pixels. The original Y-flipped slice orientation/aspect fit is preserved. Removed the old single transient crosshair and timeout. An icon-only neutral eye/eye-slash button sits at bottom center of the 2D pane, only on affected layers. It toggles location markers, keeps the choice while scrubbing, and adds no visible text/legend/tooltips. Existing red island raster coloring remains unchanged. No invented coordinates are added for locationless issues such as empty layers. Marker locations are sampled support-gap representatives or occupied island-region pixels, not exact mechanical-failure coordinates.

Current-layer rendering now retains representative positions for every detected island, rather than only the largest. Markers render only when the displayed raster matches the requested layer; clean layers, failed renders and source changes clear current island data. Duplicate/invalid/out-of-detector coordinates are filtered. Core LayerIssueGroup handles grouping, counts, stable IDs, severity and location preservation independently of SwiftUI.

Validation: native Release `bash Scripts/build.sh` passed. `swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release" --filter 'LayerIssueGroupTests|SliceAnalysisTests'` passed 10 tests, zero failures. New regression cases cover 120 same-layer support locations plus an island, separate layer order, stable IDs, mixed severity, duplicate/invalid locations and locationless warnings. Temporary isolated headless actual-App checks passed two separate islands on one layer, all current island locations retained, clearing on clean-layer scrub/source change, plus the prior per-object support entry-point checks. `git diff --check` passed. No computer use, screenshots, printer commands or rendering-framework changes. Reopening the verified build for manual inspection of layer rows and the bottom-center eye toggle.

Next: manually inspect the user's many-gap layer, toggle X visibility, and verify adjacent-layer navigation. Grouping changes presentation only; support/island analysis limitations and physical validation requirements remain as previously documented.


## Subtle, stable sidebar resize dividers — 2026-11-04

Shared SidebarResizeHandle retains its existing 5pt hit target and constant 1pt visible line. Hover/drag uses neutral 88%-white instead of orange; no line-weight change. GestureState latches the pressed state from mouse-down through release/cancellation, so hover exits/reentries cannot drop the highlight or resize cursor during a drag. Cursor ownership is balanced on highlight exit and view disappearance.

Replaced the old divider-local cumulative translation with an immutable initial width/pointer snapshot and absolute window/global pointer coordinates. Resizing the panel therefore cannot feed the divider's own movement back into the next pointer delta. Widths clamp to the existing ranges and snap to the display pixel grid; identical rounded widths do not rewrite AppStorage. Width writes disable animations. The shared fix covers Prepare properties, Objects, Preview details and Monitor printer details. Accessibility resizing remains available.

Validation: native Release `bash Scripts/build.sh` passed. New `swift Scripts/check-sidebar-resize.swift` extracts and exercises the actual SidebarResizeDrag model without opening windows or injecting input. Passed stationary-pointer repeat stability, both divider directions, min/max bounds and reversal, 1x/2x pixel alignment and an out-of-range saved preference. `git diff --check` passed. No computer use or screenshot capture. Reopening the verified build for the user's manual drag check.

Next manual check: hover/drag both left and right dividers, including moving outside the handle/window and returning before release. Confirm constant line weight, held neutral highlight and stable right-aligned controls.


## Contextual collapsed-sidebar rails — 2026-11-04

Removed open-sidebar collapse buttons from the Prepare toolbar, Objects heading, Preview mode controls and Monitor Camera heading. Each collapsed sidebar instead reserves a docked 32pt full-height rail on its own edge, with a small reopen icon at the top. The icon has no persistent button background, just the shared quiet hover/press treatment. Expanded panels have no collapse icon. This covers Prepare settings, Objects, Preview details and Monitor printer details. Prepare viewport content insets include the rails so they do not cover viewport interactions/camera controls. The existing shared Prepare/Preview visibility and width preferences are retained.

The stable global-coordinate resize model now detects deliberate inward overshoot: proposed width below minimum minus48pt. On mouse release past that threshold it restores the width from the start of the drag and collapses the sidebar. Clicking the rail restores that remembered width. Crossing back over the threshold before releasing cancels collapse intent. Collapse waits until release to preserve gesture ownership and avoid destroying the dragged divider mid-gesture. Accessibility exposes a named Collapse sidebar action and labeled reopen buttons. Existing one-point neutral divider and pressed highlight/cursor latching remain.

Validation: `bash Scripts/build.sh` passed (native Release). `swift Scripts/check-sidebar-resize.swift` passed existing stable-coordinate/direction/bounds/pixel tests plus collapse thresholds for left and right panels, reversal before release and restored width. `git diff --check` passed. No UI automation, screen capture or printer commands. Reopening for manual evaluation of the interaction/design trial.

Next manual check: drag each open sidebar inward to its minimum, continue about48pt and release. Confirm its rail appears in place, the rail icon reopens at its previous width, and Monitor no longer has competing sidebar/camera icons.


## Hide no-op Move zeroing icon — 2026-11-04

QuickTransformPanel no longer treats a raw nonzero translation as proof that Move can be reset. Imported mesh origins, tilt compensation and the current support placement can require nonzero transform numbers even when the geometry is already centered and at its intended base height. Shared TransformReset.canApply compares the actual Move-reset outcome against current positions with a0.0001mm tolerance. Already-centered selections, including multi-part groups, hide the icon. The action uses the same guard to avoid no-op undo entries/support work. Rotate/Scale retain their existing angle/imported-scale baseline checks. Numeric values and the support lift setup are unchanged.

Validation: native Release `bash Scripts/build.sh` passed. `swift test -c release --scratch-path "$TMPDIR/Resinroom-tests-release" --filter TransformResetTests` passed7tests, zero failures. New cases cover imported geometry offset by235.49mm/-13.26mm with compensating nonzero transforms and on/off/different-lift support overrides, centered tilted geometry, centered multi-object placement, genuine offsets, floating residue, hidden/unselected objects. Existing rotation/scale/reset placement checks passed. `git diff --check` passed. No computer use or printer commands. Reopening the verified build for manual confirmation on the user's case.

Next: confirm Move zeroing icon disappears after centering the imported case, reappears after a real move, and disappears after resetting again.


## Larger Monitor print controls — 2026-11-04

Pause/Resume and Stop now have matching minimum112×44pt targets,14pt semibold icon/text labels,20pt horizontal padding and12pt corners with the shared neutral control background/hover style. Kept existing enablement, pending-control handling, stop confirmation and pinned progress placement. Styling only; no printer operations performed. Native Release `bash Scripts/build.sh` and `git diff --check` passed. Reopening for manual size comparison.


## Contextual Arrange toolbar icon — 2026-11-04

Arrange is now icon-only directly after Drop each selected part to plate. It appears only when more than one visible object is selected. Removed the labeled Arrange control from the far-right actions; Auto-prepare remains there with its narrow-width icon fallback. Existing plate-wide Arrange behavior is unchanged, and its tooltip explicitly says all visible parts. Label retains accessibility name. Native Release `bash Scripts/build.sh` and `git diff --check` passed. Reopening for manual toolbar confirmation; no UI automation or printer actions.


## Denser Light ghost and brighter warnings — 2026-11-04

Light-mode ghost density is now10.5 (3× Dark's unchanged3.5). Workspace resolves density from the active appearance at render time, so model/support passes use the higher Light value. Preserved black ink in Light, white ink in Dark, contrast2.2/exposure0.25 and50% support opacity. Replaced Light's dark amber warning override with native bright system yellow; Dark retains system yellow. No debug controls added.

Native Release `bash Scripts/build.sh`, `swift Scripts/check-xray.swift` and `git diff --check` passed. GPU checks cover attenuation/overlap, black/white ink alpha, half-opacity supports, clipping and camera stability. Reopening for the user's visual comparison; no UI automation or printer commands. Next: compare Light ghost opacity and bright warning labels on the same case model.


## Passed-check alignment — 2026-11-04

Expanded Passed checks content now fills the available panel width with explicit leading alignment. Its short green success labels no longer sit in a narrow centered content stack. Disclosure behavior and check results unchanged. Native Release `bash Scripts/build.sh` and `git diff --check` passed. Reopening for manual alignment check. Support-scope simplification discussed in chat remains a proposal, not implemented by this styling fix.


## Image-anchored Show/Hide issues text button — 2026-11-04

Replaced the 2D slice eye/eye-slash icon with Hide issues / Show issues text. The neutral text button is centered12pt beneath the aspect-fitted full build-plate raster, rather than pinned to the pane bottom. The slice canvas reserves46pt underneath in all layer states so there is room at short/wide pane sizes and scrubbing between affected/clean layers does not resize the image. Image, border and X markers share the same reduced canvas, preserving marker alignment and the Y flip. Button remains present only on affected layers; marker visibility and red island coloring behavior unchanged.

Native Release `bash Scripts/build.sh` and `git diff --check` passed. Reopening for manual placement comparison. No UI automation or printer commands.


## Yellow model-review target in Preview — 2026-11-04

Clicking a model-level issue now passes that specific object ID to the viewport as a separate review target. Preview keeps editing selection/gizmos suppressed, while its review target gets the existing constant-width silhouette outline in bright yellow. Regular Prepare selection retains its original orange. Activating a model issue selects/frames that object, switches to3D Preview and moves to the top layer so a lower section cannot hide it. Review identity survives layer scrubbing, switches/clears when another issue is activated, and clears when ordinary selection excludes the target or a source opens.

Outline masks respect the current clip plane. Solid mode retains scene-depth occlusion; Ghost mode renders the review silhouette with an explicitly cleared mask depth because ghost surfaces do not write normal scene depth. Added the review outline pass before the Ghost present path. Reused existing Metal geometry, R8 selection mask and outline shader; no new render framework or material fill changes. Review colors are supplied through the shader's actual linear accent uniform, preserving the original Prepare accent when not reviewing.

Validation: native Release `bash Scripts/build.sh` and `swift Scripts/check-shader.swift` passed. Added GPU pixel checks for a bright yellow review silhouette and unchanged mesh interior; existing depth occlusion, outline screen width, shading/contact contours and translucent plate checks passed. The new pixel check caught an initial color-uniform mismatch before relaunch; corrected to the outline shader's accent uniform and reran successfully. `git diff --check` passed. No UI automation, screenshots or printer commands. Reopening for manual selection/outline verification with multiple models, including Ghost.

Next: click the case mesh-review row with several models present and confirm the case alone gets a yellow silhouette; click a layer issue to clear the model-review outline. A mesh that cannot be sliced still follows the existing fallback to Prepare; exact defective-edge highlighting remains unavailable from count-only inspections.


## Live sidebar collapse and rail dragging — 2026-11-04

`DockedSidebar` replaces `SidebarResizeHandle` + `CollapsedSidebarRail` in Prepare (both panels), Preview and Monitor. One `SidebarEdge` view stays alive open or collapsed, with the panel as a conditional sibling, so its gesture survives the state change. Past the threshold (48 pt below minimum) the panel now actually collapses during the drag; dragging back reopens it in the same gesture, and collapsing restores the width from the drag's start. The collapsed rail: a click anywhere in the column opens at the remembered width (under 3 pt of travel counts as a click); dragging from anywhere in it opens once 24 pt out, at minimum width until the pointer catches up, then the edge follows the pointer. Hovering the rail turns the icon `Color.primary` (white in dark mode, black in light mode), with no button background. The resize cursor and line highlight apply only within 5 pt of the rail's inner edge. Divider hover is now `AppTheme.propertySeparatorHover` (dark 56 vs resting 36; light 192 vs 214) instead of 88% white.
Validation: `swift Scripts/check-sidebar-resize.swift` passes (extended with rail drags, both directions); Release build ok; `git diff --check` clean; relaunched. No core code changed. The drag across the state change was not exercised by the agent (no UI automation).
User test: in Prepare, Preview and Monitor, drag a divider inward past the minimum (rail appears while still holding), back out (panel returns), release each way; click anywhere on a rail; drag a rail outward; hover the rail and divider.

Sidebar edge hover delay (2026-11-04): the highlight now waits 200 ms on the edge, then fades in over 0.1 s, so a pointer passing over it doesn't flash the line (same approach as VS Code's sash hover delay; no speed check). The resize cursor stays instant, a press lights the line at once, and leaving clears it immediately. `swift Scripts/check-sidebar-resize.swift` and the Release build pass; relaunched. Timing and feel not exercised by the agent.

Objects panel actions (2026-11-04): action row is now Import (`square.and.arrow.down`, always enabled unless busy), Duplicate, then Trash at the far right. Duplicate and Trash still need a selection. Tooltip uses the configured import shortcut. Release build ok; relaunched; not exercised by the agent.

Sidebar edge cursor delay (2026-11-04, user's choice): the resize cursor now waits 75 ms on the edge and the line 200 ms, so fast passes change nothing; a press still shows both at once. Timing not exercised by the agent.


## Per-object supports, no plate default — 2026-11-04

User decision: every object owns its support settings; the Plate default / Selected objects dropdown is gone. Live updates stay (no Generate/Clear).
- **Invariant:** every object in the workspace has a non-nil `supportOverride` (field name kept for project compatibility). `Workspace.objects` `didSet` fills any nil from the last-used values, covering import, sample and any other add path. `SupportScene.materialized` converts opened/recovered projects using that project's saved plate values, so older projects print the same. App callers now pass `defaults: nil`; core's `defaults` parameter remains for shared-recipe callers and tests.
- **Last-used:** `supportSettings`/`generateSupports` now mean "what new objects start from". They update on each edit (invalid values are not remembered) and are still saved in projects and UserDefaults. Duplicates copy their source.
- **Panel:** edits the selection, subtitle names it. Nothing selected: controls disabled with "Select an object to edit its supports." Several selected: differing numeric fields and presets show "Mixed", a change applies only that value to all selected, and leaving a Mixed field untouched doesn't flatten it. **Apply to all objects** appears when the selection has one set of values and another object differs.
- **Elsewhere:** Objects rows show "Supports: Normal/Custom/Off". The export dialog has no plate checkbox; it says how many parts have no supports. Auto-prepare gives each visible object the chosen recipe (exact plan settings, so its seeded preview cache stays valid). Preview slices each object's own settings.
Validation: helper-enabled `swift test -c release` 222 tests, 2 optional skips, 0 failures, including new tests that older projects convert without changing their settings and that `PlateSlice`/export work with no shared recipe. Release build ok; relaunched. Workspace selection logic is in the app target with no unit tests, and the UI was not exercised by the agent.
User test: select one object, change preset; select another and confirm it's independent; Shift-select both (Mixed), edit one value; Apply to all; deselect (controls disabled); import a new model (takes last-used); turn one object's supports off; open an older project; Auto-prepare; Undo.
Note: run tests via `bash Scripts/test.sh` or export `RESINROOM_IMPORT_HELPER` first, or 6 native import tests fail. The debug suite now exceeds 10 minutes; prefer `-c release`.

Sidebar edge timing (2026-11-04, user's choice): cursor and line now share one 60 ms hover delay (`SidebarEdge.hoverDelay`), replacing 75 ms and 200 ms; the line still fades in over 0.1 s and a press shows both at once. Build and resize check pass; relaunched; feel not exercised by the agent.


## One support engine: Light / Medium / Heavy — 2026-11-04

User decision after a preset review on airpod-case and v1-right, flat and tilted 35°: the uniform method dropped blocked contacts and left 16.5 mm unsupported overhang gaps on the tilted AirPods case at Light/Normal; the adaptive planner kept gaps ≤ 5 mm at all three densities with similar or less resin on the tilted keyboard. No level has been validated in a physical print.
- Adaptive planner is the only engine. Uniform planner, `Algorithm`, and the Adaptive/Normal presets removed. Presets: Light (spacing 4, tip Ø 0.3, pillar Ø 0.8), Medium (3, 0.4, 1.0), Heavy (2.2, 0.6, 1.4); baselines, with per-contact sizes derived from them.
- **New planner rule (found in this review):** a long lowest edge had one anchor at its centre, with the next contacts 1–2 mm up the slope. Lowest edges not on a near-flat (within 5°) downward face now get protected stabilization contacts at the support spacing. The flat check is geometric, so the result doesn't depend on triangulation (covered by the retessellation test). A 30 mm edge on a 60°-tilted block: 11 contacts spanning it, max gap 3 mm.
- Panel: on/off switch, Light/Medium/Heavy segmented control, collapsed Advanced section (remembered) with the individual values; edits show "Custom values". Summary reads "N supports · about X ml".
- New objects always start on, at the last-used level (`lastUsedSupportSettings`, in UserDefaults). `generateSupports`, project-level support settings and the export preference are gone. `SceneObject.supportOverride` renamed `supports`.
- Standing rule from the user: the app is unreleased with no saved files, so no backward compatibility; delete replaced code.
Final preset results (supports / resin ml / worst gap mm / plan s), AirPods flat: L 142/2.4/5.0/0.27, M 237/3.0/5.0/0.26, H 471/6.5/4.4/0.31. AirPods 35°: L 161/3.4/5.0/0.33, M 246/5.1/4.9/0.34, H 446/12.0/3.2/0.44. Keyboard flat: L 987/16.8/4.8/0.64, M 1677/19.1/4.3/0.57, H 2962/28.7/3.2/0.58. Keyboard 35°: L 1218/61.6/4.7/1.19, M 1706/87.4/4.0/1.34, H 3182/227.8/3.1/2.17. All: 0 unsupported layer starts at 0.5 mm analysis.
Validation: helper-enabled `swift test -c release` 222 tests, 2 optional skips, 0 failures; `check-project-loading` and `check-sidebar-resize` updated and run; Release build ok; relaunched. Panel not exercised by the agent.
Known: tilted wide parts use far more resin than the part itself (keyboard 21 ml part, 87 ml supports at Medium, 35°). Next: small test part at all three levels on one plate when the printer is free; tune tip sizes from that.

Supports panel layout (2026-11-04): individual values always show below the level control, with no Advanced disclosure. The level control sits on `panelInputBackground` (its earlier `panelBackground` matched the card and was invisible). Release build ok; relaunched; not exercised by the agent.

Supports card visibility (2026-11-04): the left panel hides the Supports card when nothing is selected, instead of showing it disabled. Support settings and previews are unaffected; the plate-total summary shows only while the card does. Release build ok; relaunched; not exercised by the agent.


## Load-aware support levels — 2026-11-04

User asked whether Light could really hold the 30 × 20 × 40 mm sample block: 43 contacts, 2.1 mm² of tips under a 600 mm² flat underside (1:280), with 1 anchor and no reinforcement at any level. Levels changed spacing and size but ignored load, and gap checks measure coverage rather than strength.
- `contactAreaRatio` per level (Light 100, Medium 60, Heavy 30): the largest layer's area ÷ ratio sets a target tip area on pad-landing supports, per plan group. If short by over 5%, the planner replans (up to 3 passes), splitting the increase between tip size and density, spacing floor 1.5 mm. Targets only raise contact area. **Provisional geometric ratios, not forces, until calibrated by prints.**
- Large flat starts (early, peak area > 100 mm², no growth) get a spaced set of reinforcement contacts, 2 × spacing apart.
- Panel warning when one layer adds > 200 mm² (`largeFlatLayer`, also provisional): "Large flat layer (N mm²): tilt this part for a safer print", plus a below-target note under 90% of target.
- Pad pinholes were real: irregular spacing left enclosed gaps between pad discs. `SupportRaft.closingHoles` adds a disc over each; outline gaps remain.
- Sample block after: Light 66 supports, 6.3 mm² (1:95), 9 reinforced; Medium 92, 11.3 mm² (1:53), 13 reinforced; Heavy 130, 32.5 mm² (1:18), 22 reinforced. AirPods case essentially unchanged. v1-right flat rises: Light 987→1,672 supports (19.2 ml), Medium 1,677→2,193 (21.4 ml), Heavy unchanged in count (2,963). Tilted models already met targets.
Validation: helper-enabled `swift test -c release` 225 tests, 2 optional skips, 0 failures (new: targets met and increasing per level, chosen settings preserved, flat step ≈ 600 mm², small parts not inflated or reinforced, tilting cuts the flat step below 50 mm², pad gap closing). Shader check passes; Release build ok; relaunched. Panel not exercised by the agent.
Cost: replanning makes Auto-prepare slower on parts below target (test suite 89 s → 166 s, all in Auto-prepare tests); replanning also applies to live plans on large flat parts.
Next: calibrate with a test plate; then tune ratios and `largeFlatLayer`, and have Auto-prepare's orientation search use the flat-layer measure directly.

Light pillars and default level (2026-11-04): anchors/reinforcement had a fixed 1.4 mm minimum pillar diameter regardless of level. `reinforcedPillarScale` replaces it (Light 1.0, others 1.4; Medium and Heavy sizes unchanged). All Light pillars are now about Ø0.7–0.8 mm with strong tips kept (sample block 6.3 mm², as before); thin tall pillars rely on bracing and are unproven. New installs default to Light. Last-used settings moved to versioned key `lastUsedSupportSettings.v1` because values saved before a field existed decode with that field's default and read as Custom, which is why a new import showed no level selected. Bump the key when presets gain fields. Validation: 226 tests, 2 optional skips, 0 failures; Release build ok; relaunched. Panel not exercised by the agent.

Sidebar edge hover (2026-11-04, user's choice): hovering no longer changes the line colour; it only shows the resize cursor, after 40 ms (`hoverDelay`). The line still brightens while pressed or dragging. Build and resize check pass; relaunched; not exercised by the agent.

## Support editing — 2026-11-04

User asked for adding and removing supports, painting both "support here" and "no support here" for all resin users, a warning rather than a refusal, a simple UI, and per-object only. Left the design to me.
- `ObjectSupports.edits: SupportEdits`, in part-local coordinates: `pins` (added), `removed` (deleted automatic supports), `stamps` (paint spheres, more or none). They follow transforms and survive re-plans; duplicates copy them; Auto-prepare keeps them.
- Planner: pins go first and ignore no-support areas. No-support stamps block contacts and drop their samples from coverage. A removed support blocks contacts within 0.75 mm, drops coverage samples within one support's reach so nothing replaces it, and keeps anchors and repairs out of that reach. More-support stamps halve coverage reach.
- Density is settled on the part without edits, then edits are applied once with those values. Otherwise one removal could fall below the contact-area target and reshuffle every support.
- Warnings: `skippedOverhangArea` (edits left this overhang with no support within reach), `rejectedPins`, plus the existing unsupported-start and below-target notes. A plan with no pillars is now allowed when edits caused it; `mesh()` is nil and the start warning fires.
- Cache: `xyTranslation` compares edits, so an edit re-plans and an XY move still reuses the plan.
- App: `TransformTool.supports` (pin icon; not in the Tab cycle, Esc returns to Move) with `SupportToolPanel`: Add, Remove, Paint more, Paint none, brush size, hint, warning, Reset. Paint is tinted in the mesh fragment shader by world-space distance, so it follows curved surfaces; the shader draws up to 2048 stamps. Surface tests run off the main thread, newest pointer position only. A stroke is one undo step.
- Picking moved to Core as `SupportEditing` (surface, pillar, owner), replacing the App-private `pick`.
- Removed the "Apply to all objects" button. The user described supports as per-object only, and it would have copied edits between parts.
Validation: helper-enabled `swift test -c release` 239 tests, 2 optional skips, 0 failures (13 new in `SupportEditsTests`); `check-shader` (new paint pixel check), `check-sidebar-resize`, `check-project-loading` pass; Release build ok, relaunched, installed binary matches.
Not validated: the tool has not been used in the running app (project rule: the user tests UI manually), and nothing has been printed. Reach-based warnings are geometric only.
Known limits: paint stamps are spheres, so a large brush also covers the far side of a thin wall. A deleted support's mark can only be cleared with Shift-erase, Undo or Reset. Surface picks are brute force per triangle, so the brush may lag on very large meshes (no BVH yet).
Next (separate tasks): hollowing and drain holes; test plate when the printer is free.

## Support speed and instant edits — 2026-11-04

User: move the tool button out of the tool group with a text label; add/remove is slow and supports vanish; can support calculation go faster everywhere, maybe on the GPU?
- UI: "Edit supports" labelled button to the right of Move/Rotate/Scale; clicking it again returns to Move.
- Measured (keyboard casing, 1218 supports, 35°, before): validation 432 ms, braces 260, coverage graph build 140, fill 165, analysis 146; about 1.15 s total. AirPods case 0.32 s. All ran on one core except a little. Profile hot spots were dictionary hashing and per-candidate graph searches, not arithmetic.
- CPU speedups, no GPU: `Parallel.map` (ordered results); layer rasterizing in analysis and validation in batches of 32; candidate reach searches and neighbour finding in parallel; braces per pair; search scratch arrays instead of a dictionary per search; one-word grid keys; the model mask in validation only when a layer has an unattached region.
- Result: 18-case fingerprint (block, AirPods case, v1-right; 0° and 35°; three levels) is bit-identical to before. Times: keyboard Light 35° 1.16 → 0.28 s, Heavy 35° 2.14 → 0.58 s; AirPods Light 35° 0.32 → 0.15 s or better; test suite 131 → 41 s. Delay before planning 250 → 80 ms, none for hand edits.
- GPU decision: not now. Analysis and validation rasterizing are the only GPU-shaped stages (roughly half of what's left), and a compute shader would have to reproduce the exact rasterization and be read back for ordered tracing. Graph search, greedy fill and clearance rays with branching are poor fits. Revisit if a real model is still slow after this.
- Vanishing fixed: when only edits differ, the shown supports stay until the new plan arrives (`SupportPreviewCache.carried`). After rotating, scaling or moving in Z, old supports are still hidden, because they'd be in the wrong place.
- Instant: `SupportEditing.adding/removing` patch the shown plan off the main thread (2–34 ms measured for removal), then the full plan replaces it. Both skip themselves if the full plan already includes the change.
- Stability, a design change from the earlier support-editing entry: from-scratch re-planning moved up to 399 of 1218 other supports after a single removal. Edited plans now start from the part's plan without edits (`AdaptivePlanMemo`, 4 most recent parts) and change only what the edits touch. No pruning in that mode. A deleted support's coverage is registered as if present so nothing replaces it, and its samples stay in the graph so paths through them still work. Measured for 10 removals on two models: 0 others moved, 0 new supports. Full replan after an edit: 43 ms AirPods, 230 ms keyboard.
Consequence: an edited part's layout depends on the no-edit plan and is the same however it was reached; clearing edits restores the no-edit plan exactly (tested).
Validation: helper-enabled `swift test -c release` 243 tests, 2 optional skips, 0 failures; shader, sidebar, project-loading checks pass; Release build ok, relaunched, binary matches.
Not validated: the feel in the app (user tests UI), and very large meshes. Add latency wasn't measured separately; it also builds the support geometry lookup.

Edit Supports placement (2026-11-04, user's choice): moved from the tool row to the left Supports section as a full-width button at the bottom of the section, with **Clear Custom Edits** below it once a selected part has edits. Clear acts on the whole selection as one undo and replaces the floating panel's Reset. Edit Supports is disabled with supports off or with several parts selected. App build and relaunch only; not tried in the app.

Supports panel summary (2026-11-04): the user hadn't realized the yellow "Plate total" line contained a warning. Now one grey line for the selection ("71 supports · about 0.9 ml of support resin") and separate yellow lines with a warning icon, only when there's a problem, in plain wording ("Big flat area may fail to print. Tilt the part."). They sit under Edit Supports, so the buttons don't shift when warnings appear. `SupportReport` in Core; warnings show only in the left panel (the user removed the duplicate from the edit panel). Parts planned as one group share pad and braces, so each gets a share of that resin by its number of supports, and group-level warnings show for any part in the group. The plate total and brace count are no longer shown. The 200 mm² limit is unchanged and still provisional.

Edit panel controls, unsupported-area warning, blank top layer (2026-11-04):
- OK/Cancel added to the edit panel, on Return and Esc. Cancel restores all parts' edits from when the tool opened and removes those undo steps. Leaving by any other route (Move, Tab, a transform key, the Edit Supports button) keeps changes, same as OK. The four actions are now one row of icons (support or brush with + or -), with names on hover.
- "Areas couldn't get supports" was a false alarm on the user's part (60 mm hollow box, 15° tilt): each flagged region was an entire side wall, about 3,000 mm², leaning 15° from vertical. A vertical tip can't touch that without cutting into the wall, and it doesn't need one. `unresolvedRegions` now counts a region only with at least 1 mm² at or flatter than the user's overhang angle, so the existing warning means what it says. This also feeds Auto-prepare's scoring and the review count. Support placement itself is unchanged. At 30° tilt the planner still places supports on those walls, which may be more than needed: not changed, worth reviewing with the test plate.
- Blank last layer was real: 77.7725 mm is 1555.45 layers, rounded up to 1556, and layer 1556 samples at 77.775 mm, above the part. Preview (`PlateSlice`) and both export paths now drop trailing blank layers. About half of arbitrary heights were affected. A blank layer in the middle still reports. No material is lost: those layers had nothing lit.
Placement fingerprint on the 18 cases is unchanged; only the area counts changed, all to 0 on these models (they were 2–12, all steep walls or specks).

Orthographic clipping and plate transparency (2026-11-04): in orthographic mode `distance` only sets zoom, but the near plane sat at the eye, so zooming in cut the plate off, and the from-below test used the eye's height, so the plate stayed opaque until a steep angle. Orthographic depth now spans both sides of the eye, and the plate is see-through whenever the view direction is from below. Perspective keeps the eye-height test, which is correct there, and its near plane is unchanged. `Camera.frame` no longer zooms out to keep depth in range, which only existed to avoid that clipping. `check-camera-fit` covers all of it.

See-through supports while editing (2026-11-04, user's request): with the Edit Supports tool open, supports draw after the cavity pass at 22% opacity, without writing depth, so they neither hide the part nor cut into its selection outline. The lit shader path now uses the colour's alpha, 1 everywhere else. Overlapping supports look denser where they stack. Not tried in the app.

Zoom-out limit (2026-11-04, user's request): `Camera.maximumZoomDistance` is 3 × the build volume's diagonal (about 1030 mm on the Photon P1, against the default view's 330), replacing a fixed 30,000. It comes from `BuildPlate.size`, so it follows the plate size. Framing a part larger than the limit still works, and zooming out from there doesn't go further.

Brush ring visibility (2026-11-04, user's request): the Add and paint rings were lit like the surface and about 1.5 pixels wide, so they nearly vanished on shadowed undersides. Now unlit, brighter, about 2.5 pixels wide with a stronger fill. The Add ring keeps at least about 8 points radius on screen. It's still grey on surfaces that can't take a support.

Leaning tips for placed supports, step 1 (2026-11-04): user asked for supports on side walls, as PreForm and Anycubic allow, and noticed their supports bend. `Pillar.head` (knee, contact, tip) makes a vertical shaft plus a tip aimed along the surface normal, limited to `maximumTipLean` 45° from vertical, a conservative provisional value. `placedPillar` tries the ideal lean, then 30°, 15°, then straight; each is checked for shaft and tip clearance, so a blocked spot is reported as "can't be built" instead of cutting into the part. Under 5° from straight down it builds a normal straight support. Surfaces facing up (normal z > 0.05) are refused.
- Slices use three overlapping discs along the lean, the same as braces, for the ellipse a horizontal cut makes. Mesh, volume, object collision, click picking and the red highlight all include the tip. `Pillar.contactPoint` replaces the x, y, contactZ pattern.
- Automatic supports are untouched: the 18-case layout fingerprint is identical. Using leaning tips in automatic layouts is step 2, a separate change to compare against current layouts. Multiple bends would be step 3.
- Known limits: braces treat a leaning support's shaft like any other and can pass near its tip. Normals assume consistent mesh winding. Nothing has been printed, so 45° and whether these tips hold are unproven. At steep leans the first layers of the tip have a small ledge past the shaft (about 0.4 × shaft radius).

Leaning tips for automatic supports, step 2 (2026-11-04): the user asked whether automatic supports should bend like PreForm's. Stabilization and overhang supports now lean on surfaces at least 10° off flat (`minimumTipLean`, now shared with placed supports, was 5°), up to 45°, falling back to 30°, 15°, then straight. Anchors and reinforcement stay straight until a print says otherwise.
- First version: a tip leaned only where a straight support could already stand, keeping contacts identical. The user then found the flaw (next entry), and that rule is gone. The comparison below is for that first version.
- 18-case comparison, old to new: contact points and tip sizes identical in all 18; starts and unsupported areas stay 0 everywhere; flat block unchanged. Resin -0.3% to +4.8% (AirPods flat Light 2.29 to 2.40 ml, keyboard 35° Light 58.75 to 58.60 ml). Pad area +1% to +10.5%, because shafts stand further out. Braces mostly fewer, up to 8% (keyboard 35° Light 16207 to 15845); AirPods flat Heavy up (297 to 339) and AirPods flat Light down (9 to 0). Plan time about the same.
- `surfaceNormal` now searches only the point's grid cells instead of every triangle.
- Reasons for leaning (squarer contact, better load path, cleaner breakaway) are engineering judgment, not measured. A printed straight vs leaning comparison is the real test, when the printer is free.
- The earlier note that "at 30° tilt the planner places supports on steep walls" still stands, and those supports now lean too.

Every level supports the same steep faces (2026-11-04): user saw a block tilted 19.4° with Light supporting the whole leaning wall, Medium part of it, Heavy almost none. Cause: contacts had to pass a straight-support fit test, and a thicker straight cone cuts into a leaning wall. Highest wall contact was 35.2, 15.0 and 0.8 mm; now 35.2, 35.2 and 36.0 mm. The "couldn't get supports" warning removed earlier was partly this same limit showing through, and removing it hid the level difference.
- Automatic supports (stabilization, overhang) now try the leaning tip first. Faces within 10° of vertical (`selfSupportingFromVertical`, an estimate) no longer ask for automatic supports. Placed supports are unaffected by that cutoff.
- Trade-offs at the time of the change, measured against the first leaning version: block at 19.4° resin 1.91, 2.16, 2.86 to 1.91, 2.42, 5.11 ml; steep-face supports 24, 37, 9 to 24, 30, 52. AirPods flat Heavy 7.25 to 6.20 ml, keyboard 35° about unchanged. Contacts now change, unlike the first version.
- Choice made by the user over the alternative of no steep-side supports at all. Printing will test both this and the 10° cutoff.

PreForm 3.64.2 survey (2026-11-04, user's request; read-only: file listing and text strings in the app, no disassembly, nothing run). No PreForm code or text is in this repo. Names and descriptions only, so behaviour below is inference, and numbers like density-to-spacing weren't visible.
- Touchpoint types with separate densities plus a global factor: minima (on/off), overhang, stabilization, reinforcement. Density is a multiplier, not mm. Overhang touchpoints are described as for downward-facing, low-angle surfaces, with an overhang angle.
- Adaptive tip size: larger on minima, smaller on edges and corners. Preset tip sizes seen: 0.3–0.55 mm (Formlabs printers and resins).
- Support structures: `SupportBundler`, `HexagonalSupportBundler`, `LatticeSupportBundler`, bundling diameter, lattice size. Likely several tips sharing a pillar, which may be a main reason for their bends, beyond meeting the surface squarely. "Classic" is described as more pillars under denser touchpoints. Trussed pillars have separate top and bottom diameters and a distance from the model.
- Also present and missing here: cup detection with vent holes; internal supports with small branching legs; mini rafts; peel-force models; a printability warning for unsupported minima.
- Auto-orient objectives: projected area, plate-parallel surfaces, minima vertices, touchpoint count, height, avoiding small angles to the plate.
Ideas to consider, in priority order: bundling (big resin and raft savings on large tilted parts), suction-cup warning, smaller tips at edges and corners, separate densities by type. The levels' spacing question is still open; a PreForm side-by-side or a test print would settle it.

Suction-cup warning (2026-11-04): `SuctionCups` samples the part every 0.25 mm at the 0.5 mm analysis pitch and tracks enclosed voids between samples. A void counts as sealed if it doesn't touch the grid edge and has no path to the outside through layers below. A pocket is reported at 10 mm² peak area and 0.5 mm height or more (both provisional). Open-top box, also tilted: found. Same box turned over, a tube open at both ends, a solid block, a small pocket: not found. Vents narrower than a sample can be missed. It's a warning only; vent holes belong with the later hollowing task. Also fixed: multi-group plans counted skipped overhang and rejected pins twice.

Shared pillars / bundling (2026-11-04): `SupportBundler` runs after contacts are final and before validation. Overhang and stabilization supports standing on the pad, with contacts 8 mm or more above it, are grouped by a hexagonal grid (pitch 2 × spacing, anchored to the parts). Each group's tips run straight to a trunk at up to 45° from vertical and at most 60° off square to the surface, with at most 6 per trunk and at least 2. Trunk radius is the tip's shaft radius × cube root of the member count, capped at 2 mm. All of these are provisional. Anything that fails a check keeps its own shaft: part under the trunk, blocked tip, pad off the plate. Placed supports and anchors never join. Switch: "Share pillars", on by default.
- Data: `Plan.pillars` stays one per contact; joined ones have no shaft. `Plan.trunks` holds shared shafts; `Plan.shafts` is what stands on something (slices, mesh, pad, volume, braces, collisions). `Plan.unbundled` is what edits start from, so an edit only changes its own trunk's group.
- 21-case comparison, off to on: contacts identical in all; starts 0 in all; flat parts low enough stay unchanged. Tilted: resin block -7 to -12%, AirPods -6 to -11%, keyboard -18 to -20% (Light 58.88 to 47.79 ml); shafts -15 to -30%; braces roughly -25 to -45%. Pad area barely changes (under 5%), less than hoped, because other supports still hold its outline. About half of contacts join; loosening the rules could raise that, at some risk.
- Known limits: clicking a trunk does nothing, only its tips are clickable in Remove. A trunk's strength and tip length at this reach are unproven. Tips leaning toward a trunk meet the surface less squarely than a surface-following tip, up to 60° off, which trades against the reason for leaning. A printed comparison of bundled, separate and straight is the real test.

Part steps: Hollow and Holes (2026-11-05): user's design: Photoshop-like non-destructive adjustments, Supports on top, others from an Add menu, resin beside the printer. No reordering (order is fixed by what depends on what). `SceneObject.adjustments` holds the steps, saved with the project; `mesh` never changes.
- Holes: `HoleCylinder` prisms are added to the slicer as cutters. They have their own winding weight, so they remove material without adding any outside the part: no mesh booleans. Every slicer user gets this, so preview, export and the cup check all see holes. Depth runs to the first open space along the axis plus 1 mm; in a solid part that's right through. Supports stay off a hole's opening (radius + 0.5 mm). The viewport hides fragments inside the cylinder and draws its wall, so holes look cut without changing the mesh.
- Hollow: `HollowShell` builds a distance field (pitch max(wall/3, size/512), at most 8M cells before padding; hard limit 16M) and contours it with surface nets. The inner surface faces the cavity, so with the part the winding inside is zero and the slicer, support planner and cup check all see a void. Specks under 8 mm³ are dropped. Results are cached per (mesh, local wall), never saved; `resolvedShell` is worked out on load. Slicing throws while a wanted shell isn't ready. Planner puts supports inside cavities automatically, standing on the cavity floor.
- Measured, wall in mm, Light level. Block 2.5: shell 0.00 s, plan 0.13 s, 66 to 107 supports, mid-layer pixels 22848 to 10043. AirPods 2.0: 0.02 s, 0.17 s, 140 to 250. Keyboard casing 1.0: 0.07 s, 0.85 s; it's almost as thin as the wall, so it barely hollows. Unsupported starts stayed 0.
- A hole above a cavity's floor doesn't clear the cup warning, on purpose: the pocket below it is sealed until the hole is printed.
- UI: resin moved to a top-bar popover. Left panel: Supports, added steps, Add menu; nothing selected shows a hint. `TransformTool.holes` shares OK/Cancel with Edit Supports through one session. Multi-select shows only Supports.
- Limits: non-uniform scale isn't accounted for in the wall (uses the uniform scale). Inner corners round off to about the grid size. Holes are straight, at most 64 shown per part. X-ray view doesn't show holes. Nothing printed. Holes in supports aren't checked: a pillar can pass through where a hole opens if it stands away from it.
- Environment: the Rust toolchain in /private/tmp/resinroom-rustup was cleared by the system and had to be reinstalled (stable, minimal, there, not system-wide). If a build fails with a rustup error, that's why.

Resin selector look (2026-11-05, user chose from five mocks): plain-text breadcrumb in the top bar, "Photon P1 / resin", with no box. One click opens the resin list directly, with Material Details… at the bottom for exposure and temperature. Not seen on screen by me; spacing beside the printer control may need adjusting.

Left panel bottom bar (2026-11-05, user's request): + and trash sit in a fixed bar at the bottom, matching the right panel. Clicking a step's header selects it, shown with an accent outline, and trash deletes that step. Supports can't be selected or deleted, only switched off. A newly added step starts selected. Not seen on screen by me.

One parts panel (2026-11-05, user chose option D from mocks): the right Objects panel is gone. `PartTree` in the left panel lists parts with their steps, each with an eye: on a part it's visibility, on a step it's that step's on/off. Selecting a step floats its settings bottom-left over the viewport (`StepSettingsPanel`) in place of the Move/Rotate panel; selecting a part brings that panel back. No toggle on the floating panel, as the user asked. Trash deletes the selected step, or parts if no step is selected; Supports can only be hidden. Panel width range 180–360, default 230. Row collapse state isn't saved. Multi-select: cmd or shift click on part rows; the shift range behaviour of the old list is gone, it now adds one part at a time. Not seen on screen by me.

Viewport layout (2026-11-05, user's request, Blender reference): parts panel moved to the right side, and the top tool strip is gone. `ViewportToolDock` floats over the viewport's top-left in three groups: Move/Rotate/Scale, Center/Drop, Arrange/Auto-prepare. Icons with tooltips, no text. Center, Drop and the others grey out rather than disappear, so nothing shifts. The viewport now runs to the top of the content area. I read the request as "this menu panel" = the parts panel; the screenshot is the toolbar style. Not seen on screen by me.

Parts list polish (2026-11-05, user's requests): part rows 40 pt with a cube icon, step rows 24 pt. Double-click a name or use the menu to rename, Esc cancels. Right-click menus on part and step rows act on the clicked row. Collapse arrow and step eyes are plain images with tap gestures, because Buttons inside a tappable row may lose clicks; the user reported "can't collapse", which I took as a bug. Not confirmed: they may have meant it shouldn't collapse. Edit Supports button removed: with Supports selected, Add, Remove, Paint more, Paint none appear at the bottom of the left dock, and picking one starts editing. A vertical brush slider appears beneath them while a brush is active. The edit panel keeps hint, summary, Cancel and OK. Floating panels moved right of the dock. Holes still uses an Edit Holes button. The dock is about 570 pt tall at its largest, so a short window could clip it. Not seen on screen by me.

Collapsing removed (2026-11-05, user's choice): parts always show their steps, and the arrow is gone. That settles the "can't collapse" question in the entry above.

Level menu and layout (2026-11-05, user approved a mock and moved things): parts panel back on the left. Floating tools now run horizontally at the top center of the viewport; support tools join that row when Supports is selected, with a horizontal brush slider instead of the vertical one. Each Supports row has a level menu (Light, Medium, Heavy, More Settings…), which changes only that part. Clicking the Supports row selects it for its tools without opening settings, so the Move panel stays; More Settings opens the floating panel, with a close button. Auto-prepare is a labelled button above the bottom bar. Fixed along the way: changing level reset Share pillars back on. Not seen on screen by me.

Reverted the panel re-org (2026-11-05, user's call after using it): back to the layout at `b014e67`: left panel with Supports settings and step cards, tool row on top, Objects panel on the right, collapsed by default. Commits 047d877, eed8bac, 5a59be4, a9ec227, 3063100 and 4d85449 were reverted, so the parts tree, floating tools, rename and right-click menus are gone; they remain in history. Kept: changing level no longer turns Share pillars back on. Warnings are visible again in the left panel. Reasoning the user gave: the old panel shows everything on click and the objects list stays out of the way until needed. Worth knowing for later: rename and right-click menus were requested on their own and could go on the old Objects panel.

Objects panel rename and menus, side painting, tool row (2026-11-05): double-click a name or right-click to rename; right-click menu has Duplicate, Hide/Show, Center, Drop, Add Hollow, Add Holes, Delete, acting on the clicked row. Center, Drop, Arrange and Auto-prepare now share the Move/Rotate/Scale group background and button style.
Side painting: Paint more on a side wall did nothing. Exactly vertical faces never produced samples, near-vertical ones lost them to the 10° cutoff added earlier, and the check for what's straight below rejected wall samples. Painted areas now keep samples on faces down to slightly up-facing, skip that check, and get leaning tips. Unpainted sides are unchanged. Add on a side wall was never affected. Reach on a vertical wall is 1.25 × cover under the existing slope and paint factors, so painted density there is an estimate.

Move panel numbers (2026-11-05, user's report): after rotating, X and Y read 0 while the part sat well off center. The panel showed `Transform.position`, the mesh origin (bottom-center of the block), but handles sit at the part's center. Now the Move panel shows `SceneObject.placement`: X and Y of the bounds center, Z of the lowest point, so 0, 0, 0 means centered and on the plate, which matches what the reset button does. Typing moves the part to those values. Typed rotation now turns about the part's center, like the rotate handles; it used to swing around the origin. Z deliberately isn't the handles' height: a center Z would change whenever the part rotates and 0 wouldn't mean on the plate. Bounds center can shift as a part rotates, because it's the box around the rotated part rather than a fixed point on it.


### Transform panel collapse (2026-11-05, Codex)

- User chose a collapsible Move/Rotate/Scale panel and explicitly rejected a header right-click menu. Removed the reset icon from this panel; no reset menu was added.
- Whole header is a plain clickable button with a trailing chevron. Collapse retains the title bar at the same width, hiding numeric fields/readouts; clicking again restores them. Defaults expanded and retains its state while the panel remains mounted. Escape behavior and transform math are unchanged. Header click ends field editing before hiding inputs to preserve pending edits.
- Updated AGENTS.md to reflect the new user instruction. No other contributor changes were present at task start (HEAD 406a55c); no renderer/sidebar/support changes made.
- Validation: `bash Scripts/build.sh` passed native Release; log `/private/tmp/resinroom-collapse-transform-build.log`. `git diff --check` passed. No UI automation/capture performed. Manual check: click header/chevron to collapse/reopen for Move/Rotate/Scale and verify typed values commit on collapse.
- Next: user visual/interaction feedback on this compact panel; existing support and print-validation work remains separate.

### Viewport tool panel opacity (2026-11-05, Codex)

- Set the background fills of all three bottom-left viewport tool panels (Move/Rotate/Scale, support editing, and hole editing) to 70% opacity in both themes. Text, inputs, buttons, and border rendering stay fully opaque. This is transparency without blur/material effects.
- Validation: `bash Scripts/build.sh` passed native Release (`/private/tmp/resinroom-panel-opacity-build.log`); `git diff --check` passed. No UI automation/capture. Next: user checks panel readability over models/grid in light and dark mode.

### Viewport tool panel opacity refinement (2026-11-05, Codex)

- Increased bottom-left transform/support/hole panel background fills from 70% to 80% opacity. Transform numeric input fills and instant transform readout fills now also use 80% opacity, including input hover fill. Text and axis markers stay opaque. Input transparency is scoped to the floating transform panel; sidebar inputs keep their existing styling.
- Validation: `bash Scripts/build.sh` passed native Release (`/private/tmp/resinroom-panel-opacity80-build.log`); `git diff --check` passed. No UI automation/capture. Next: user visual feedback on layered transparent surfaces.

### Viewport tool panel background 90% (2026-11-05, Codex)

- Increased only the bottom-left transform/support/hole panel background fills to 90% opacity. Input and readout backgrounds remain 80%.
- Validation: `bash Scripts/build.sh` passed native Release (`/private/tmp/resinroom-panel-opacity90-build.log`); `git diff --check` passed. Next: user visual feedback; merged left Objects/settings panel is a mockup discussion only.

### Floating Prepare panels + fixed transform toolbar (2026-11-05, Codex)

- User approved implementing the mock after preserving the old UI. Created and pushed branch `old-ui-2026-11-05` at a8342e2 before editing; branch remains unchanged. Main carries this experiment. No uncommitted contributor changes existed at task start.
- Prepare now uses a full-width fixed toolbar below the existing printer/material/tab header. Move/Rotate/Scale numeric inputs are in that toolbar using the existing native commit-on-focus-loss editor; tool clicks finish pending edits before switching. G/R/S live modal distance/angle/scale readouts use the same toolbar. Removed the floating transform panel; no reset icon/context menu.
- Objects is a rounded floating panel anchored bottom-left, always present, with its native selection list, drag-across visibility eyes, rename/menu/import/duplicate/delete actions retained. Rows combine triangle count and support recipe on one secondary line. Removed Prepare's docked sidebar columns/rails only; Preview and Monitor are unchanged.
- Selected-object Supports and Hollow/Holes steps float top-left. Existing per-object/mixed settings and support warnings stay in their existing views. The settings and object list scroll independently; panel heights are bounded by available viewport height with 16pt outer margins and at least 12pt separation. Settings capped at 620pt, Objects at 240pt. Floating width follows stored properties width clamped to 280–360pt. No drag-to-reposition interaction introduced.
- Paint/hole editing controls appear at the top of the left settings scroll area and scroll into reach when entering their tools. Printer/material remain in the top header. Existing bottom-right transform key guide stays. Scene uses the same Metal viewport with a left content inset to keep focus/gizmos in the open area; no camera command, rendering/geometry/support algorithm change.
- Floating card fills use 90% opacity; transform/readout/support number input fills use 80%. Theme tokens remain shared across light/dark.
- Validation: native arm64 Release `bash Scripts/build.sh` passed, `/private/tmp/resinroom-floating-layout-build.log`; `git diff --check` passed. Reviewed removal of obsolete Prepare panels/rails and retention of import, overlays, busy/cancel/notification and object actions. No UI automation or screenshot inspection, no hardware access, no geometry changes requiring core retests.
- Next manual review: select one/multiple objects; switch Move/Rotate/Scale and type/tab between X/Y/Z; use G/R/S twice and axis constraints; confirm support settings follow selection; paint/add holes; try the minimum window size and both appearances. User visual/interaction confirmation is pending. Rollback is available from the private backup branch; do not overwrite it.

### Restore old Prepare UI (2026-11-05, Codex)

- User rejected the floating Objects/Supports experiment after trying it. Reverted e3051b1; App/WorkspaceView.swift and AGENTS.md match `old-ui-2026-11-05` (a8342e2) exactly. Docked settings/Objects layout and collapsible lower-left transform panel restored. Panel backgrounds retain 90% opacity and transform inputs 80%.
- Preserved experiment notes/history above as historical; the floating layout is no longer current. Backup branch remains untouched.
- Validation: native Release `bash Scripts/build.sh` passed (`/private/tmp/resinroom-restore-old-ui-build.log`); `git diff --check HEAD` passed; comparison with backup for UI/instructions returned no differences. No UI automation/capture. Next: user feedback on restored layout; do not resume floating panel implementation without a new request.

### Prepare v1 · compact part inspector (2026-11-05, Codex)

- Implemented the user's attached v1 refinement. The resizable Objects list now docks left and defaults open. The viewport toolbar contains transform buttons, X/Y/Z inputs with axis markers, live G/R/S readouts, and plate actions. Arrange is visible but disabled for fewer than two selected parts, preserving the existing selection rule.
- Auto-Prepare moved to the top-right header. Import is in the Objects footer, with existing shortcuts, drag/drop, and empty-plate import available.
- A quiet viewport rail switches between Supports, Hollow, and Holes. Supports starts with the selected object name, enable switch, preset picker, and two disclosure rows. Advanced holds the existing tuning controls and custom-edit clearing. Edit Supports opens the existing add/remove/paint controls and confirmation in the same card. Hollow and Holes use their existing non-destructive steps and can be added or removed in their own panels. Uses current theme surfaces, 90% panel fill, and 80% transform input fill.
- Validation: arm64 Release `bash Scripts/build.sh` passed (log `/private/tmp/resinroom-compact-inspector-build.log`) and `git diff --check` passed. No app screen capture or UI automation. Manual follow-up: select an object, change preset, expand Advanced/Edit Supports, switch to Hollow/Holes, and verify X/Y/Z inputs and the left sidebar at minimum window size.

### Prepare v1 visual polish (2026-11-05, Codex)

- Objects defaults to 260 pt. Persisted widths from manual resize still take precedence. Right toolbar actions use separate neutral buttons and share the header's 22 pt trailing inset.
- Active workspace tabs retain the orange accent. Selected controls, switches, focus borders, and native UI tint use neutral theme surfaces. Status and diagnostic colors remain semantic.
- Replaced the Supports, Hollow, and Holes SF Symbols with the exact SVG geometry from the editable Figma Part step icons. The compact preset uses the native dropdown with an 88 pt neutral field and one trailing chevron. Current custom and mixed labels remain representable.
- Validation: arm64 Release `bash Scripts/build.sh` passed, `git diff --check` passed, and `assetutil --info` confirmed all three names in the compiled asset catalog. Log: `/private/tmp/resinroom-prepare-polish-build.log`. Next manual check: confirm dropdown rendering and toolbar alignment in the running app.

### Default Light supports (2026-11-05, Codex)

- Newly imported objects and the sample block start with supports enabled and the Light preset, even after editing another object's preset. Existing saved per-object recipes and duplicated recipes remain intact. Last-used support settings still provide the Auto-Prepare starting point.
- Validation: arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log: `/private/tmp/resinroom-light-supports-build.log`. Manual check: change one part to Heavy, import another, and confirm the new part shows Light and enabled.

- User clarified that the Supports card should start closed. The part rail appears on first selection and opens a card on click. Release build and `git diff --check` passed. Build log: `/private/tmp/resinroom-closed-supports-panel-build.log`.

### Auto-Prepare result card (2026-11-05, Codex)

- Moved the completion card to the bottom center of the Prepare viewport. A result with zero issues shows the completion title and counts. Results needing review link to Preview. Removed the inline Undo action and fixed singular counts. Short operation notices take the shared slot briefly.
- Validation: arm64 Release `bash Scripts/build.sh` passed (`/private/tmp/resinroom-prepare-result-build.log`) and `git diff --check` passed. Manual follow-up: check the success state and the conditional Review issues action.

- The Auto-Prepare result and processing message now share a 50 pt bottom inset. A 2 pt edge timer drains over 1 second for a clean result or 4 seconds when review is needed, followed by a 0.2 second fade. The timer is canceled with the view and guarded by result ID. Review issues consumes the toast and opens Preview.
- Validation: arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log: `/private/tmp/resinroom-prepare-toast-timer-build.log`.

### Dockable part toolbar and live appearance controls (2026-11-05, Codex)

- The Supports, Hollow, and Holes rail has a six-dot grip. Drag it vertically or across the viewport to dock below the camera controls. The dock side and height persist, and the settings card opens toward the viewport center.
- Right-click the rail and choose Toolbar Appearance to preview the background, shadow strength (zero turns it off), and optional stroke color. Settings persist, and Reset Appearance restores the theme background with shadow and stroke off.
- The Auto-Prepare result timer now drains over 3 seconds for success or 6 seconds for results needing review, followed by the existing fade.
- Validation via arm64 Release build (`bash Scripts/build.sh`) and `git diff --check` passed. Build log at `/private/tmp/resinroom-part-rail-build.log`. Manual check pending for drag and docking, live appearance changes, and toast timing.

### Part toolbar drag refinement (2026-11-05, Codex)

- The grip shows an open-hand cursor on hover. Dropping the rail eases to its dock and respects Reduce Motion. The settings card uses its measured height to shift upward near the bottom and scrolls when taller than the available viewport.
- The two icon size treatments are mockups for review. The app retains the existing sizes.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-rail-interaction-build.log`. Manual check pending for cursor, docking on both sides, and expanded settings near the bottom edge.

### Prepare icon size comparison and connected borders (2026-11-05, Codex)

- Prepare uses a continuous horizontal divider across the Objects resize handle and tool strip. The header and floating rail use the same theme separator, and the rail starts black in dark mode. The earlier background and stroke experiments give way to these new defaults. Appearance controls remain available.
- Press backtick in Prepare to compare smaller camera controls (the launch default) with larger transform, arrangement, and floating toolbar buttons. The orientation cube keeps its size. Backtick is available outside text edits and modal transforms.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-prepare-icon-comparison-build.log`. The app was relaunched for manual comparison.

### Final toolbar styling and Objects selection (2026-11-05, Codex)

- Kept the smaller camera icons and grouped the camera buttons in a fixed rail with the same surface and border as the draggable part toolbar. Removed the backtick comparison and Toolbar Appearance controls.
- The Objects resize hit area overlaps the panel edge so the right border sits flush with the viewport and the footer line meets it. Import uses a tray-and-arrow icon.
- The Objects list draws its own neutral selection with single click, Command-click, Shift-range selection, arrow navigation, and Command-A. Visibility painting and renaming remain available. Auto-Prepare toasts stay up for 4 seconds on success or 8 seconds when review is needed, followed by the existing fade.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-toolbar-final-build.log`. Manual check pending for the border joins, camera controls, and focused list interactions.

### Darker Objects selection and borders (2026-11-05, Codex)

- Selected Objects rows use a dedicated dark-mode #2B2B2B fill. The shared border token is now #1E1E1E in dark mode, keeping the dividers and both viewport rails consistent. Light-mode equivalents were darkened slightly.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-darker-borders-build.log`. Relaunched for visual review.

### Floating camera icons and import glyph (2026-11-05, Codex)

- Camera controls use bare, theme-aware icons with opacity-only hover feedback. Their hit targets, size, and placement stay the same.
- The Objects footer uses a rounded tray outline with a downward arrow entering the gap at the top, following the second reference.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-floating-camera-import-build.log`. Relaunched for visual review.

### Matching Objects footer buttons (2026-11-05, Codex)

- Import, Duplicate, and Delete share the top toolbar action button style and 27 × 24 pt frame. The custom import glyph was scaled to match the adjacent symbols.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-footer-toolbar-buttons-build.log`. Relaunched for visual review.

### Appearance settings and searchable materials (2026-11-05, Codex)

- Appearance settings persist Light/Dark, Small/Medium/Large, and a custom accent. Small is the previous base size. Larger sizes scale app text and common controls while the viewport camera and transform gizmos retain their geometry. The accent applies to existing accent highlights, including the active workspace tab and Metal viewport selection and slice highlights. Neutral controls and diagnostic colors keep their roles.
- Dark-mode Objects selection uses sRGB #1B1B1B. Updates has a fixed header on the shared Settings background.
- The header material picker opens a bounded popover with a pinned search field and a scrolling list. Search is case-insensitive, matches terms across the profile label, and supports Enter to choose the first match. Project-saved materials and Material Details remain available.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-appearance-material-build.log`. Relaunched for manual verification of Appearance at all sizes, material search, and Updates header styling.

### Interface size coverage and material alignment (2026-11-05, Codex)

- Small, Medium, and Large now size the floating part and camera icons and their hit targets. Right docking accounts for the camera stack height. The orientation cube geometry remains fixed.
- The top transform fields scale their native editor text, dimensions, units, axis marks, and live readouts. The material selector aligns directly after the slash at all sizes.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-interface-control-sizing-build.log`. Relaunched for manual review of size switching and docking.

### X-Ray icon optical sizing (2026-11-05, Codex)

- Reduced the X-Ray glyph by about 11% at every interface size. The camera button keeps its existing hit target and position.
- Use Small (the default) as the reference for future visual feedback unless the user specifies another size.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-xray-icon-size-build.log`. Relaunched for visual review.

### Prepare viewport corner estimates (2026-11-05, Codex)

- Resin and time appear as two icon-and-value stacks in the bottom-right viewport corner when the plate has visible parts. Values use 11 pt in Small and display without a tilde. Transform keyboard tips sit in the bottom-left corner. The floating toolbar settles above the content on its docked side.
- Prepare computes a debounced estimate off the main thread. The quick geometry volume includes generated supports and hollow shells. Preview replaces it with the matching plate's slice-based values as they become available, including drain holes and overlap.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Eight focused SliceAnalysis tests and two focused AutoPreparer tests passed using XCTest. The full debug suite was stopped after the focused checks. Build log at `/private/tmp/resinroom-prepare-corner-estimate-build.log`. Relaunched for manual review.

### Stable corner estimates (2026-11-05, Codex)

- Prepare retains the most recent resin and time estimates per open plate during recalculation. A plate with no prior result leaves the values blank. The icons stay on the camera controls' centerline regardless of label width.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-stable-corner-estimates-build.log`. Relaunched for visual review.

### Outer transform field focus outline (2026-11-05, Codex)

- Move, Rotate, and Scale inputs use the shared rounded focus outline on the whole gray field. Native AppKit focus rings on the inner editor are suppressed. The field reports focus on click or keyboard entry before typing.
- `swift Scripts/check-transform-fields.swift`, arm64 Release `bash Scripts/build.sh`, and `git diff --check` passed. Relaunched for visual confirmation. Build log at `/private/tmp/resinroom-transform-focus-build.log`.

### Floating panel stacking order (2026-11-05, Codex)

- Open Supports, Hollow, and Holes panels now layer above the viewport's shortcut tips and estimate readouts. The panels keep their existing translucency.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-viewport-overlay-order-build.log`. Relaunched for visual confirmation.

### Direct Hollow and Holes controls (2026-11-05, Codex)

- Both inspectors now show a Supports-style header switch and their controls immediately. New steps start off. Turning a step off retains its wall setting or hole placements. Enabling Holes or opening its enabled panel starts placement directly. OK or Escape exits placement and closes the panel.
- Arm64 Release `bash Scripts/build.sh`, the focused MeshSlicer XCTest suite, and `git diff --check` passed. Build log at `/private/tmp/resinroom-hollow-hole-switches-build.log`. Relaunched for manual checking of toggle, placement, and reopen behavior.

### Clear holes action (2026-11-05, Codex)

- Removed the redundant Hollow removal action. Holes shows a full-width Clear holes button below Cancel and OK once the active part has a hole. Clearing uses the normal undoable edit path and leaves placement enabled.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Relaunched for visual confirmation. Build log at `/private/tmp/resinroom-clear-holes-build.log`.

### Align floating panels to their buttons (2026-11-06, Codex)

- The Supports, Hollow, and Holes panels open level with the top of the corresponding toolbar button. Their existing viewport-fit layout still shifts them upward when space is tight.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-part-panel-alignment-build.log`. Relaunched for visual review.

### Keep part panels visible during dragging (2026-11-06, Codex)

- An open part panel follows its rail during a drag. It slides inward across the viewport midpoint, stays within the viewport, and animates to its final dock position with the rail. Panel controls ignore hits during the drag. Reduce Motion disables the transitions.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Build log at `/private/tmp/resinroom-live-part-panel-drag-build.log`. Relaunched for manual review.

### Transform reset button (2026-11-06, Claude)

- One small reset icon sits just after the Z field in the top bar, for all three values of the current tool: Move centers on the plate and drops, Rotate goes back to 0°, Scale back to 100%. It shows only when there's something to reset and stays dim until hovered. User asked for it to be small and subtle. It's outside the fixed-width field area, so appearing doesn't shift anything. Uses the existing `resetTransform`. Glyph: an arc landing on a line, drawn as a SwiftUI shape. Not seen on screen by me.
- Reset icon redrawn (2026-11-06, user picked from mocks): thinner line (1.1 units on a 24-unit grid, about 0.55 pt at 12 pt; the first version was 1.6 pt, far heavier), more space between arc and base line, and a solid point turned about 46° to follow the arc, which runs a little further round first.

### One pad under shared pillars (2026-11-06, Claude)

- User saw separate feet under a raised block. Shared-pillar trunks stand on a hex grid at 2 × spacing (8 mm on Light) while pad discs are spacing × 1.5 across (6 mm), so the pad split. My bundling comparison measured pad area, not whether it stayed one piece. Raised flat block on Light: 8 pad pieces at 10 mm or more.
- `SupportRaft.bridged` joins pieces with rows of discs along the shortest links, like a spanning tree. Discs closer than 0.75 of a diameter count as joined; anything further, up to 4 diameters, gets a bridge, so barely-touching discs don't meet at a thin neck. Pieces further apart stay separate, as different parts' pads should.
- Every compared case is now one pad (block 35° and 19.4°, AirPods 35°, keyboard flat and 35°, raised block at 10, 20 and 35 mm, all levels). Resin change at most +0.03 ml in those cases (block 19.4° Light 1.72 to 1.75 ml).
- Reasoning: small separate feet hold the plate less well and can tip under peel forces; PreForm's own text warns that mini rafts on large jobs raise failure risk.

## Transform key guide on one line (Claude, 2026-11-06)

- The bottom-left key guide was 5 rows idle and 8 during a keyboard transform, and pushed the left part panel up. It is now one line: idle shows only the tool key and "Transform" (pressed twice unless the panel is open); during a keyboard transform it shows XYZ Axis, ⇧ Plane, the tool key, 0–9 Value, ↵ Confirm, Esc Cancel, with auto-width key caps and faint separators.

## Steps toggles, hole depth drawing, field focus (Claude, 2026-11-06)

- Hollow and Holes shared one `PartStepsView`, so switching tabs animated the same switch between values. Each panel now has its own view identity (`.id(panel)`), so each toggle belongs to its own panel.
- User thought a 1 mm hollow wall looked 2–3 mm. Measured: the inner shell is exactly 1.00 mm on boxes from 30 to 200 mm, and the print raster (hard edges, 20 µm) agrees (`testOneMillimetreWallPrintsOneMillimetreThick`). The cause was drawing: each hole cuts 1 mm past where it opens into the cavity (a clean-cut margin), and the viewport drew the hole wall that whole length. `HoleCylinder.opening` now marks where the hole meets open space; the drawn wall stops there while the cut keeps its margin. Note: the slice preview (`PlateSlice`, ~0.13 mm anti-aliased pixels counted lit if any coverage) adds about a pixel per edge, so do not measure walls with it.
- Return or Esc in a transform field cleared focus to the window, not the viewport, so viewport-only shortcuts (F, Delete, Duplicate, camera views) did nothing until a click. `NSWindow.focusViewport()` hands focus back to the viewport (the window initial responder) and replaces the bare `makeFirstResponder(nil)` in the toolbar and tab buttons too.

## Key guide back to a stack, compact (Claude, 2026-11-06)

- User preferred the left-aligned vertical stack for corner balance but liked the smaller caps. Before a transform: one row (tool key twice, "Transform"). During a keyboard transform: six rows, XYZ sharing the first, with a fixed 54 pt key column so labels line up; about 120 pt tall instead of about 200.

## One press starts the active tool's keyboard transform (Claude, 2026-11-06)

- The guide said "G G Transform" because a first press only opened the old floating transform panel, which no longer exists (inputs live in the toolbar). Now G/R/S for the tool already in use starts the keyboard transform at once; another tool's key still switches to that tool first. Guide reads "[G] Move", "[R] Rotate", "[S] Scale". `check-transform-shortcuts.swift` updated for the rule, and its stand-in workspace gained the stubs it was missing (it did not compile before).
- G/R/S with nothing selected now pick the tool (no beep) and never start a transform; axis keys still need a selection.
- Guide wording: "⇧ Plane" was unclear. Shift has two jobs in a keyboard transform: Shift+X/Y/Z locks to the other two axes (Shift+Z keeps a part flat on the plate), and holding Shift while moving the mouse gives fine control. Rows now read "X Y Z One axis", "⇧X/Y/Z Other two axes" (not for Rotate) and "⇧ Hold for fine control". Note: in a gizmo drag Shift snaps instead.

## Estimate readout and breakdown (Claude, 2026-11-06)

- Bottom-right estimate was two big icons over small grey numbers, reading like two more camera buttons. Now a small two-row readout: icon column (secondary) with numbers in primary, flush right with the camera toolbar edge. Clicking opens a popover to the left: Parts and Supports resin, layers, height, layer thickness, and the resin profile. The quick Prepare estimate now always runs (it used to stop once a slice existed) so the breakdown is there after slicing; the headline numbers still prefer the sliced values.
- Readout hover: 70% opacity at rest, full on hover or while the popover is open, matching the camera buttons (0.7 to 1, no fade).
- Breakdown always shows a Resin row ("None selected" when no profile is chosen; it was hidden then), and the popover sizes to its content.
- Readout bottom row now shares the key guide line: rows 16 pt like the key caps, 5 pt row spacing like the guide, and the hover backing reaches 5 pt below the 20 pt corner inset instead of lifting the text.

## Resin picker look (Claude, 2026-11-06)

- Top-bar picker: drop icon before the name, 70% opacity at rest and full with a faint backing on hover or while open (matches camera buttons and the estimate readout). With no resin it reads "Choose resin" in the warning colour on a faint tint, with a tooltip explaining that layer and exposure settings then come from the template print file.
- Removed the "/" between printer and resin in the top bar; the resin's drop icon and padding now separate them.

## Resin printer icon (Claude, 2026-11-06)

- Replaced the paper-printer SF Symbol everywhere (Settings tab, Printers empty state and rows, add-printer model list) with our own resin printer: a hood over a short base with plate, rod and vat inside, on a 24-unit grid. `NSImage.resinPrinter(size:lineWidth:)` draws it as a template image (needed for the Settings tab item); `ResinPrinterIcon` wraps it for SwiftUI and follows the interface size.
- Printer icon line 0.5 pt lighter to sit with the system symbols in Settings: 1.1 units on the 24 grid (1.1 pt in the Settings tab), and 0.9 units for the large empty-state icon.
- Readout time is always hours plus two-digit minutes ("0h 45m", "2h 00m", "16h 45m") so its width holds as the estimate changes; resin shows no decimal at 100 mL and above.

## Neutral workspace tabs (Claude, 2026-11-06)

- The selected Prepare/Preview/Monitor tab is neutral now (the shared selected grey, white text) instead of the accent. The accent is kept for the main action on a tab; "Send to printer" stays as it is until it works, since a disabled accent button would look broken. Names and sizes unchanged.

## Eva colour mode (Claude, 2026-11-06)

- Third colour mode "Eva" (Settings > Appearance and the View menu), colours only, after the NERV screens in Evangelion. It uses the dark system appearance; `AppTheme.evaSurface` turns each dark grey into an amber of similar brightness (black stays black, selected/hover/separators glow orange), and `Workspace.viewportColor` gives the 3D view a black sky with a faint amber floor, near-black plate, green grid and orange plate edge. Text, accent (user setting) and warning colours are unchanged.
- Dynamic NSColors resolve once per view and Eva shares Dark's appearance, so the window and Settings rebuild their views when switching into or out of Eva (`.id(mode == .eva)`). Camera survives (kept in `Workspace.cameraState`); open panels reset.
- Renamed Eva to NERV (the palette follows the NERV screens). NERV also turns text and icons orange: `AppTheme.label`, `secondaryLabel` and `tertiaryLabel` (and `textColor`/`secondaryTextColor` for AppKit) are system label colours in Dark and Light and NERV oranges in NERV; each window root sets them as the foreground hierarchy, and every `Color.primary`/`Color.secondary` in App now uses them. System controls (pickers, switches, menus) keep system text.
- Check scripts: `check-transform-fields` and `check-sidebar-resize` compiled slices that my earlier changes broke (focus helper outside the slice, icon code inside it). Moved `NSWindow.focusViewport` into the transform-field slice, the printer icon above `SidebarResizeDrag`, and the sidebar check now takes only the `SidebarResizeDrag` struct. Both pass. Still failing, not from this work: `check-preview-issues` (`PrintPreview.showIssues` gone), `check-printer-selector` (`controlWidth` now needs `fontSize`); `check-adaptive-model`/`check-studio-model` need a model path and `check-printer-camera` a capture file.
- NERV revised: panels and control surfaces are Dark's plain greys again (the amber cast read as an overlay on everything); fills and backgrounds stay neutral and only text and icons are orange. Parts and supports get a warm light in NERV: the shader keeps each pixel's brightness and takes its hue from it (red shadows, orange mid-tones, yellow lit faces; flag in `Uniforms.holes.y`, skipped on painted areas and off-plate parts). The view cube faces and hover use the same idea (`OrientationCubeView.warm`).
- Accent now follows the colour mode (`AppAppearance.accent`): orange in Dark, blue (#007AFF) in Light, yellow (#FFCC00) in NERV. The accent picker is gone from Settings and the stored `interfaceAccent` is cleared.
- Settings tab icons vanished in Light: the NERV text colours were set on the Settings TabView, and its toolbar icons took them resolved for the wrong appearance. `themedText()` is now applied to each tab's content (and the main window root) instead.
- Audit of NERV against Dark/Light: `AppTheme.label`/`secondaryLabel` are now exactly SwiftUI `.primary`/`.secondary` outside NERV (computed, read at view build; views rebuild on entering/leaving NERV), `themedText()` changes nothing outside NERV, and the transform fields use `.labelColor` again outside NERV (they had become pure white). Surfaces, separators and fills are the original greys; viewport colours, warm light and cube tint only run in NERV. Per-frame cost outside NERV is a UserDefaults read and an untaken shader branch. Intended differences: Light's accent is blue, and a custom accent is gone.
- Colour mode is stored when chosen (`AppTheme.mode`, set by `AppearanceSettings`) and the 3D view colours are built once per change (`AppTheme.viewportPalette`); drawing reads stored values only, no UserDefaults lookups per frame (this also removes the older per-frame read of saved `viewportColors`). Same colours in every mode. `check-transform-fields` slice now starts at `AppAppearance`.

### View cube lighting palette (2026-11-06, Codex)

- Neutralized the view cube's top and bottom face tints while retaining their approximate brightness and the existing face shading. The cube redraws when switching to or from NERV, where it still uses the warm palette to match the scene.
- Arm64 Release `bash Scripts/build.sh` and `git diff --check` passed. Relaunched for visual review. Build log at `/private/tmp/resinroom-neutral-view-cube-build.log`.

### Deeper orange NERV geometry (2026-11-06, Codex)

- Shifted the NERV model and support lighting toward deeper orange to match the view cube more closely, with a small reduction in brightness. Dark and Light retain their neutral lighting.
- The offscreen Metal shader check, arm64 Release `bash Scripts/build.sh`, and `git diff --check` passed. Relaunched for visual comparison. Logs at `/private/tmp/resinroom-nerv-orange-shader.log` and `/private/tmp/resinroom-nerv-orange-build.log`.
- Settings tabs: the native Settings toolbar always draws its selection in the system accent, so Settings now has its own tab row (`SettingsRootView`): icon over label, rounded backing, selected tab in the colour mode's accent. Remembers the last tab (`settingsTab`); the window title follows the tab.

## Preview redesign (Claude, 2026-11-06)

- Preview now matches Prepare. Left panel is flat with small uppercase headers (no cards): ESTIMATE as three side-by-side numbers (time, resin, cost; cost opens a small resin-price field), ISSUES with a count and flat rows, LAYER n for the current layer, and Job and screen details folded at the bottom for opened print files. View modes sit in a Prepare-style tool strip above the views, with previous/next issue and an Issue marks toggle on its right (replacing the floating pill and the Show/Hide issues button).
- The bottom scrubber is replaced by `LayerRail`, a vertical slider on the right edge: up is higher, accent fill below the handle, issue ticks beside the track, up/down buttons carry the next/previous layer shortcuts, and a label on the handle shows layer, total and height; clicking it opens a field to type a layer. Removed `PreviewDetailsSection`.
- `check-preview-issues` still fails, as before this change: it tests `showIssues`, `islandRegions` and `binaryImage`, removed in a80eb50. Needs rewriting against the current Preview.
- Preview follow-ups: the slice view frames what is on the plate (parts and supports footprint for a plate, lit pixels for an opened file, `PrintPreview.contentRect`) with a margin of 12% of the larger side, at least 4 mm, instead of the whole plate. The tool strip floats over the views so they, the split divider and the layer slider run to the top. Up and down arrows are now the default next/previous layer keys. The slider label shows only the layer number. Split view has two modes to compare, stacked (default) and side by side; keep one once chosen.
- Resin cost: `ResinPrices` holds Anycubic US store prices per 1 kg bottle for every P1 resin name (checked 6 Nov 2026, current listed prices; ABS-Like V2 uses 2.0, Standard Resin+ uses Standard, Water Wash Resin+ is the 5 kg price per kg, DIY Color Mixing is the EU listing). Cost = volume x 1.1 g/mL x price per kg. Preview prices the plate resin (or an opened file's resin via the loaded profiles); clicking Cost lets you enter your own price per resin (`resinPriceOverrides`) or go back to the store price. Test checks every installed P1 resin has a price. Update prices about twice a year.
- Sharp slice: the plate-wide preview slice stays coarse (1664 x 640, about 0.13 mm) for speed and checks, and the shown layer is also rendered sharply for just the zoomed area (`PrintPreview.detailImage`/`detailRect`): re-sliced at up to 2400 px across (never finer than 0.017 mm) with `PlateSlice.detail`, or cut from the full-resolution layer of an opened file (`LayerRaster.region`). Islands stay red. About 10 ms per layer for a 42 x 32 mm area. `PlateRaster` gained `centerX`/`centerY` (zero for the LCD, so export is unchanged); `testOffCentreRasterShowsTheRightPartOfThePlate` covers it.
- Scrolling over the slice view steps layers (`LayerScroll`), following the system scroll direction.
- Preview scrubbing in real time: each layer change now draws only the coarse slice (about 0.5 ms on a simple plate) so both views follow scrolling and dragging. Island check, red marks and the sharp area run once the layer has not changed for 0.12 s (`scheduleSettle`/`settle`, cancelled by the next change; `settledIndex` keeps the sharp image to its own layer). The sharp image is opaque grey straight from the layer bytes (no per-pixel pass, and no coarse halo showing through); the coarse image keeps transparency because the 3D cut face discards unlit pixels by alpha. Split view is side by side only (stacked removed).

- 2026-11-06 (Claude): Sidebar edges in Preview and Printer now sit flush like Prepare (no 2 px of black past the line). Divider lines keep their colour while dragged. Double-click a sidebar edge to return to its default width (Prepare 260, Preview/Printer 280). Preview split uses a custom side-by-side divider (`SideBySideSplit`, fraction in `previewSplitFraction`); double-click splits it evenly.
- 2026-11-06 (Claude): Fixed the collapsed sidebar rail not opening on click. The double-tap gesture added in 22fbb25 is gone; double-click now reads the mouse event's click count inside the existing drag, and the press-state reset is deferred so the drag's end handler always sees the drag. Slice scroll-to-step now checks the pointer against the slice's own NSView on each scroll (`LayerScrollArea`), so scrolling over the 3D view zooms again.
- 2026-11-06 (Claude): The custom SwiftUI split (`SideBySideSplit`, 22fbb25) stopped the whole Preview page and the header tabs from taking clicks (confirmed by debug logging and an A/B with the system split). Back to `HSplitView`; double-click on its line now goes through `SplitDoubleClickReset`, an AppKit click recognizer on the underlying NSSplitView that only acts on the divider. Do not replace the Preview split with a SwiftUI-drawn one.
- 2026-11-06 (Claude): Preview split double-click now resizes, lays out and redraws the 3D view inside one CATransaction, so the old picture no longer shows stretched for a frame.
- 2026-11-06 (Claude): Scrolling over the Preview slice now steps layers in the opposite direction (user preference).
- 2026-11-06 (Claude): Preview slice stays sharp while scrubbing: the fast pass now makes the sharp zoomed area too (`sharpLayer`, shared with the settled pass), latest layer only, and shows the newest finished layer even if the slider moved on. Islands (red) still wait for the 120 ms pause.
- 2026-11-06 (Claude): Header action buttons (Auto-Prepare, Send to printer, camera) now use `panelBackground`, the same fill as the tool strip buttons, instead of `subtleSurface`.
- 2026-11-06 (Claude): Prepare checks plan agreed with the user: drop the Preview tab and the black-and-white slice view; surface checks in Prepare (layer bar with issue ticks, marks on the model while editing, callouts on hover and at the cut, edge/empty-layer/part callouts, summary chip, Send shows a check sheet only when issues remain, print files open in Prepare). Step 1 landed: Prepare slices the plate in the background 0.4 s after each change; `LayerBar` (App/LayerBar.swift) sits right of the 3D view, always present, no arrows; dragging below the top cuts the model live (`PrintPreview.cutActive`/`setCut`); label shows only on hover/drag/key step; ticks snap within 4 px; scroll over the bar steps layers; arrow keys step layers when the 3D view has focus; Escape or a click on the model lifts the cut. Editing, the part inspector and the transform guide wait while cut.
- 2026-11-06 (Claude): Step 2: `PlateChecks` (App/PlateChecks.swift) turns parts, support diagnostics and sliced-layer findings into `PlateCheck`s (kind, title, advice, layers, model-space point, part). Edge and empty-layer findings in consecutive layers merge into one check. Layer checks count only when the slice matches `plateRevision`. Prepare shows an issues chip above the estimate readout ("Checking…", "No issues", "3 issues", "Issue 2 of 3"); click steps to the next (layer checks cut there, part checks select the part), Shift-click goes back. Layer bar ticks come from the same checks.
- 2026-11-06 (Claude): Step 3: `IssueMarksOverlay` in the 3D view draws checks that have a point (islands, support starts, unreached undersides) as dots on the model, placed in `present()` with the frame so they stay glued while orbiting. Hover shows a callout (title, layer, advice); click goes to the issue like the chip. When cut at a mark's layer the dot becomes an X with its callout open; marks above the cut hide.
- 2026-11-06 (Claude): Step 4: checks without a point show in context at the cut. Screen-edge checks light up the plate edges the footprint reaches (from `contentRect`; all four if unknown) at the cut height; empty layers draw a dashed plate outline at the cut height; both open their callout there (`IssueMark.outline`/`anchor`, `IssueMarksOverlay.cutHeight`). Part checks (outside the build area, mesh needs review) show a warning icon and the reason under the part in Objects, replacing the old outside-only icon.
- 2026-11-06 (Claude): Step 5: File > Export Print File now goes through `Workspace.requestExport()`. Prepare exports straight away when checks are done and clean; otherwise it shows a check sheet with time, resin, cost and each remaining check (click one to go to it; Review goes to the first; Export Anyway continues to the usual export dialog). Sending to the printer is not built yet; the same sheet is meant to front it. `ResinCost` (in PlateChecks.swift) is the shared price lookup.
- 2026-11-06 (Claude): Step 6: Preview tab removed (`WorkspaceTab` is Prepare / Monitor). Deleted `PrintPreviewView`, `PreviewIssueRow`, `LayerRail`, `SplitDoubleClickReset` and `Scripts/check-preview-issues.swift`. `PrintPreview` stays as the slicing/checking model. The cut face now draws the sharp slice over the zoomed area (shader mode 5; the coarse face is discarded inside that area, `u.brush` carries the area). Opened print files (File > Open Print File) show read-only in Prepare: parts hidden, the file layer as the cut face at its height (`fileLayerTops`), banner with Close (Escape), sidebar and tool strip disabled. Cost moved into the Prepare readout (third row) with the resin price editor in the breakdown popover (`ResinCost`). After an export Prepare shows "Exported <name>" instead of switching tabs; unused export-tracking state removed. Layer shortcuts group renamed "Layers". Review issues in the Auto-Prepare result focuses the first check. Leftover: `PrintPreview` still keeps per-layer fields only the old page read (`currentIssues`, `litPixels`, `currentIslandLocations`, `warningLayers`) inside its render pipeline; prune when next touching it.
- 2026-11-06 (Claude): Prepare follow-ups: the layer bar is always present so the 3D view keeps its size (greyed, no handle, not interactive until something is sliced); no layer/height label; below-the-cut fill is light grey, the dot white, yellow on a layer with an issue. The issues count is now the first row of the readout grid with the warning icon in the icon column (hidden when there are no issues); click steps, Shift-click goes back; the other rows open the breakdown. Send to printer is in the Prepare header next to Auto-Prepare, accented; it runs the checks and ends in exporting a print file until Wi-Fi sending is built.
- 2026-11-06 (Claude): Removed the issues row from the Prepare readout (user: the layer bar ticks and marks already show warnings). Issue stepping state (`focusedCheckID`, `goToCheck`) removed; marks, the export sheet and Review issues still go to a check via `focus`.
- 2026-11-06 (Claude): Layer bar issues now tint the track itself (option C from the mock): each check is a 4 pt wide segment over its layer range (at least 6 pt tall), red over yellow, drawn above the below-the-cut fill. Side ticks removed.
- 2026-11-06 (Claude): Prepare readout order is cost, resin, time. The export dialog now opens with the selected printer name and the resin (`exportPrint(printer:)`).
- 2026-11-06 (Claude): The Prepare readout is one click target (tap on the padded block, not per row), so gaps between icons and numbers open the breakdown too.
- 2026-11-06 (Claude): Layer bar dot is grey at rest (top, no cut), white on hover or while cut, yellow on an issue layer.
- 2026-11-06 (Claude): Prepare tool strip has 12 pt at both ends (was 12/22); the header's right end matches (12 pt) so Auto-Prepare/Send line up with the strip buttons (`toolbarEdgeInset`).
- 2026-11-06 (Claude): Checks with a point (islands, support problems) are now linked to the part whose bounds contain them (1 mm slack), so the part's row in Objects shows them too: the title, or "N issues", in red/yellow under the name, and a warning icon that goes to the first issue (tooltip lists them). Empty-layer and screen-edge checks stay plate-level.
- 2026-11-06 (Claude): Objects row clicks select immediately: the row had `onTapGesture(count: 2)` plus a single tap, which made SwiftUI hold every single click for the double-click interval. Now one tap handler; `NSApp.currentEvent.clickCount >= 2` starts a rename.
- 2026-11-06 (Claude): Opening a file from the Dock or Finder no longer makes the window flash: SwiftUI re-presents the window for each external open, and the window played its open (scale) animation. `WindowDragArea` sets `window.animationBehavior = .none`. Verified with a window-list watcher (no size changes, dialog appears) both with the app running and from a cold start. Note: `.handlesExternalEvents(matching: [])` on the scene stopped the flash but left a cold-start open with no window; do not use it.
- 2026-11-06 (Claude): The 3D view redraws synchronously when its size changes (`ViewportView.setFrameSize`), so opening/collapsing a sidebar no longer shows the old picture stretched until the next frame (the view is paused and only draws on request; presentsWithTransaction keeps the redraw in the same screen update).
- 2026-11-07 (Claude): Save-changes prompt is now our own dialog (`App/SaveChangesDialog.swift`): no app icon, "Save changes to <name>?" / "Your changes will be lost if you don’t save them.", full-width Save in the colour mode's accent, then Don’t Save (⌘D) and Cancel (Esc). Save actually saves before quitting (`terminateLater`) or opening another project, and stops if the save is cancelled or fails. Replaces the "Discard unsaved changes?" alert.
- 2026-11-07 (Claude): Save-changes dialog: no title-bar gap at the top (`safeAreaRegions = []`, even 20 pt padding) and centred on the app window when quitting.
- 2026-11-07 (Claude): Save-changes dialog is centred on the app window for real: `runModal(for:)` calls `center()`, which put it a third of the way down the screen; `CenteredPanel` overrides `center()` to use the app window.
- 2026-11-07 (Claude): Save-changes dialog (quit): the app window dims (40% black wash inside the window frame view, clipped by its corners) while it's up, and the dialog can't be dragged.
- 2026-11-07 (Claude): Header redesign; Monitor tab removed (`DeviceView.swift` deleted, `WorkspaceTab` gone). Left: printer selector, resin. Right: `HeaderSendControl` is "Send to printer" while the printer is free and becomes the status (Printing % · time left, Paused, Finished · job, Print failed · layer) while there's a print to watch; amber/red/green outline only for alerts/failure/unseen finish. Send is dimmed-but-clickable when it can't send: printer reasons open the printer selector menu (`PrinterStore.openMenu`), plate reasons and "Wi-Fi sending isn't available yet (use ⌘E)" only explain in the tooltip. Clicking the status opens `PrinterStatusPopover`: alerts on top (expand, Dismiss), failure box, camera, job progress/times, Pause/Resume/Stop (Stop confirms) or Done, "Printer settings…". `PrinterStatusModel` (owned by `PrinterStore`) derives status from `PrinterLink`, keeps a finished/failed print until seen (closing the popover or sending marks it; seen task ids in `printers.seenOutcomes`), and alerts = warning notices since the job started. Finished/failed detection from printer state strings is a guess until checked against the P1. Auto-Prepare moved into the tool strip. TEMPORARY: `PrinterStateDebugSwitcher` at the bottom of Objects picks made-up states (no printer contact); delete it with `PrinterStatusModel.DebugState` once the design is settled. `check-project-loading` stand-ins updated for the save dialog.
- 2026-11-07 (Claude): Resin chip in the header is the same height (40 pt + size extra) and corner radius as the printer selector and Send.
- 2026-11-07 (Claude): Header button shows the next step instead of a greyed Send: no button without a printer (the selector already says Add printer), grey "Connect printer" when not connected (connects directly; in debug it only switches to the Connecting state), dimmed "Connecting…" with a spinner, orange "Send to printer" when connected (for now still ends in saving a print file; dimmed with the reason in the tooltip only for plate problems). Removed the printer-menu trigger (`PrinterStore.openMenu`).
- 2026-11-07 (Claude): "Connect printer" uses the plug icon and stays "Connecting…" through the link's retries (same as the selector's "Reconnecting…"); once it gives up (3 failures, `isOffline`) the button returns to "Connect printer" and the viewport shows "Failed to connect to printer" for 4 s (`PrinterStatusModel.connectionGaveUp`, once per give-up; the quiet once-a-minute background checks after that don't flip the button or repeat the toast). `Workspace.Notice` takes a duration.
- 2026-11-07 (Claude): With no printer, the selector shows "Add printer" in full, without the dot, in the same yellow as "Choose resin" (unfilled must-haves are yellow); width now follows what it shows, including debug stand-ins (`NativePrinterSelector.width`). With a printer connected but no resin, Send is dimmed with the tooltip "Choose resin", and clicking it opens the resin picker (`Workspace.resinPickerRequest`).
- 2026-11-07 (Claude): "Connect printer" uses a drawn diagonal two-plug icon (`PlugGlyph`, from the mockup). Clicking "Connecting…" stops trying (`store.disconnect()`; in debug, back to Not connected) and the button returns to "Connect printer".
- 2026-11-07 (Claude): "Add printer" (no printer) now matches "Choose resin": 13 pt yellow text, the Settings printer icon (`resinPrinter`) before it and a chevron after. A chosen printer keeps the larger name with the status dot.
- 2026-11-07 (Claude): Printer popover camera keeps its full-width 16:9 size; expanding alerts makes the popover taller instead of shrinking the camera.
- 2026-11-07 (Claude): Printer selector is now a SwiftUI button with a popover (arrow, panel background) like the resin picker and printer status, replacing the native `NSPopUpButton` menu (`NativePrinterSelector`, `PrinterSelectorCell`, `PrinterSelectorButton` and `Scripts/check-printer-selector.swift` deleted; that check was already failing). Same contents and actions: one row per printer with a check on the selected one and its status (Connecting…/Offline/Idle…), clicking another row uses it (connecting if it was set to), a Connect/Disconnect button per row, then Manage printers…. Header label unchanged: name + status dot, or yellow "Add printer" with the printer icon.
- 2026-11-07 (Claude): Printer alerts can't be dismissed: every alert stays in the popover for the whole print, and the amber/red outline stays while any are present. No seen state.
- 2026-11-07 (Claude): Printer selector popover has no Connect button (the header's "Connect printer" does that); the printer in use still shows Disconnect while connected or connecting.
- 2026-11-07 (Claude): Picking a printer in the selector popover connects to it right away (was: only if it had been left connected); adding a printer already connected. The header button shows "Connecting…" while it tries.
- 2026-11-07 (Claude): Printer selector popover has no Disconnect either: rows only pick a printer. Disconnect remains in Settings › Printers; stopping a connection attempt is clicking "Connecting…".
- 2026-11-07 (Claude): Printer connection gives up sooner: each attempt times out after 8 s (was 20 s) and retries wait 2 s then 4 s (was 5 s, 15 s), so three failed tries take at most about 30 s (was about 80 s); the quiet once-a-minute checks afterwards are unchanged. Quitting now disconnects cleanly (MQTT disconnect on `willTerminate`) without clearing auto-connect, so the next launch still reconnects.
- 2026-11-07 (Claude): Always connected, like Bambu: the selected printer is connected to at launch and on selection and retried in the background (2 s, 4 s, then every 10 s) until it answers; `PrinterConfig.autoConnect` removed (no remembered disconnect). Settings' Disconnect lasts until relaunch or reselecting. The Connect printer button, its plug icon and the "Failed to connect" toast are gone. The right-hand button is grey now (no orange): green dot + "Send to printer" when connected, hollow dot + "Printer offline" otherwise (click tries now; in debug it only switches state), "Connecting…" with a spinner during the first quick tries (not clickable; later background tries don't flip it, to avoid flicker). The printer selector lost its status dot; the connection shows on that button instead.
- 2026-11-07 (Claude): Printer selector popover fits its content (min 180 pt, `fixedSize`) instead of a fixed 280 pt, and its rows use a 10 pt radius with a 6 pt inset so their corners are concentric with the popover's.
- 2026-11-07 (Claude): Printer popover camera is a toggle: off by default, click to turn on (spinner "Connecting to camera…" until the first frame, then "Live"), click again to turn off; an error shows with "Click to try again". The choice is remembered (`printerCameraOn`) and the camera starts when the popover opens if it was left on; it always stops when the popover closes. Debug states fake off → connecting (1.2 s) → on. New Sending state (`Activity.sending`, debug only until Wi-Fi upload exists): header shows "Sending" with a bar and %, popover shows bytes sent of total, time left and Cancel, no camera. "Printer offline" is now a plain status, not a button: the app keeps checking every 10 s, so turning the printer on is enough.
- 2026-11-07 (Claude): Auto-Prepare sits at the far right of the tool strip; with a selection, a thin divider separates it from the center/drop/arrange buttons.
- 2026-11-07 (Claude): No "Connecting…" state anywhere in the header: anything short of connected shows "Printer offline" while the app keeps trying in the background (`PrinterStatus.Connection` is noPrinter/offline/online; debug Connecting state removed). Auto-Prepare is an icon-only strip button (wand) with its name in the tooltip.
- 2026-11-07 (Claude): Settings › Printers shows connection details for the selected printer (`PrinterConnectionDetails`): what it's doing (Connected / Trying to connect… / Not answering, trying again by itself / Not trying), tries since the last connect, last try time, a live "next try in N s", the last error, and the six most recent printer messages with times (selectable). `PrinterLink` publishes `attempts`, `lastAttempt`, `nextAttempt`, `lastError`. While not connected there's a Try now button next to Disconnect. The header still only says "Printer offline". Footer text updated (no Preview/Monitor).
- 2026-11-07 (Claude): Interface is greyscale; colour means status (green/amber/red, yellow for missing must-haves) and the 3D selection. The main button style is now `SurfaceButtonStyle(selected:true, primary:true)`: light fill with black text in Dark/NERV, near-black with white text in Light (`AppTheme.primaryFill/Hover/Pressed/Label`); used by the save dialog's Save and the popover's Resume. Settings' selected tab is the label colour instead of the accent. The per-mode accent (`AppAppearance.accent`, `interfaceAccent`) now only drives the 3D selection outline and drag box; `accentForeground` removed. System prominent buttons (Import units, printer sheet Add/Save) were already grey through `.tint(controlTint)`.
- 2026-11-07 (Claude): The build plate's FRONT label and front-edge mark are neutral in Dark (0.62 grey) and Light (0.22 grey), a step stronger than the grid, via a "front" entry in the viewport palette (`AppTheme.plateFrontLinear`); NERV has no entry and keeps its yellow accent. The accent is now only the selection in Dark and Light.
- 2026-11-07 (Claude): Fix: the FRONT label (shader mode 4) still used the accent; it now uses the same neutral as the edge mark. Light mode's front colour is near-black (0.05), Dark's light grey (0.72); NERV unchanged (yellow).
- 2026-11-07 (Claude): The plate's front-edge mark is about 2 px wide (was 1 px), so the near-black mark shows on Light's pale plate at grazing angles.
- 2026-11-07 (Claude): Removed the red/green/blue axis lines at the plate origin (and their buffer). The orientation cube, the transform gizmo and the FRONT mark already show direction.
- 2026-11-07 (Claude): Turning a part about Z keeps its supports instead of hiding and replanning them. New `SupportPlacement` (shift + turn about Z around the cached part position, with apply/unapply/matrix) replaces the plain translation on cache entries, mesh instances and `SupportEditing.PlacedPlan` (`stored`/`display`); renderer, x-ray, outline and thumbnail use its matrix, and support picking/add/remove map through it. `Request.placement(from:)` accepts an XY move as before, or for a single part with no nearby obstacles, any change whose linear part is a pure rotation about Z (and same Z height); tilts, scale and groups still replan. Test `testTurningAboutZKeepsSupportsAndPlacesThemWithThePart` (upright and on its side). Slicing still plans supports itself in the background, as before.
- 2026-11-08 (Claude): Rotate and scale drop parts back to the plate: `BuildPlate.settleOnPlate` runs after a gizmo/keyboard transform, a typed value, and rotate/scale reset. Each part that was resting on the plate before the change (lowest vertex at or under 0.01 mm) and whose rotation or scale changed goes down to it, by real vertices. Move-only changes never drop, and a part already lifted off the plate (with Move) keeps its height. A Z turn is left alone when the gap is only rounding noise (under 0.001 mm), and the support cache allows 0.001 mm of Z drift so it still reuses supports.
- 2026-11-08 (Claude): While cut at a layer, the bottom-left key guide shows "Layer 112 / 540 · 5.60 mm" (counted from 1, height from the plate) with the layer keys: the configured step shortcuts (↑ ↓ by default) and Esc (Exit layer view, or Close file for an opened print file). `LayerKeyGuide` shares `KeyHint` with the tool guide. Dragging the layer bar hands focus to the 3D view on release so those keys work straight away.
- 2026-11-08 (Claude): The layer line in the bottom-left guide is grey like the rest of that corner.
- 2026-11-08 (Claude): Removed the slice height from the layer guide; the corner reads "Layer 112 / 540" only. `PrintPreview.height(of:)` deleted as unused.
- 2026-11-08 (Claude): In layer view, Shift+Up/Down jump to the start of the nearest issue above/below (`PlateChecks.issueLayer`; going down from inside a run of layers lands on its start first; no issue that way does nothing). New remappable shortcuts `nextIssue`/`previousIssue` under Layers. The corner guide shows them as "Next issue" only when the plate has layer issues.
- 2026-11-08 (Claude): The issue-jump hint in the corner guide reads "Next/Prev issue".
- 2026-11-08 (Claude): The issue-jump hint in the corner guide reads "Jump to issue".
- 2026-11-08 (Claude): Objects rows show issues as a pill on the name line (icon + count, red if any is an error, amber otherwise), replacing the extra text line and the warning icon, so rows keep their height. Hover lists each issue with its layer; each click goes to the next issue, wrapping (`issueCursor`).
- 2026-11-08 (Claude): Settings › Printers: connection details are behind a collapsed "Connection details" disclosure, so nothing live moves unless it's opened.
- 2026-11-08 (Claude): Issue text moved from the floating callout to a bar docked at the bottom centre of the 3D view (`IssueBar`): status dot, title, advice, "1 of 6" and up/down arrows that step through every issue on the plate, going to its layer. Shift+Up/Down now step the same way (`PlateChecks.stepped`, replacing `issueLayer`). The bar shows on any layer with an issue (picked one, else the worst) and whenever a mark is hovered, which highlights that mark. Marks at the cut are a ring and dot instead of an X, so the spot stays visible; the active one is larger and tinted. New remappable `toggleIssueMarks` (H) hides marks in layer view, resetting on leaving it; its hint shows on issue layers or while hidden. Toasts and busy messages sit above the bar. Advice no longer repeats the layer for islands. Visual result not checked by me (no screen capture).
- 2026-11-08 (Claude): Reworked the issue bar after review: text shows only while hovering a mark (`IssueHoverText`, bottom centre, as wide as its text, max 300 pt), never opens by itself, and has no count or arrows. Marks at the cut are an open X with a clear centre instead of the ring and dot; edge and empty-layer issues get an X at their anchor so they can be hovered. Shift+Up/Down are back to jumping between layers with issues (`PlateChecks.issueLayer`). H to hide marks stays.
- 2026-11-08 (Claude): Issue callouts are back beside their mark, opening only on hover (nothing opens by itself at the cut); the bottom-centre text is gone. Dots and X marks no longer have a black border.
- 2026-11-08 (Claude): Issue callouts restyled: status dot, white title without the layer, grey advice, rounded card as wide as its text, still beside the hovered mark.
- 2026-11-08 (Claude): Issue marks at the cut are a small dot in a soft see-through halo instead of an open X. Hovering scales a mark up and adds a white edge (dots and halos alike). The callout loses its status dot (the mark carries the colour) and is smaller.
- 2026-11-08 (Claude): The hovered issue mark draws on top of its neighbours, and stays the one under the pointer where marks overlap.
- 2026-11-08 (Claude): Parts off the plate no longer stop slicing: `Workspace.onPlateObjects` (a part even partly off is left out) goes to the slice and estimates, the part gets a hoverable mark ("Off the plate" / "Too big for the plate") and its Objects row says so, Send is dimmed with the reason and Export Anyway is hidden. Support warnings left the Supports panel: suction cups and the big flat area are now marks (`Diagnostics.largestFlatPoint`, `AdaptiveSupportAnalysis.largestFlat`; the 200 mm² threshold is still unverified against prints), and weak supports, leftover overhang and unbuildable supports are part-level `SupportReport.notices`. The Objects pill counts kinds of problem and opens a popover listing them all ("44 spots", "Layer 212"); rows with a place go there. Replaces click-to-cycle. Headless tests cover the core; the app behaviour was not checked by me.
- 2026-11-08 (Claude): Off-plate parts have no mark on the model. The whole part is tinted the status red, always, and its row in the pill popover selects it and frames the camera on it (`PlateCheck.Kind.offPlate`). Colour of the tint not checked by me.
- 2026-11-08 (Claude): The big flat area issue is now "Large area starts at once" (it measures area added in one layer, not layer size). Auto-prepare compares refined orientations by peak layer area in mm² instead of peak relative to footprint. On the calibration block this keeps the same orientation (851 mm² peak vs 600 flat): only the 12 best cheap-scored of 72 candidates are refined, and the low-peak ones (flat 600 at rank 44, a 20° tilt at 638 mm² rank 52, 47 mm tall) never reach that step. Widening the search and weighting peak area more waits on a test print comparing flat, 20° and auto.
- 2026-11-08 (Claude): Auto-Prepare leaves slice view first, the same as pressing Esc.
- 2026-11-08 (Claude): Shift+Up/Down work from the whole model too, cutting at the nearest issue (up starts from the bottom, down from the top; `PlateChecks.jumpToIssue`). The View menu lists Next/Previous Layer and Next/Previous Issue with their shortcuts; Appearance is gone from it (still in Settings).
- 2026-11-08 (Claude): View menu layer and issue items are always enabled. Their disabled state never updated because the commands struct does not observe the preview; with nothing sliced they do nothing.
- 2026-11-08 (Claude): View menu has a divider between Previous Issue and Enter Full Screen.
- 2026-11-08 (Claude): Layer and issue commands are named by direction in the View menu and Settings: Layer Up/Down, Issue Above/Below.
- 2026-11-08 (Claude): Importing a model leaves slice view, the same as pressing Esc (`Workspace.importCount`).
- 2026-11-08 (Claude): Island faces at the cut are dark red instead of pink so the red mark reads on them; red halos are slightly stronger. Trying this before a lighter pink (option B); colour not checked by me.
- 2026-11-08 (Claude): Island faces at the cut tried as a lighter pink in place of dark red, with the red halo back to its normal strength.
- 2026-11-08 (Claude): Layers the background check already found islands on are tinted on their first render instead of after the settle pause, so stepping onto one no longer flashes (`PrintPreview.detailImage` shared by both passes). Island pink is slightly darker. A layer not yet reached by the background check still tints after settling.
- 2026-11-08 (Claude): Island faces at the cut set to shader red (0.83, 0, 0), aiming for about 220, 54, 54 on screen.
- 2026-11-08 (Claude): Island faces at the cut are Wine: sRGB 95, 28, 38, shader linear (0.114, 0.0116, 0.0194). The drawable is sRGB, so shader values convert directly; screenshots read higher because they are in Display P3, not because of any lighting lift.
- 2026-11-08 (Claude): The issue pill in Objects brightens on hover and while its popover is open.
- 2026-11-08 (Claude): Empty-layer and screen-edge issues now belong to a part (the one spanning that height; for the edge, the one reaching nearest it), so they appear in the Objects pill. Issue marks and transform overlays clip to the 3D view; AppKit no longer clips views to bounds by default, so they were drawing over the panels.
- 2026-11-08 (Claude): In Dark, the selection outline is soft white (sRGB 0.81, 0.81, 0.83) instead of the accent. Light and NERV are unchanged.
- 2026-11-08 (Claude): The Edit menu no longer shows the items macOS adds (Writing Tools, AutoFill, Dictation, Emoji & Symbols): `EditMenuCleanup` removes them whenever the menu gains items. Relies on English titles for Writing Tools and AutoFill.
- 2026-11-08 (Claude): Settings › Appearance: colour mode and interface size are rows of preview cards (`VisualChoice`) instead of radio buttons, with a tiny app in each mode's colours and an Objects row at each size. Dark and Small are marked (Default).
- 2026-11-08 (Claude): Settings › Appearance cards replaced with something smaller: colour mode is a row of small thumbnails, interface size is a segmented control of three As. Hovering an A shows its name, with Small marked (Default).
- 2026-11-08 (Claude): The NERV colour mode is labelled Nerv in Settings.
- 2026-11-08 (Claude): Colour mode thumbnails are a selected cube on the plate drawn from each mode's real palette (96 by 64), with Default under Dark. `EditMenuCleanup` now starts before launch finishes, turns Dictation and Emoji off through defaults, and prunes after each event-loop pass and before a menu opens, so the system items should not flash.
- 2026-11-08 (Claude): Settings has a Navigation tab: mouse control presets (Blender default and unchanged, Fusion, Rhino, Alias, Cinema 4D, Maya, 3ds Max, SolidWorks; `NavigationPreset` in core, bindings tested) plus Rotate around cursor and Invert scroll zoom (`NavigationSettings`). The viewport handles left, right and middle buttons through one path. Option-left drag still navigates in every preset, and Option-middle view snapping stays Blender only. Preset bindings written from memory of each app; none tried with a real mouse by me.
- 2026-11-08 (Claude): SolidWorks sits between Rhino and Alias in the Navigation list.
- 2026-11-08 (Claude): Added a Plasticity navigation preset (middle to orbit, right to pan) as the second row, and moved SolidWorks above Rhino.
- 2026-11-08 (Claude): The pre-print check dialog says Send/Send Anyway/Ready to send when opened from the Send button, and Export wording from the File menu (`Workspace.exportIsSend`). Send still ends in saving a print file until Wi-Fi sending exists.
- 2026-11-08 (Claude): The pre-print check dialog groups issues like the Objects pill (`PlateChecks.grouped`), counting kinds of problem. The export alert now waits for the check sheet to finish dismissing, and never runs inside a SwiftUI update; a modal alert during dismissal is the likely reason Send stopped opening the dialog after cancelling. Not reproduced by me.
- 2026-11-08 (Claude): Check dialog buttons restyled for legibility: light main button as in the save dialog, solid grey secondary buttons with bright text.
- 2026-11-08 (Claude): In the check dialog, Cancel is plain text with a hover backing.
- 2026-11-08 (Claude): In the check dialog, Cancel sits at the far left.
- 2026-11-08 (Claude): Import, Add/Edit printer and the part tool Cancel/OK use the check dialog buttons (`DialogActionButton`): Cancel plain text on the far left, main action light on the right. Remove Printer is red text beside Save.
- 2026-11-08 (Claude): Remove Printer turns red with black text on hover.
- 2026-11-08 (Claude): Add printer: the Change button uses the solid grey dialog style. Printer addresses must have four dotted parts; `IPv4Address` alone accepted shorthand like "1".
- 2026-11-08 (Claude): Confirm buttons have a clearer hover: Dark rests at 222, hovers at 255, presses at 195; Light hovers at 70.
- 2026-11-08 (Claude): Dark confirm buttons rest at 235 and press at 204; hover stays pure white.
- 2026-11-08 (Claude): Light confirm buttons hover at 60.
- 2026-11-08 (Claude): In Nerv, confirm buttons are the theme yellow (240, 190, 0; hover 255, 212, 40; pressed 205, 160, 0) and second-choice dialog buttons like Send Anyway are dark amber. Dark and Light are unchanged.
- 2026-11-08 (Claude): The price row in the bottom-right summary is hidden until a resin is chosen.
- 2026-11-08 (Claude): The summary popover no longer selects the price field when it opens (`PopoverFocusHolder` takes initial focus).
- 2026-11-08 (Claude): The header printer selector looks the same chosen or empty apart from the yellow: printer icon, 13 pt name, chevron, matching the resin selector.
- 2026-11-08 (Claude): The chosen resin in the header is full brightness, matching the printer selector.
- 2026-11-08 (Claude): A new project starts with the last resin chosen (`lastResin` default); saved projects keep their own. The temporary debug switcher has "No printer, no resin", which clears the current resin; the remembered one returns next launch.
- 2026-11-08 (Claude): Support defaults changed after comparing with Photon Workshop and PreForm on a 30 mm cube: tip length 2.0 mm (was 1.2), pad-to-part gap 4.5 mm (was 5), so 5.5 mm total height below the part. Applies to all presets; not yet print tested. Tests that pinned the old 6 mm lift were updated.
- 2026-11-08 (Claude): Support bases have a smooth outline that follows the part (`SupportRaft.smoothed`, alpha 12 mm: outer pillars joined by straight rows of discs, so the slicer and mesh code are unchanged), replacing the scalloped edge. Pillars are thicker and uniform: 1.2 / 1.5 / 1.6 mm for Light / Medium / Heavy, with reinforced ones at 2.1 and 2.24 mm in Medium and Heavy; the 0.8 scale on ordinary supports is gone. Support resin on a 30 mm cube rose to 1.53 / 2.10 / 2.81 mL. Not print tested. Auto-prepare footprint margin grows slightly with the wider pad. The even perimeter row of tips is a planned follow-up.
- 2026-11-08 (Claude): Flat undersides (within about 11 degrees of level, large enough to matter) get an even row of tips about 0.5 mm inside each edge, spaced at up to 3 mm (`AdaptiveSupportPlanner.perimeterRow`), as Stabilization contacts placed before coverage fill. Hand edits do not re-add them. On a 30 mm cube: Light 90 tips (40 on the edge), Medium 134, Heavy 186. Not print tested.
- 2026-11-08 (Claude): Automatic tips at about the same height can no longer merge: `hasRoom` keeps shafts at least 0.3 mm apart when their tops are within a tip length of each other (flat faces). Anchors, pinned and painted supports are exempt; shafts on tilted faces may still meet lower down. Contact reach is widened to what pillar width allows. Heavy now reinforces at 1.2x. 30 mm cube: Light 90 tips, Medium 136, Heavy 138, none touching. Not print tested.
- 2026-11-08 (Claude): The steep-wall test now only requires heavier levels to reach at least as high as Light; Heavy reaches 2 mm higher after the spacing change. Commit 4763bac went out with this test failing; this one fixes it.
- 2026-11-08 (Claude): Support base edges are straighter (edge discs every 0.15 of the pad radius). The perimeter row is exact and even: a tip at each corner, straight runs divided evenly, placed before other automatic supports near it are kept. Reach widened slightly. Not print tested.
- 2026-11-08 (Claude): Support pads no longer have pinholes: the exact outline is checked for inner loops and each gets a disc (`SupportRaft.innerLoopCentres`). Light on a 30 mm cube had 21 of them.
- 2026-11-08 (Claude): The rule keeping tips from merging applies only to flat faces; on tilted faces it left gaps. Tilted cubes at 20 to 60 degrees are fully reached in all presets. Auto-prepare scores an orientation that leaves the large-area warning worse, always tries the best tilted layout, and keeps looking while its best still has the warning, so a cube now tilts. Not print tested.
- 2026-11-08 (Claude): The perimeter row only replaces automatic supports on a truly level face. On a slight tilt it was removing the anchor at the lowest point, leaving an island on the first part layer. Sweeping a 30 mm cube from 0 to 14 degrees on two axes in all presets (192 cases) finds no islands.
- 2026-11-08 (Claude): The supports panel shows no warnings. A real planning failure appears in the Objects pill as "Supports could not be planned", and not while a part is being dragged.
- 2026-11-09 (Claude): The perimeter row is tighter (at most 2.4 mm between tips), and automatic tips on flat faces keep at least two thirds of the preset spacing apart, so the interior no longer clumps. Not print tested.
- 2026-11-09 (Claude): Light spacing is 3.5 mm and Medium tips are 0.42 mm, so both clear their contact-area targets on a 30 mm cube. Not print tested.
- 2026-11-09 (Claude): Every support in a plan now has one pillar width and one tip size per preset: Light 1.2/0.33 mm, Medium 1.5/0.42 mm, Heavy 1.6/0.54 mm, matching how Anycubic sizes supports, so they take even pressure to remove. Lowest points get a ring of six ordinary tips 2.1 mm out instead of larger tips. When a part falls short of its contact target, tips get closer together first and larger only once pillars cannot get closer. Bundled trunks for tall parts are still thicker. On a 30 mm cube: 107, 120 and 148 tips, contact area 9.2, 16.6 and 33.9 mm2. Tilt sweep of 240 cases clean. Not print tested.
- 2026-11-09 (Claude): Support presets now follow Anycubic so the P1 has a known baseline: tips 0.30/0.35/0.35 mm at the surface, depth into the part 0.3/0.3/0.4 mm (less on thin walls and at angles near a face), pillars 1.2/1.5/1.6 mm, interior spacing 3 mm, edge row 2 mm, Heavy supports past 50 degrees. The automatic contact top-up and its "may be too weak" warning are gone. Taper now finishes at the surface and the tip stays at contact width inside the part. On a 30 mm cube all presets give 153 tips, within the 130 to 160 estimated from a Workshop slice (exact count still unknown); contact area 10.8/14.7/14.7 mm2. Heavy keeps its 2.1 mm lowest-point ring because 1.5 mm would overlap its pillars. Tilt sweep of 240 cases clean. Not print tested.
- 2026-11-09 (Claude): Pillar sharing is off by default, so every tip has its own pillar at the preset width, as in Anycubic. The Share pillars setting stays and still makes thicker trunks when turned on. On a cube tilted 45 degrees ours places 341 tips with pillars overlapping in places, against roughly 100 counted from a Workshop screenshot: tilted-face density does not match yet. Not print tested.
- 2026-11-09 (Claude): Tilted faces take tips further apart (reach 1.5 times the preset spacing, easing in from flat), and pillars keep clear of each other unless a spot cannot be reached otherwise. A 30 mm cube at 45 degrees gets 102 to 106 tips, against about 103 counted from a Workshop screenshot; flat stays 153. A 240-case tilt sweep leaves no gaps, with under one overlapping pair per case on average. Only the 45 degree Workshop count is known; other angles are not compared. Not print tested.
- 2026-11-09 (Claude): A lowest edge gets a straight row of pillars directly under it, about 2.1 mm apart and inset 0.5 mm from its ends. The 30 mm cube at 45 degrees has 15 in that row (Workshop shows 14) and 105 tips in all. A 240-case tilt sweep leaves no gaps. Not print tested.
- 2026-11-09 (Claude): A lowest edge also gets a row of tips up each face beside it, 2.1 mm along the surface and matching the straight row, as Workshop does. Stray tips right beside the edge are gone. The 30 mm cube at 45 degrees has 15 straight, 30 beside and 117 tips in all (Workshop about 103), with no overlapping pillars. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): On tilted faces, distance up the slope now counts double, so tips are closer going up (reach 3.3 mm) than side to side (6.6 mm). On the 30 mm cube at 45 degrees a new support now arrives at most every 30 layers or so above the edge rows, with one 50-layer gap right after them; before, gaps ran to 60 layers. 118 tips (Workshop about 103), no overlapping pillars, tilt sweep clean. Tips above the edge rows are scattered, not in rows. Not print tested.
- 2026-11-09 (Claude): The support base is rebuilt. Its outline is worked out once on a half-millimetre grid (pillar margins, gaps and notches under 20 mm filled, enclosed holes under 300 mm2 filled, edge straightened to within 0.6 mm), not by merging thousands of circles. On a 97k-triangle case tilted 25 degrees, planning fell from 2.9 s to 0.8 s (the base was 2.3 s of it); the base is one piece with its two large openings and no stray islands, and every pillar keeps at least 2.6 mm of margin. The first 3 mm above each face lowest point gets extra tips 2 mm apart where their pillars fit (11 to 17 on that case), and only the lowest start on a face gets a ring. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Pillars are shared again, now at the one pillar width: nearby tall tips branch from a pillar on a 9 mm grid, and any pillars that would still overlap become one pillar with a branch per tip (this last part runs even with Share pillars off; placed supports keep their own pillar). Start-band tips are 2 mm apart wherever their pillars fit. On the 97k-triangle case tilted 25 degrees (Light): overlapping pillar pairs 28 to 0, pillars 382 to 290, support resin 32.4 to 24.9 mL, tips in the first 3 mm 17 to 27, planning 0.6 s. A 240-case tilt sweep has no gaps and no overlapping pillars (was 85 pairs). Branches lean up to 45 degrees and reach up to about 5 mm; none of this is print tested.
- 2026-11-09 (Claude): Tried placing tips in even rows that follow each face outline inward. Not kept: on tilted faces spacing was no more even (spread 0.86 to 1.17 mm on a 45 degree cube), the case model went from 428 to about 510 tips and 24.9 to 29 mL, and near-flat faces got unsupported spots (27 of 240 sweep cases) because the row grid and the coverage check disagree. The scatter on tilted faces comes from several passes layered on each other (start band, lowest-edge rows, rings, coverage fill), so rows on top do not fix it. Kept one change: the fallback pass no longer puts a tip within 1 mm of another (closest pair on the case model 0.47 mm to 1.0 mm). Sweep clean, no overlapping pillars.
- 2026-11-09 (Claude): Tip placement reworked: the fill now visits the surface in print order (lowest first, across each height) and places a tip wherever nothing reaches yet, so tips form even rows that follow the part contour as it grows. Plots of tip positions show the clumps and bare patches of the old greedy fill are gone. Reach is 0.9 of spacing on level faces, and on tilts 2.5 of spacing across and half that up the slope. Case model at 25 degrees: 423 to 514 tips, 25.1 to 27.9 mL. 30 mm cube: flat 153 to 139, 45 degrees 119 to 139. Tilt sweep: no gaps, no overlapping pillars. Not print tested.
- 2026-11-09 (Claude): The support base now fills enclosed openings, so it is one piece, and has six-sided cutouts (10 mm apart, 2 mm strips between) wherever there is room clear of the edge and of every pillar footing. On the case model: one piece, 28 cutouts, every pillar keeps 2.6 mm of footing, preview outline matches the printed discs at 6000 random points; base resin about 8.8 mL (it was about 6.7 mL with the openings left open). Auto-prepare ranks layouts with no warnings (large area at once, trapped resin) ahead of score, and when a warning remains tries the top five layouts turned over. On the case model it returns no trapped-resin warning, no large-area warning and nothing unsupported in 3.4 s; this has no automated test yet. Checked the flat case: 64 pillars stand in the openings with no part directly above, all within 4.1 mm of the tip they carry (leaning tips and shared pillars holding the rim of the opening); none is free-standing. Not print tested.
- 2026-11-09 (Claude): Fixed pillars that held nothing. The row under a lowest edge followed long mesh edges across openings and onto upward faces: 118 tips on the flat case model touched no underside. Every automatic tip must now meet a downward surface where it stands, and rows are not built on edges shorter than 4.2 mm. A tip blocked straight below (a post, a wall, a neighbouring pillar) now leans to a side with room, and the fallback pass gets two more tries; the flat case model went from 4 unsupported spots to 0, the tilted one has no overlapping pillars and no tips under 1 mm apart. The base outline is now drawn around the part footprint plus the pillar margin, smoothed, so its edge runs alongside the part. Auto-prepare ranks what is left to warn about, worst first (trapped resin 3, large area at once 2, each unreached spot 1), then score; a plain hollow cup still has no orientation with nothing to warn about, because a pillar cannot reach a spot beside a sloped inner wall. New tests: every tip meets the underside, base edge follows the part, auto-prepare turns a cup so it drains. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Honeycomb cutouts removed from the support base. A large opening in the part with no supports in it stays open in the base again, with an edge that follows the part; each opening is rounded to what a disc three quarters of its half-width can sweep out, and anything left under 300 mm2 is filled. Case model: one piece, outside edge plus two openings, every pillar keeps 2.6 mm of footing, base about 7.6 mL (9.5 mL with the honeycomb). Not print tested.
- 2026-11-09 (Claude): Edge rows now run along every edge of tilted faces too (up to 50 degrees), outer edges and the rims of openings, at twice the preset spacing on a full tilt. On a level face each edge tip keeps its own pillar (a new ownPillar mark that survives hand edits), and where pillars must share, the shared one stands where the earliest-placed already stood, so pillars follow the edge in a line and the base opening can follow it cleanly. Fixed two sources of rows that followed nothing: lowest-edge rows are built only on a real crease (checked on the surface either side, not by triangle), and an edge row is dropped where the same surface carries on all round, which is where the underside runs into another part of the model. Case model flat: 997 tips, 969 pillars, 20.1 mL (was 1005, 718, 16.9). At 25 degrees: 528 tips, 351 pillars, 31.3 mL (was 527, 336, 29.3). Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Less resin and faster planning. Base is 0.6 mm thick (was 1.0) with the gap under the part raised to 4.9 mm, so the part still sits 5.5 mm up. Pillars are braced only when they share 12 mm of straight height (was 6): short pillars stand on their own. Flat case model: 20.1 to 14.8 mL (base 7.4 to 4.5, bracing 2.8 to 0, pillars 10.3). The checks for mid-air starts and trapped resin slice no finer than 0.1 mm, since they work on a 0.5 mm grid; the lowest-point search runs once, not twice. Planning the flat case model: 472 to about 290 ms. An unreached patch under 6 mm2 is no longer reported as unsupported: on the case model at 8 degrees the two flagged spots were about 2 mm across and joined to the wall beside them; a patch that starts in mid-air is still caught by the separate start check. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Base back to 1.0 mm thick with a 4.5 mm gap under the part, at the user request: a thicker base comes off the plate in one piece. The bracing, speed and small-patch changes stay. Flat case model support resin is about 17.7 mL (14.8 with the 0.6 mm base, 20.1 before).
- 2026-11-09 (Claude): Fewer supports on stepped parts. An edge row is now placed only where the underside ends over open space seen from above: not at a step up to a face within 3 mm, and not beside a lower face whose wall already holds the edge. So a part with stepped faces gets one border round the whole underside and round each opening, as Workshop and PreForm do. Level-face fill reach is 1.05 of spacing (was 0.9), which is a 3 mm grid like Workshop. Flat case model, Light: 997 to 746 tips, 969 to 696 pillars, about 17.7 to 14.3 mL (PreForm 490 touchpoints, Workshop roughly 450). 30 mm cube flat: 139 to 119. Leaning tips whose pillars land on nearly the same spot now become one pillar standing where the most central already stood; that cleared 12 overlapping pairs on the tilted case. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Support generation about twice as fast on tilted parts, same output. Placing a tip now checks spacing against existing tips before working out a pillar for the spot (most candidates fail that check, and the pillar work was being thrown away): on the case model at 25 degrees the fill went 389 to 45 ms and the edge rows and start band 138 to 17 ms. The check for pieces starting unsupported looks only at layers within 0.5 mm of heights where the analysis found a piece beginning, not every layer (94 to 40 ms with bundling). Whole build on that model: 1016 to about 460 ms; flat about 290 ms. Tips and pillars identical before and after; tilt sweep clean. What is left is mostly slicing the part for the analysis (about 120 ms), bracing (65 ms), the fallback pass (57 ms) and finding lowest points (50 ms).
- 2026-11-09 (Claude): Tried running the part analysis and the surface preparation side by side: no measurable gain (the analysis already uses every core), so not kept. Kept a simpler search in the fallback pass that reuses the fill search memory; output identical. Timings on the case model, best of three: flat about 230 ms, 25 degrees about 460 ms, auto-prepare angle about 570 ms. What remains is spread thin: slicing the part for analysis about 120 ms, bracing 65, fallback 57, lowest points 50, fill 45, start check 40.
- 2026-11-09 (Claude): Looked at moving layer slicing to the GPU and found slicing is not the bottleneck: all 720 layers of the tilted case model cost about 140 ms of work but run on every core, so about 15 to 20 ms of real time. The time was in what follows. Fixed three things, output identical (tilt sweep total 25288 tips before and after): tracing which area each area grew from merged starting points once per pixel, now once per area below (analysis 111 to 74 ms, with the trapped-resin search likewise and the two passes run side by side); braces between two pillars are tested point by point only when they reach near the part underside over that strip (same braces, about 65 ms saved on tilted parts). Case model, best of three: flat 232 to about 197 ms, 25 degrees 456 to about 362 ms, auto-prepare angle 566 to about 396 ms.
- 2026-11-09 (Claude): The edge row spacing on level faces now depends on the preset: Light 2.4 mm, Medium 2.2, Heavy 2.0 (it was 2.0 for all). Along one 30 mm side of the test cube that is 13, 14 and 15 tips; PreForm has 13. Whole cube flat: 110, 112, 119 tips. It is a saved setting (edgeSpacing) with no field in the panel yet. Tilt sweep clean. Not print tested.
- 2026-11-09 (Claude): Edge row spacing back to 2 mm on every preset, at the user request, to stay with the Workshop baseline (its border spacing is 2 mm on Light, Medium and Heavy). 15 tips along one 30 mm side on all three. The per-preset setting is removed.
- 2026-11-09 (Claude): The edge row is two thirds of the Spacing setting (2 mm at the default 3 mm, so no change at the defaults), and is never closer than the pillars can stand; before, tips too close for their pillars were dropped every other one. On the 30 mm cube, Medium: Spacing 2 gives 16 along a side, 3 gives 15, 4.5 gives 11, 6 gives 8. Advanced settings gains Base thickness; Lift above pad is now Lift above base, and three out-of-date tooltips are corrected (tips are one size, shared pillars are not thicker).
- 2026-11-09 (Claude): The six number fields in Supports, Advanced settings can be dragged or typed. Dragging left or right moves the value through its usual range (tip 0.2 to 0.8 mm, pillar 0.8 to 2.5, spacing 1.5 to 6, lift 2 to 10, base 0.3 to 3, overhang 30 to 70 degrees) with a fill behind the number showing where it sits; supports replan on release. Clicking gives the ordinary text field with its usual focused border, which also accepts values outside the range. Not checked on screen by Claude.
- 2026-11-09 (Claude): Hollow and Holes use the same drag-or-type field as Supports advanced settings ("Wall thickness" 1 to 6 mm, "Hole diameter" 1 to 10 mm, 0.5 mm steps; typing goes beyond). The wall now re-hollows once on release instead of on every slider step. The field is renamed DragNumberField. Not checked on screen by Claude.
- 2026-11-09 (Claude): Switches restyled (option C): on is the primary fill with a knob in the panel colour (light track in dark mode, dark track in light mode, yellow in Nerv); off is the control background with the knob faded to 40%. Rows of a switched-off tool (Hollow, Holes, Supports advanced settings) fade to 35% and number fields lose their range fill. Applies to every switch in the app, including Settings. Not checked on screen by Claude.
- 2026-11-09 (Claude): With Supports off, Advanced settings folds away, its header fades and cannot be opened, and a line says "Turn on Supports to change these." It reopens as it was once Supports is on. Not checked on screen by Claude.
- 2026-11-09 (Claude): Fix to the last change: the note under Advanced settings is gone, and the Advanced settings and Edit Supports headers now actually fade to 35% when Supports is off (the fade was applied outside the disabled view, so it never took effect). Every disclosure header in the panel fades when unavailable.
- 2026-11-09 (Claude): Turning Supports off while Edit Supports is open now cancels the edit first (as Cancel does: unsaved edits are dropped and nothing is left on the undo list for them), so the section closes and fades with the rest. The Preset row also fades when Supports is off.
- 2026-11-09 (Claude): One fade for everything unavailable in the tool panels: 25% (DimWhenDisabled.faded). Section headers (Advanced settings, Edit Supports) and the Hollow and Holes rows now use it directly instead of relying on the disabled state reaching them. The Preset label is primary text like the other row labels; it was secondary, which made it fade further than its neighbours.
- 2026-11-09 (Claude): Holes tool: the hint reads "Click to add/remove a hole." Hovering an existing hole outlines its edge in red and shows no new circle (same hit test as the click that removes it); elsewhere the blue circle shows where a hole would go, as before. Not checked on screen by Claude.
- 2026-11-09 (Claude): Removed the "Click to add/remove a hole." hint from the Holes tool.
- 2026-11-09 (Claude): Cancel buttons (import sheet, export check, Edit Supports and Holes, add or edit printer) have a faint grey outline at rest that fills with the same grey on hover (quietButtonOutline: 47 dark, 214 light), and sit inside the content edge instead of reaching past it. Not checked on screen by Claude.
- 2026-11-09 (Claude): One red for hovering anything that removes or ends something (destructiveHover, #D93A3F), with white text or icon: Remove printer (was bright red with black text), Stop in the printer popover (had no red hover), and a new Clear holes button. Clear holes is now the reset icon in an outline beside the hole diameter field (the field is narrower to fit), always in place: faint when there are no holes or the Holes tool is not open, red on hover. The full-width Clear holes button is gone. Not checked on screen by Claude.
- 2026-11-09 (Claude): Supports no longer blink off and on after a hole or hollow change: the supports already showing stay until the new plan is ready, as long as the part has not moved. Replanning still happens, because both change the plan: a hole through the underside removes the tips that would land in it, a hole can clear the trapped-resin warning, and a hollow part gets supports for its cavity ceiling (testHollowPartGetsSupportsInsideItsCavity; 44 to 52 extra tips on a hollow test block). Not checked on screen by Claude.
- 2026-11-09 (Claude): Fixed supports standing in drain holes. Support planning did not know where holes were cut, so a support inside a hollow could stand on the cavity floor exactly where a hole removes it, and print as a floating island. Support geometry now carries the hole cylinders, and a pillar or leaning tip may not land within a hole or within a pillar radius of its wall. On the user file hollow-support-island.resin: 3 supports stood in holes and slicing found 1 island; after, none and 0 islands over 573 layers. New test.
- 2026-11-09 (Claude): Selected parts are a step lighter all over in the 3D view (linear grey 0.52 against 0.38), as well as outlined. Off-plate parts stay red whether selected or not; Nerv warm lighting applies to selected parts too. Not checked on screen by Claude.
- 2026-11-09 (Claude): Temporary: a "Selected" slider in the debug strip at the bottom of Objects sets how light a selected part is in the 3D view (linear grey 0.38 to 0.9, unselected parts are 0.38), saved as debug.selectedBrightness; the default is now 0.62 (was 0.52). Remove with the debug strip once a value is chosen, keeping that value. Not checked on screen by Claude.
- 2026-11-09 (Claude): Selected parts are linear grey 0.9 (unselected 0.38), the value the user chose; the temporary slider is removed.
- 2026-11-09 (Claude): The Anycubic Photon P1 profile is built in (`PrinterProfile.photonP1`, data in `PhotonP1Data.swift`, from the Workshop 4.2.1 template behind resinroom-calibration-L.pp1). Export and the developer tool use it, no template file; File → Choose Print Template… and the export dialog's Change Template… button are gone. Resin presets now come from the built-in profile (42 Anycubic factory resins) instead of an installed Photon Workshop. With no resin chosen, layers follow the profile's default resin (ABS-Like 2.0 Normal). Stripped from the shipped data: the user's own resin copy (their price and density), the model name, job counts/bounds and cost. A test checks there are no user resins, paths or IP addresses in it. `Workspace.chooseTemplate()` stays, unused, returning a `PrinterProfile` for adding more printers. Check: the calibration job exported with the built-in profile is byte-identical to the earlier template export in every layer image, the layer table, scene.slice, lcd_function, software_info, previews and volumes; only the resin list (user resin dropped) and print_info (neutral cost/density) differ. 332 tests pass (2 skipped). Not printed yet: test print planned for 2026-11-10.
- 2026-11-09 (Claude): Writing Tools and AutoFill kept coming back in the Edit menu: macOS adds them while the menu opens, after the cleanup pass. `EditMenuCleanup` now also removes them right after any item is added (next run-loop turn, including menu-tracking mode), matches titles case-insensitively plus the `showWritingTools:` action, and removes only those items, tidying separators. Build passes; not checked in the running app (no UI automation): user to open Edit and confirm.
- 2026-11-09 (Claude): Writing Tools/AutoFill still flashed for a frame: they are now removed inside the add notification itself (only the added item, by its index), plus a trailing separator macOS adds before them; the deferred full tidy still runs. Build passes; user to confirm no flash.
- 2026-11-09 (Claude): X-ray looked blurry with supports on: supports were composited after the part at 0.5 opacity with no depth, hazing over the whole part. Supports are now drawn first and the part laid over them. (Aside: the solid vs shell X-ray mode is picked by mesh edges; case-board1 has 1,800 non-manifold edges so it uses shell mode, case-test1 is closed so it uses solid.) Build and check-xray pass; user to confirm look.
- 2026-11-09 (Claude): Mesh check: an edge shared by an even number of faces with half running each way (closed pieces touching, welded) no longer counts as broken. case-board1.obj (7 closed pieces, 1,800 such edges) now has 0 issues, so no false "Mesh needs review" and X-ray uses solid mode for it. X-ray solid mode now adds surface lines (the shell term: 0.5 per surface over how edge-on it is) on top of thickness, scaled by a temporary "X-ray lines" slider in the debug strip (default 0.6, 0 = old look); parts with broken edges still draw as shells. X-ray shader compiled separately; 333 tests pass. User to tune the slider, then fix the value and remove the slider.
- 2026-11-09 (Claude): User didn't like surface lines on thickness. Removed them and the slider; X-ray now draws every part surface by surface (the crisp look case-board1 had), closed or not. Supports still draw by thickness at half opacity. Edge-check fix stays. Shader back to the original; build, separate shader compile and check-xray pass.
- 2026-11-09 (Claude): X-ray parts were too dim. Each draw now has surface (glow per wall, edge-on brightest; old crisp look = 1) and fill (share of thickness shading; old soft look = 1). Parts default to surface 1.6, fill 0.3; supports stay fill 1, surface 0. Temporary "X-ray surface" and "X-ray fill" sliders in the debug strip (redraw live). check-xray updated (shell = surface 1, fill 0) and passes; shader compiles. User to tune, then fix values and remove sliders.
- 2026-11-09 (Claude): X-ray defaults now surface 2.0, fill 0.4 (user's Dark pick). Tuning is stored per colour mode (debug.xraySurface/Fill/Ink.<mode>) and the debug strip adds a colour well for the part glow (sRGB, converted to linear) and a Reset; ink is now an RGB colour in the shader (supports keep grey). Temporary: user is tuning Light and NERV, then values get fixed and the sliders removed. Build and check-xray pass.
- 2026-11-09 (Claude): X-ray values fixed, sliders and colour well removed: parts surface 2.0 (Dark, NERV) / 1.0 (Light), fill 0.4 everywhere. Ink: Light black, Dark white, NERV parts grid green sRGB (0.12,0.62,0.30) and supports NERV amber sRGB (240,190,0) (`XRayInk`). Build and check-xray pass; user to check NERV.
- 2026-11-09 (Claude): X-ray tuning sliders back (temporary, for NERV), now with part and support colour swatches; per mode, defaulting to the settled values (so nothing changes until moved). Build passes.
- 2026-11-09 (Claude): NERV X-ray parts and supports are both #18EC00. Tuning sliders and swatches removed again (settled: surface 2.0 / Light 1.0, fill 0.4; Light black, Dark white). Build and check-xray pass.
- 2026-11-09 (Claude): Settings tab and page title "Keyboard Shortcuts" renamed to "Shortcuts" to keep the tab bar narrow.
- 2026-11-10 (Claude): Elegoo Saturn 4 Ultra 16K added as a printer model (plate 211.68 × 118.37 × 220 mm). `BuildPlate.size` now follows the selected printer (`BuildPlate.use`, `.plateChanged`); the viewport plate, grid, front mark and label read the size from a new `plate` uniform. Elegoo link (SDCP V3, `ElegooSDCP.swift`): unicast UDP M99999 to port 3000 for the mainboard ID, then ws://host:3030/websocket; status pushed on change plus Cmd 0 every 15 s with ping; pause/stop/resume as Cmd 129/130/131, confirmed by status; no camera. `PrinterDiscovery`: Elegoo UDP broadcast, and a P1 sweep of this Mac's private IPv4 networks (≤1,024 addresses, else the /24 around it) with GET /info on 18910 (token never kept; LAN Mode off is shown as a note). Add Printer lists found printers; each model has its own setup text. Resins follow the printer: Elegoo shows none yet and export is refused for it ("can’t make print files yet"). Rust toolchain under /private/tmp had been partly cleared by macOS and was reinstalled. 337 tests and all checks pass (check-printer-controls has Elegoo cases). Not tested on hardware: no Elegoo here; discovery not run against the LAN. Next: Elegoo print file writer from the user's Chitubox exports (.ctb/.goo), then sending prints for both printers.
- 2026-11-10 (Claude): The user's CHITUBOX .ctb for the Saturn is encrypted CTB (magic 0x12FD0107), not usable without CHITUBOX's keys, so Saturn export uses Elegoo's published GOO format (Goo Format Spec V1.2, github.com/elegooofficial/GOO). Checked against the user's CHITUBOX .goo export: big-endian, "V3.0" + 07 00 00 00 DLP 00, previews 116² and 290² RGB565, layer data framed 0x55 … checksum = NOT(byte sum), data size includes both, 11-byte end marker, 10 transition layers stepping evenly from bottom to normal exposure, CHITUBOX defaults (0.05 mm, 2.3 s, 32 s × 5, wait after retract 1.2 s, placeholder lift 0.05). `GooWriter` (write, run-length encode/decode, verify) re-encodes the slicer's PW0 layers; `PrinterProfile.saturn4Ultra16K` and `PrinterProfile.write` pick .pp1 or .goo. Our Saturn file parses with an independent Python reader exactly as CHITUBOX's (same layer-data offset, 195,477), 30 × 20 mm block measures 30.02 × 20.03 mm. Export and Send work for the Saturn with its default settings (no resin presets yet); export re-reads the .goo. Image orientation is a guess (mirror X as CHITUBOX's header says, top row = back): unverified until a corner export or test print. 341 tests pass. Not sent over Wi-Fi (not built for either printer).
- 2026-11-10 (Claude): A printer can be added without an IP address, for exporting only: no connection is attempted, Settings shows "No IP address", and the sheet explains the address can be added later. Lets the user export Saturn .goo files without a Saturn on the network.
- 2026-11-10 (Claude): Resins now name their printer (`MaterialProfile.printer`, older saved resins read as P1), and the picker lists only the selected printer's built-in resins plus custom ones. No official Elegoo exposure table exists (only third-party ranges), so the Saturn's one built-in preset is CHITUBOX's default from the user's export (`MaterialProfile.saturnDefault`), selected automatically. Custom resins (New Custom Resin… / pencil to edit or delete), kept on this Mac (UserDefaults "customResins"): name, layer height, normal and bottom exposure, bottom layers, transition layers (Saturn). A custom P1 resin starts from a factory preset (`baseID`), keeping its motion settings; the .pp1 names that preset as active resin. "Copy from Print File…" reads settings from a .goo or .pp1 (`PrintFileSettings`), refusing a file for another printer. Export writes the chosen resin into .goo (header and per-layer) and refuses a resin for another printer. The last resin is remembered per printer. Resin sheet in App/CustomResinSheet.swift. 345 tests and all checks pass.
- 2026-11-10 (Claude): Saturn resins are Elegoo's official table from the ELEGOO Wiki resin settings page (data embedded in wiki.elegoo.com/resin-settings, Saturn 4 Ultra 16K entry, 130 resin/colour rows). Colours with identical settings are grouped into 26 presets (`ElegooResins.saturn4Ultra16K`): almost all 27–32 s bottom / 2.3–2.8 s normal at 0.05 mm with 1.2 s rest; Standard 1.0 Black/Maroon and ABS-Like 1.0 Maroon 32–37 s bottom; ABS-Like 1.0 Clear 35–40 s / 6–8 s. Presets use the middle of each range; Elegoo lists no bottom-layer or transition counts, so CHITUBOX's 5 and 10 are used. The single CHITUBOX-default entry is gone. Material Details shows Elegoo's range and source. Custom resin fields now have labels. 345 tests and all checks pass.
- 2026-11-10 (Claude): Elegoo resin prices added from Elegoo's US store (1 kg, 10 Nov 2026, via its Shopify products.json), keyed "Elegoo <resin>" (`MaterialProfile.priceKey`) because some Elegoo and Anycubic resin names collide. Standard Plant-based is 2 kg only (priced at half). Not sold there, so no price: Thermochromic, ABS-Like Plant-based, the three dental resins (a test pins that list). The cost popover says "Elegoo store price, 10 Nov 2026" for them.
- 2026-11-10 (Claude): Printer search: P1s appear as soon as they answer (128 requests at once, about 12 s on a /22), each search logs a summary (subsystem com.robbietilton.Resinroom, category discovery), and if macOS refuses local network access on nearly every address the sheet says so with a button to Privacy & Security → Local Network. User's P1 (LAN Mode off) is found with the "Turn on LAN Mode" note. An earlier miss was not reproduced (the same sweep run from Terminal found it in 24 s).
- 2026-11-10 (Claude): Read-only test with LAN Mode OFF (ctrlType "net"): the signed /ctrl handshake still succeeds (code 200) and decrypts to broker <ip>:8883, MQTT credentials, cacrt and fileUploadUrl http://<ip>:18910/upload/. But port 8883 is closed, so the local MQTT broker (status, pause/stop, start print) only runs in LAN Mode. Port 18910 (which serves /upload/) is open in both modes, so uploading a file may work without LAN Mode; not tried (a write to the printer, needs approval). Nothing uploaded or started; token and credentials not printed or stored.
- 2026-11-10 (Claude): P1 send/start without LAN Mode, investigation. Normal ("net") mode: port 18910 answers only GET /info, POST /ctrl (handshake works) and /upload/; ~70 other paths 404. Uploading a 30 KB test .pp1 to the handshake's fileUploadUrl with multipart fields filename + gcode/file/pp1/upload was refused (connection reset / closed) every time; /info kept answering. MQTT 8883 closed (also seen by printlog-bridge on a Photon P1 Max in net mode). So locally nothing can start a print without LAN Mode. Cloud route: the GPL-3.0 Home Assistant integration (WaresWichall/hass-anycubic_cloud) starts prints via an Anycubic cloud HTTP "send order" (START_PRINT, or print a file already on the printer) using the account's web token; it lists only Photon Mono M5s/M7 Pro among resin printers. Next: observe Anycubic's own web app (cloud-universe.anycubic.com) uploading and starting a print on the P1 in the built-in browser, with the user signing in themselves; implement from the observed protocol (no GPL code copied). The printer serial appeared once in scratch output during probing; not stored anywhere.
- 2026-11-10 (Claude): Full TCP scan of the P1 in normal mode (gentle, 60 at a time; 600 at once made it drop everything): open ports 5355 (LLMNR name lookup), 11311 (unknown: no banner, no HTTP reply, TLS handshake hangs; likely a binary protocol that waits for the client) and 18910. Nothing else.
- 2026-11-10 (Claude): P1 normal mode (LAN Mode off), from Photon Workshop 4.2.1 (libaccloud DeviceManager::uploadFile, LANProvisioner): **upload works without LAN Mode.** Workshop uploads with a raw POST of the file bytes to `<fileUploadUrl><name>` (`http://<ip>:18910/upload/<name>`), headers `Content-Type: application/octet-stream` and an empty `Expect`, no multipart, no handshake or token needed. Tested with resinroom-calibration-L.pp1 (30 KB) as `resinroom-test.pp1`: HTTP 200 `{"code":200,"filePath":"resinroom-test.pp1","message":"OK"}`. Nothing started. Starting a print is still MQTT only (Workshop LANCommunicator publishes `print`/`start` to the printer broker on 8883, which is closed in normal mode), otherwise the Anycubic cloud. Port 11311: Workshop never uses it; it stays silent to JSON, a text line, HTTP, MQTT CONNECT, length-prefixed JSON and zeros. Discovery: the P1 answers SSDP `M-SEARCH` to 239.255.255.250:1900 with `ST: ac:3dprinter:lcd` (reply LOCATION is the /info URL with ctrlType, modelId, ip), which is faster than the subnet sweep. Its ephemeral /info token appeared once in scratch output; not stored.
- 2026-11-10 (Claude): More P1 auto-start probes in normal mode, user at the printer: four raw uploads with guessed auto-start options (`?print=1`, `?start=1&autoPrint=true`, print headers) all stored and showed with thumbnails as printable files, none started. Signed `/ctrl` ignores any body (always returns the credential bundle). A handshake does not open 8883/1883. Signed GET/POST to ~20 command-like paths: GET 404, POST 501; only `/upload/<name>` writes. DELETE is 501, so files cannot be removed over HTTP; my POSTs to `/upload/print` and `/upload/start` left two 2-byte junk files named `print` and `start` (not shown in the printer list, which seems to list .pp1 only). UDP: no reply on 29 common ports. Port 11311: TLS handshakes time out, HTTP gets nothing. Conclusion: in normal mode nothing local starts a print; Workshop itself sends the start through the Anycubic cloud. Auto-start needs LAN Mode (local MQTT) or the cloud.
- 2026-11-10 (Claude): **P1 LAN Mode: start, pause, resume and camera verified on hardware** (calibration file rr-a-plain.pp1, user at the printer). Upload: raw POST to `:18910/upload/<name>` (works in both modes). Start: publish to `anycubic/anycubicCloud/v1/pc/printer/<modeId>/<deviceId>/print` `{"type":"print","action":"start",…,"data":{"taskid":"-1","task_mode":1,"modelname":<name without .pp1>,"url":"","filename":<name>,"filesize":<bytes>,"md5":<hex>,"filetype":1,"filepath":"/","project_type":1,"ignoreType":0,"detectType":0,"file_id":"","task_settings":{}}}`. With `filepath` = the file name it fails with code 113 ("Slicing file error"); `filepath` must be the folder "/". The printer runs its pre-print checks (print/monitor and autoOperation reports), then reports print/start state printing with taskid "0", curr_layer, total_layers, progress (percent), remain_time (minutes), supplies_usage (ml), filename. Pause/resume: `{"type":"print","action":"pause"|"resume","data":{"taskid":"0"}}` (taskid from the current print report). With `data` null the printer ignores them, so Resinroom's existing controls never worked. Replies carry code 401 (pause: pausing → paused) and 501 (resume: resuming → resumed), which are progress codes, not errors. Stop not yet tested. File list: `{"type":"file","action":"listLocal","data":{"page_num":1,"page_size":20,"path":"/"}}`, reply on `.../file/report` with records (filename, size, timestamp, is_dir); uploads live in "/". Camera: `video`/`startCapture` (data null), then HTTP-FLV at `:18088/flv`, H.264 640×480 about 35 KB/s, frame checked; `stopCapture` after. Two MQTT clients with the same handshake clientId knock each other off, so Resinroom must be closed while testing from a script. Error table: Workshop error_code_infos_en_US.json (reason 113 = slicing file error).
- 2026-11-10 (Claude): **Send to printer now uploads and starts on the Photon P1 (LAN Mode).** Send → plate check → Send… slices, verifies the .pp1 in memory, uploads it raw to `:18910/upload/<name>` (name made safe by `AnycubicLAN.printFileName`) with progress in the header (Sending, %, bytes, time left, Cancel), then publishes the verified start; the header shows "Sent. The printer is checking itself…" until a print report says printing with that file name (3 min timeout), then the normal printing status. Failures (upload refused, code 113, no confirmation) show as an error. Pause/resume/stop now carry the print's taskid (the P1 ignored them before), and in-progress codes (401 pausing, 501 resuming, 1404 camera stop) are no longer reported as errors (`PrinterReport.isFailure`). The Saturn still saves a .goo file. Normal mode (LAN Mode off) still asks for LAN Mode, since a start needs the local broker. 347 tests and all checks pass. Not yet tried from the app on the printer: a full send, and Stop.
- 2026-11-10 (Claude): Local builds are now signed with the Mac's Developer ID Application identity when the keychain has one (found by `security find-identity` at build time, nothing stored in the repo; `RESINROOM_SIGN_IDENTITY=-` forces ad-hoc). Ad-hoc signatures change every build, so macOS dropped Resinroom's Local Network permission after each rebuild and the printer showed Offline ("The Internet connection appears to be offline" is how a Local Network refusal surfaces). Hardened runtime is now on; the app launches. The connection error for that case now says to allow Resinroom in Privacy & Security → Local Network. Switching from ad-hoc needs one more Allow; later builds should keep it.
- 2026-11-10 (Claude): Distribution: `Scripts/release.sh` (modelled on Compositor's) archives a Release build, exports it signed with the keychain's Developer ID (team read from the certificate, nothing private in the repo), notarizes and staples the app, builds a DMG with create-dmg, signs, notarizes and staples the DMG, then checks Gatekeeper. Notary credentials: keychain profile `compositor-notary` by default (same team; `RESINROOM_NOTARY_PROFILE` overrides). The bundled model importer is now signed with the app's identity, hardened runtime, and a secure timestamp in archives (it was always ad-hoc, which notarization rejects). First run: both notarizations Accepted, Gatekeeper "Notarized Developer ID" for app and DMG, dist/Resinroom-0.1.0.dmg (dist/ is ignored). Not set up yet: Sparkle updates and publishing GitHub Releases (repo is private; Compositor's publish.sh is the model).
- 2026-11-10 (Claude): After our test print the P1 left the plate down in the vat. Cause: Photon Workshop's print options go in the start message's `task_settings`, and `autoTop` ("Lift Z-axis to Top": raise the plate to the top when the print completes) was off because we sent none. The start now sends `{"autoTop":1}`; the other options (offLightCompensation, dynamicRelease, smartSpeed, ai_detect, camera_timelapse, resinAutoLoad, resinHeat, failDetection, platformOffsetComp, stirBeforePrint) stay off as in the test print. Option names and descriptions: Workshop print_option_infos_en_US.json. Not yet seen on a finished print.
- 2026-11-10 (Claude): Local Network kept failing after rebuilds even with Developer ID signing, with two Resinroom entries both switched on in Settings. Apple TN3179: Local Network privacy tracks the code signature and uses the main executable UUID; several installed copies of one app can confuse it, and only macOS 27.2 adds a remove button to reset an entry (this Mac runs 27.0.1). The release run had left two more signed copies (different UUID) in ~/Library/Caches/ResinroomRelease; removed, and release.sh now deletes its work folder after the DMG. A relaunch alone did not reconnect. Every user still gets one Allow prompt on first connection (unavoidable on macOS); whether updates keep it is untested.
- 2026-11-10 (Claude): P1 print options query (Workshop LANCommunicator::queryPrintOptions, command 1228): publish `{"type":"autoOperation","action":"getStatus","data":null}` to `.../pc/printer/<modeId>/<deviceId>/autoOperation`; reply on `.../autoOperation/report`, action reportStatus, data.currentStatus = [{name, support, editable, status}]. On the user's P1, supported and editable: autoTop, camera_timelapse, dynamicRelease, failDetection, offLightCompensation, platformOffsetComp, resinHeat (all status 0 after our test print). Supported, not editable (pre-print checks): FileVerification, levelling, model, platform, residual, resin. Not supported: resinAutoLoad, resinAutoUnload, resinCycle, resinCyclePrinting, smartSpeed (ai_detect not listed). Workshop's per-printer defaults (machines/ai_printer_options.json) turn on offLightCompensation, platformOffsetComp and dynamicRelease for the P1. MQTT only accepts the handshake clientId (another id gets CONNACK 5), so Resinroom must be closed while a script talks to the printer.
- 2026-11-10 (Claude): The user's print options before our test print, from Workshop's cloud_Log.log task_settings (same on every earlier print): autoTop 1, dynamicRelease 1, failDetection 1, offLightCompensation 1, platformOffsetComp 1, resinHeat 1, camera_timelapse 0, ai_detect 0. Our test print's start (all off) evidently replaced the printer's stored options, which Workshop's dialog reads (getStatus now reports all 0). `autoOperation`/`setStatus` with `currentStatus` [{name,status}] over LAN is ignored (Workshop's LAN setPrintOptions is empty; it only sends options with a start), so the next start with these values restores them. Workshop's dialog shows Off Compensation, Intelligent Release, AI detection, Time-lapse, then More. Mocked: Time-lapse switch plus a closed "More options" section with the other six, defaulting to the old values.
- 2026-11-10 (Claude): Send dialog: heading is always "Send to printer" when sending (checks still show as rows and the Review button). Sending to the P1 always opens the sheet, which has "Record a time-lapse" and a closed "More options" (count of options on) with Lift plate when done, Pause if it fails, Warm resin first, Intelligent release, Off compensation, Z bottom compensation. Defaults are the user's options before Resinroom (`AnycubicLAN.PrintOptions`: all on but time-lapse; AI detection always off, unsupported on the P1); choices are remembered (UserDefaults "printOptions.photonP1") and sent as the start's task_settings, so the next send also restores them on the printer for Workshop. Button reads Send / Send Anyway (no further dialog). 347 tests and all checks pass. Not yet seen by the user.
- 2026-11-10 (Claude): Tried keeping the Local Network permission across rebuilds by giving development builds a fixed executable UUID (re-signed after patching LC_UUID). It did not help: after a rebuild the app was still blocked until Resinroom was switched off and on in Privacy & Security → Local Network. Reverted. Possibly the stuck double entry in Settings (ad-hoc plus Developer ID, Apple FB15568200); macOS 27.2 adds a remove button to reset entries (this Mac is on 27.0.1). Users installing one signed build get one Allow prompt; whether app updates keep the permission is still untested.
- 2026-11-10 (Claude): Send sheet restyled (option B from the mock): plate checks are plain rows (coloured triangle or octagon and title, place and chevron in grey, a fill only on hover; `CheckRow` in App/SheetParts.swift); the time-lapse switch and More options share one quiet card, More options opens the six switches in the card, details are tooltips, and the "6 on" count is gone. A click on the window behind the sheet now closes it (`closesOnOutsideClick`, a local mouse-down monitor). "Large area starts at once" was plate-wide: support diagnostics kept only the single largest flat step, so only one of several identical blocks got the mark. Now each part plan records its point when over the limit (`Diagnostics.largeFlatPoints`, merged across parts) and every one is marked. 348 tests and all checks pass. Not yet seen by the user.
- 2026-11-10 (Claude): The 3D preview and the sliced plate showed different pads for nearby parts: the preview draws each support group's own pad (groups are parts whose supports and pads can't interact), but `SLASupports.plan` laid out one new pad under every group when more than one, which joined pads sitting a few mm apart, only in the slice and the print. It now returns the groups through `combined` (each group keeps its pad, component geometry), so print = preview; parts close enough to interact are one group and share a pad in both. Removed the duplicate diagnostics merge. Test: two blocks 20 mm apart slice to exactly their own pads (fails on the old code). 349 tests pass.
- 2026-11-10 (Claude): "Printer offline" in the header is now a button (same look, hover fill): a click retries the connection at once and opens Settings on the Printers tab, which shows why it isn't connecting (not answering, or Local Network blocked) and updates live. "Printer settings…" in the printer popover and "Manage printers…" in the printer menu also open on the Printers tab now (`SettingsRootView.showPrinters`, sets "settingsTab"). All checks pass. Not yet seen by the user.- 2026-11-10 (Claude): Send sheet options card: the disclosure moved to the bottom row and reads "Show more" (chevron down) / "Show less" (chevron up) in grey, so it never sits between switches when open; the six options open above it. User picked this from a mock. Build passes; relaunched. Not yet seen by the user.

- 2026-11-10 (Claude): AI detection added under Show more (off by default). From Workshop's log on the user's Mac mini (a cloud print with AI detection on): `"ai_detect":1,"ai_settings":{"count":60,"status":1,"type":2}`, and Workshop always sends `"timelapse":{"mode":0,"status":0|1}` alongside `camera_timelapse`. `PrintOptions.taskSettings` now matches that shape (status follows each switch). Resinroom's defaults are unchanged: everything on except time-lapse and AI detection (the Mini's print had the rest off only because our first test print had overwritten the printer's stored options). Saved choices from before this change fall back to the defaults (new field). 349 tests and all checks pass. Not yet tried on the printer.
- 2026-11-10 (Claude): Changed per the user: clicking "Printer offline" no longer opens Printers settings. It tries to connect now and shows a spinner with "Connecting…" until the attempt ends: connected shows Send to printer, failed goes back to Printer offline (background retries stay silent). The Printers-tab fix for "Printer settings…" and "Manage printers…" stays.
- 2026-11-10 (Claude): Local Network toast: when a connection the user asked for (click on "Printer offline") is refused by macOS, the viewport shows "Resinroom needs Local Network access / Turn on Resinroom in Local Network settings. If it's already on, turn it off and on again." with a System Settings button (opens Privacy & Security → Local Network) and a close button, at the bottom centre; it goes after 10 s or as soon as the printer connects. Detection: URLSession's "not connected to the internet" (-1009) for a printer address only comes from a Local Network refusal (`PrinterLink.isLocalNetworkRefusal`, `localNetworkBlocked`); background retries never show it. Debug switcher: "Offline, no Local Network" fakes a refused click (spinner 2 s, then the toast); plain "Offline" fakes a failed one. All checks pass. Not yet seen by the user.
- 2026-11-10 (Claude): Fixed: the Local Network toast never appeared on a real printer. A refused attempt fails within milliseconds, so `phase` went failed → connecting → the same failed before SwiftUI redrew, and `onChange(of: phase)` never fired; the header kept "Connecting…" until its 10 s safety reset, with no toast. `PrinterLink.finishedAttempts` (bumped on every failure and connection) is what the header watches now. Each failed attempt also logs its error domain and code (subsystem com.robbietilton.Resinroom, category connection) for Console; `log show` from this shell returns nothing for the app, so that line has not been read yet. Not yet confirmed by the user.
- 2026-11-10 (Claude): Scrubbed private network addresses from the whole history (user request): the printer's, this Mac's and the router's LAN IPs became `<printer-ip>`, `<mac-ip>`, `<router-ip>` in files and commit messages on every branch (git filter-repo, only PROGRESS.md lines changed, 569 commits kept), force-pushed main and old-ui-2026-11-05 with lease checks after a mirror backup. A fresh clone has no match; no PRs or forks. The example address in the IP field hint stays. Every commit hash changed: other clones (Codex, other Macs) must re-clone or `git fetch && git reset --hard origin/main`. GitHub can still serve the old commits by hash until it garbage-collects; GitHub Support can purge them. Keep LAN addresses out of notes from now on.
- 2026-11-10 (Claude): First print sent from Resinroom (3 mm cube, supports off). Upload was instant (tiny file) and the header went back to "Send to printer" during the P1's pre-print checks: those report state "monitoring", which Resinroom stored as the print state and didn't count as printing. `PrinterJob.isPrinting` now includes "monitoring" and `isStarting` (monitoring before layer 1) shows "Starting" in the header (no percent or time) and "The printer is checking itself before the first layer." in the popover; Pause is off during the checks, Stop works. 349+1 tests pass.