# Shared working agreement

Read `PROGRESS.md` first, then `PLAN.md`. These files are the shared handoff between Codex, Claude Code, and humans.

- Work in this Dropbox folder. Keep Git here and use the private `robbietilton/Resinroom` remote. Do not move the checkout or change repository visibility.
- The user confirmed on 2026-10-28 that the printer is idle and authorized hardware testing. Check its current state before any upload or control operation; do not interrupt a newly active print. The no-computer-use preference remains in effect.
- Work on offline app/geometry tasks independently of hardware validation. Never present placeholder supports, slicing, or printer output as functional.
- Do not use computer-use tools, UI automation, or screen capture. The user prefers to test the UI manually to conserve tokens. Use builds and automated code tests, then provide a short manual checklist. Only change this if the user explicitly requests computer use.
- After finishing and validating an app change, close Resinroom and launch the newly built version yourself (`bash Scripts/relaunch.sh`). The user explicitly said (2026-10-28) not to wait for saves: relaunch discards unsaved changes and its recovery snapshot without prompting (`Scripts/quit.swift --discard`). This does not authorize UI inspection or screenshots.
- Main tabs are Prepare / Preview / Monitor. Prepare owns import/transforms/support editing/printer-resin properties. Preview automatically slices the current plate on entry and after plate/settings changes; never make a file importer its primary flow. It owns layer scrubbing, model checks and island checks. Monitor owns print progress/status, pause/stop/resume, and camera. Keep planned capabilities clearly distinct from implemented ones.
- Header printer selector follows the latest user-approved design (2026-11-01): compact 16 pt name followed by its status dot, no chevron, transparent at rest and subtle grey only on hover/press. Latest explicit padding adjustment: 17 pt before the name (7 added to the prior 10) and 10 pt after the status dot. Hover shape and height match Import model (shared 12 pt continuous corners, 40 pt height). Avoid a persistent pill or a status dot beside the traffic lights.
- Prepare layout (2026-11-05, latest user-approved mock): Objects floats bottom-left, selected-object Supports/steps float top-left, with independently scrolling content on short windows. Printer/material stay in the top header. Fixed full-width toolbar below header owns Move/Rotate/Scale and X/Y/Z inputs, plus live modal readouts; no floating transform dialog or reset/header context menu. Escape cancels a running transform without hiding the toolbar. Existing per-object settings, multi-selection behavior, visibility eyes, warnings, and object menus must remain functional. Prior UI is backed up at branch `old-ui-2026-11-05` (a8342e2); do not overwrite that branch.
- Target native arm64 macOS. Preserve responsiveness and bound memory use. Keep builds/caches outside Dropbox.
- Never commit credentials, signing keys, personal models, or print jobs.
- Before editing, check `git status` and `PROGRESS.md` for another contributor's work. Do not overwrite uncommitted changes or run concurrent Git mutations.
- Record completed work, exact validation commands/results, limitations, and the next concrete task in `PROGRESS.md` at each checkpoint. Keep it factual; unchecked work is not complete.
- Use small commits and push verified checkpoints to the existing private remote. Do not publish releases without a deliberate release task.
- Use the existing test/build scripts once available. Tests should check geometry/file correctness and meaningful regressions, not repeat implementation details.

No agent-specific memory is authoritative. Update the shared repository files so a new session can resume without the chat history.
