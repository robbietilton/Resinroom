# Shared working agreement

Read `PROGRESS.md` first, then `PLAN.md`. These files are the shared handoff between Codex, Claude Code, and humans.

- Work in this Dropbox folder. Keep Git here and use the private `robbietilton/Resinroom` remote. Do not move the checkout or change repository visibility.
- The user confirmed on 2026-10-28 that the printer is idle and authorized hardware testing. Check its current state before any upload or control operation; do not interrupt a newly active print. The no-computer-use preference remains in effect.
- Work on offline app/geometry tasks independently of hardware validation. Never present placeholder supports, slicing, or printer output as functional.
- Do not use computer-use tools, UI automation, or screen capture. The user prefers to test the UI manually to conserve tokens. Use builds and automated code tests, then provide a short manual checklist. Only change this if the user explicitly requests computer use.
- After finishing and validating an app change, close Resinroom and launch the newly built version yourself (`bash Scripts/relaunch.sh`). The user explicitly said (2026-10-28) not to wait for saves: relaunch discards unsaved changes and its recovery snapshot without prompting (`Scripts/quit.swift --discard`). This does not authorize UI inspection or screenshots.
- Main tabs are Prepare / Monitor (the Preview tab was removed on 2026-11-06). Prepare owns import/transforms/support editing/printer-resin properties and the print checks: it slices the current plate in the background after each change, and shows layer scrubbing (layer bar beside the 3D view, live cut with the sharp slice on the cut face), model checks, island checks and other layer checks in context (marks on the model, callouts, issues chip, check sheet before export). Opened print files show read-only in Prepare. Monitor owns print progress/status, pause/stop/resume, and camera. Keep planned capabilities clearly distinct from implemented ones.
- Header printer selector follows the latest user-approved design (2026-11-01): compact 16 pt name followed by its status dot, no chevron, transparent at rest and subtle grey only on hover/press. Latest explicit padding adjustment: 17 pt before the name (7 added to the prior 10) and 10 pt after the status dot. Hover shape and height match Import model (shared 12 pt continuous corners, 40 pt height). Avoid a persistent pill or a status dot beside the traffic lights.
- Prepare layout (2026-11-05, approved v1 refinement): Objects docks on the left. Move/Rotate/Scale inputs and live readouts sit in the fixed viewport toolbar. The Supports/Hollow/Holes rail opens one compact card beside it. Advanced and Edit Supports disclose controls within that card. Auto-Prepare is the header action, and Import is in the Objects footer. Escape cancels an active edit without hiding the toolbar.
- Target native arm64 macOS. Preserve responsiveness and bound memory use. Keep builds/caches outside Dropbox.
- Never commit credentials, signing keys, personal models, or print jobs.
- Before editing, check `git status` and `PROGRESS.md` for another contributor's work. Do not overwrite uncommitted changes or run concurrent Git mutations.
- Record completed work, exact validation commands/results, limitations, and the next concrete task in `PROGRESS.md` at each checkpoint. Keep it factual; unchecked work is not complete.
- Use small commits and push verified checkpoints to the existing private remote. Do not publish releases without a deliberate release task.
- Use the existing test/build scripts once available. Tests should check geometry/file correctness and meaningful regressions, not repeat implementation details.

No agent-specific memory is authoritative. Update the shared repository files so a new session can resume without the chat history.
