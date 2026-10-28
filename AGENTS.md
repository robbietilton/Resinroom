# Shared working agreement

Read `PROGRESS.md` first, then `PLAN.md`. These files are the shared handoff between Codex, Claude Code, and humans.

- Work in this Dropbox folder. Keep Git here and use the private `robbietilton/Resinroom` remote. Do not move the checkout or change repository visibility.
- The user's Photon P1 is printing. **Do not discover, probe, connect to, upload to, or control any printer. Do not open Workshop or change its connection.** Hardware work stays blocked until the user explicitly says testing is safe.
- Work on offline app/geometry tasks independently of hardware validation. Never present placeholder supports, slicing, or printer output as functional.
- Do not use computer-use tools, UI automation, or screen capture. The user prefers to test the UI manually to conserve tokens. Use builds and automated code tests, then provide a short manual checklist. Only change this if the user explicitly requests computer use.
- Target native arm64 macOS. Preserve responsiveness and bound memory use. Keep builds/caches outside Dropbox.
- Never commit credentials, signing keys, personal models, or print jobs.
- Before editing, check `git status` and `PROGRESS.md` for another contributor's work. Do not overwrite uncommitted changes or run concurrent Git mutations.
- Record completed work, exact validation commands/results, limitations, and the next concrete task in `PROGRESS.md` at each checkpoint. Keep it factual; unchecked work is not complete.
- Use small commits and push verified checkpoints to the existing private remote. Do not publish releases without a deliberate release task.
- Use the existing test/build scripts once available. Tests should check geometry/file correctness and meaningful regressions, not repeat implementation details.

No agent-specific memory is authoritative. Update the shared repository files so a new session can resume without the chat history.
