<p align="center"><img src="docs/icon.png" width="128" alt="Resinroom icon"></p>

# Resinroom

Fast, native resin slicing for Mac. Free, open source, and always yours.

Drop in a model, get supports in seconds, check every layer, and send it to your printer, all from one small app built
for Apple silicon. No Electron, no Rosetta, no Windows-first port.

![Resinroom](docs/screenshot.webp)

**[Download Resinroom for Mac](https://github.com/robbietilton/Resinroom/releases/latest)**: Apple-silicon Mac,
macOS 14 or later.

## Features

- Supports generate in realtime and update live as you move, rotate or scale
- Lattice supports that snap off cleanly with no nibs
- Light, Medium and Heavy support presets, with every value adjustable
- Add, remove or paint supports by hand
- Opens STL, OBJ, FBX and STEP, straight from CAD
- One-click Auto-prepare: orientation, packing and supports
- Automatic slicing checks for islands, unsupported overhangs and suction cups
- Layer-by-layer preview with print time, resin and cost estimates
- Hollow parts and add vent holes
- Objects panel with folders and drag-and-drop organization
- Send prints over your network, then monitor, pause or stop them, with live camera
- Viewport navigation that matches your 3D app: Blender, Fusion, Maya, Cinema 4D, 3ds Max, Rhino, SolidWorks, ZBrush, Alias or Plasticity
- Blender-style G / R / S keys, Global or Local axes, typed math, and editable shortcuts
- Native Apple-silicon app, about 7 MB

## Supported printers

| Maker | Printers | Camera |
|---|---|---|
| Anycubic | Photon P1, Photon P1 Max, Photon Mono 4 Ultra | P1, P1 Max |
| Elegoo | Saturn 4 Ultra 16K, Saturn 4 Ultra, Saturn 3 Ultra, Mars 5 Ultra, Mars 4 Ultra | Saturn 4 Ultra, Saturn 4 Ultra 16K, Mars 5 Ultra |
| Creality | Halot-X1, X1 Max, X1 Neo, Halot-Mage, Mage S, Mage Pro, Halot-One Plus, One Pro | |
| Phrozen | Sonic Mega 8K, Sonic Mighty 8K | |

On every one of them, Resinroom can send a print over your network, start it, show its progress, and pause, resume or
stop it.

Each printer comes with its maker's resin settings, and you can add your own resins. Adding a printer whose file format
is already supported takes one folder in [`Sources/ResinroomCore/Printers`](Sources/ResinroomCore/Printers), with no code
changes.

## Get started

1. Open the DMG and drag Resinroom to Applications.
2. Choose your printer from the menu at the top. To send prints, use **Add printer…** in the same menu.
3. Drop in a model, check it in Preview, then **Send to printer** or export the print file.

Projects save as `.resin` files, with thumbnails in Finder. Printer passwords are kept in your Mac's Keychain and are
never saved in projects.

## Status

Resinroom is new. Supports have been tuned with test prints on an Anycubic Photon P1; the other printers' file formats
and connections follow their makers' specifications but haven't yet been tested on the real hardware. Island and
overhang checks are geometric, not a guarantee that a print will succeed. Please
[open an issue](https://github.com/robbietilton/Resinroom/issues) if something doesn't print the way it should.

The [user guide](docs/GUIDE.md) covers every tool in detail.

## Build from source

You need an Apple-silicon Mac with macOS 14+, Xcode with Swift 6, and a stable
[Rust toolchain](https://rustup.rs) for the model-import helper. The first build needs network access to fetch the pinned
Rust dependencies.

```sh
bash Scripts/build.sh   # Builds the app
bash Scripts/test.sh    # Runs the tests
```

People who download the app need none of this: the import helper is bundled and signed inside it. FBX import uses
[ufbx](https://github.com/ufbx/ufbx) and STEP uses [Truck](https://github.com/ricosjp/truck); their licenses ship in the
app's `ThirdPartyNotices.txt`.

## License

[MIT](LICENSE)
