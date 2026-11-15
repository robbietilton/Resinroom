# Printer definitions

Each folder is one printer Resinroom supports. The app lists every folder here, sorted by name. A printer whose
print file format and connection are already supported is added by adding a folder; no code changes.

## `printer.json`

| Key | Meaning |
|---|---|
| `name` | Full name, e.g. "Anycubic Photon P1". Resins and saved printers are kept under it, so don't rename a shipped printer. |
| `shortName` | What a newly added printer is called. |
| `details` | One line for the printer list. |
| `plate` | Build volume in mm: `[width, depth, height]`. |
| `file.format` | `anycubic-pp1` (Photon Workshop's zip format: P1, P1 Max, M7 family, Mono 4 Ultra), `anycubic-pws` (its older single-file format: Mono 4, M5 family) or `elegoo-goo`. |
| `file.layers` | `anycubic-pp1` only: `outlines` for printers that take outline layers (`.pwszImg`: M7, M7 Pro, Mono 4 Ultra); pixel layers otherwise. |
| `file.extension` | The print file's extension. |
| `file.template` | `anycubic-pp1`: the Workshop file parts copied into every print, taken from a Workshop export for this printer. `anycubic-pws`: `printer.pws`, a Workshop export with its layer images cut off and its pictures blanked. The resin library (`*.pwsp`) also names the screen, and its `rotate_z` says whether Workshop turns the screen's image (180) or Resinroom must (anything else). |
| `file.goo`, `file.defaults` | `elegoo-goo`: header facts (name, resolution, size, mirroring) and the starting exposure and motion. |
| `resins.format` | `photon-workshop` (a `.pwsp` library) or `range-table` (a `resins.json` of the maker's recommended ranges). |
| `resins.file`, `resins.source` | The resin file in this folder, and where its settings come from. |
| `connection.kind` | `anycubic-lan`, `elegoo-sdcp`, or `none` (export only). |
| `connection.discovery` | How it's recognised on the network (see `PrinterDefinition.Connection`). |
| `connection.camera`, `connection.light` | Whether the app offers them. |

Only the maker's factory data belongs here: no user resins, file paths or network addresses.
