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
| `rank` | Place among the maker's printers in lists, 1 first: newer, higher-end printers first. |
| `file.format` | `anycubic-pp1` (Photon Workshop's zip format: P1, P1 Max, Mono 4 Ultra), `elegoo-goo` (also reads as Phrozen's `.prz`, which no printer here uses), `creality-cxdlp` (Halot `.cxdlp` and `.cxdlpv4`) or `chitubox-ctb` (unencrypted version 4 `.ctb`: Phrozen). |
| `file.layers` | `anycubic-pp1` only: `outlines` for printers that take outline layers (`.pwszImg`: the Mono 4 Ultra); pixel layers otherwise. |
| `file.extension` | The print file's extension. |
| `file.template` | `anycubic-pp1`: the Workshop file parts copied into every print, taken from a Workshop export for this printer. The resin library (`*.pwsp`) also names the screen. |
| `file.goo`, `file.defaults` | `elegoo-goo`: header facts (name, resolution, size, mirroring) and the starting exposure and motion. |
| `file.cxdlp`, `file.defaults` | `creality-cxdlp`: model code, resolution, size, image encoding (`columns` for version 3; `runs`, `pairs`, `grey6` or `grey7` for version 4), mirroring, the print settings' fixed last 16 bytes, and the starting exposure and motion (lift speeds in mm/min). |
| `file.ctb`, `file.defaults` | `chitubox-ctb`: CHITUBOX's machine name, resolution, size and mirroring, and the starting exposure and motion (mm/min). |
| `resins.format` | `photon-workshop` (a `.pwsp` library) or `range-table` (a `resins.json` of the maker's recommended ranges). |
| `resins.file`, `resins.source` | The resin file in this folder, and where its settings come from. |
| `connection.kind` | `anycubic-lan`, `elegoo-sdcp`, `creality-halot`, `chitu-network` (a ChiTu board's UDP network sending), or `none` (export only). |
| `connection.discovery` | How it's recognised on the network (see `PrinterDefinition.Connection`). |
| `connection.camera`, `connection.light` | Whether the app offers them. |

Only the maker's factory data belongs here: no user resins, file paths or network addresses.
