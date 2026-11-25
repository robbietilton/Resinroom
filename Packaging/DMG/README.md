# DMG window art

`Scripts/release.sh` lays out the window people see when they open the Resinroom DMG, using the files in this folder.
Missing files are skipped: without a background the window is plain, and without `volume.icns` the mounted disk
uses the app's icon.

| File | Size | Notes |
| --- | --- | --- |
| `background.png` | 660 × 400 px | The window's content area (the title bar is not part of it). sRGB. |
| `background@2x.png` | 1320 × 800 px | The same art at double size, for Retina screens. |
| `volume.icns` | 1024 px icon set | Optional: the disk's icon on the desktop and in Finder's sidebar. |

## Layout

Finder draws two 128-point icons on top of the background, each with its name underneath in 13-point text:

- **Resinroom** centred at x 180, y 190 (points from the top-left of the content area)
- **Applications** centred at x 480, y 190

Leave about 160 × 170 points clear around each centre for the icon and its name, and keep the area behind the names
plain enough to read them. Finder chooses the name colour, so check the window in both Light and Dark mode.

To change the window size or the icon positions, edit the values at the top of `Scripts/release.sh`; they must match
the art.

## Trying it

```bash
bash Scripts/release.sh --preview
```

builds the app, makes `dist/Resinroom-<version>-preview.dmg` with the current art and opens it. It's unsigned and
not notarized, for looking at only. Eject it before running it again.

`bash Scripts/release.sh` (no option) makes the real, signed and notarized DMG.
