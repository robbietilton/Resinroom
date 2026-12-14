<p align="center"><img src="docs/icon.png" width="128" alt="Resinroom icon"></p>

# Resinroom

Fast, native resin slicing for Mac. Free, open source, and always yours.

Drop in a model, get supports in seconds, check every layer, and send it to your printer, all from one small app built
for Apple silicon. No Electron, no Rosetta, no Windows-first port.

<!-- Screenshot: Prepare, a part on Lattice supports. Save as docs/screenshot.webp and replace this line with:
![Resinroom](docs/screenshot.webp) -->

**[Download Resinroom for Mac](https://github.com/robbietilton/Resinroom/releases/latest)**: Apple-silicon Mac,
macOS 14 or later.

## Why Resinroom

**It feels like a Mac app, because it is one.** Built in Swift and Metal, the whole app is about 7 MB. It opens
instantly and stays smooth with large models.

**Opens what you already have.** STL, OBJ, FBX and STEP, straight from CAD, with no converter or extra software. Drop
files on the window or the Dock icon.

**Supports that keep up with you.** Every part gets supports the moment it lands, and they update live as you move,
rotate or scale it. Lattice supports stand on an even, braced grid that holds the part steady, then crushes and snaps
off cleanly. Pick Light, Medium or Heavy, or fine-tune any value.

**Edit supports by hand when you want to.** Click to add or remove a support, or paint areas that need more support or
none at all. Your edits stay with the part as it moves.

**One-click Auto-prepare.** It tries dozens of orientations, packs the plate, and supports everything in one step,
which you can undo.

**Catch failures before you print.** Preview slices the plate and lets you scrub through every layer. It flags floating
islands, unsupported overhangs and suction cups, and estimates print time, resin use and cost.

**Hollow and vent.** Turn a part into a shell, then click to add drain holes. The original model is never changed.

**Send, start and watch prints.** Send a job to a networked printer and start it. Then follow its progress, pause or stop
it, and watch the printer's camera live.

**Made for keyboard people.** Blender-style G / R / S to move, rotate and scale, X / Y / Z to lock an axis, typed values
and arithmetic (`180-10`), Global or Local gizmo axes, and every shortcut can be changed.

<!-- Screenshot: Preview scrubbed to a layer with an island flagged. Save as docs/images/preview.png and replace this
line with: ![Layer preview flagging an island](docs/images/preview.png) -->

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
