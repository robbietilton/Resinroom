# DMG window art

`Scripts/release.sh` lays out the window people see when they open the Resinroom DMG, using the files in this folder.
Missing files are skipped: without a background the window is plain, and without `volume.icns` the mounted disk
uses the app's icon.

| File | Size | Notes |
| --- | --- | --- |
| `background.png` | 600 × 380 px | The window's content area (the 32-point title bar is added on top). sRGB. |
| `background@2x.png` | 1200 × 760 px | The same art at double size, for Retina screens. |
| `volume.icns` | 1024 px icon set | Optional: the disk's icon on the desktop and in Finder's sidebar. |

## Layout

Finder draws two 148-point icons on top of the background, each with its name underneath in 13-point text (sized
as in Editroom's and Compositor's DMGs, placed on this art):

- **Resinroom** centred at x 157, y 189 (points from the top-left of the content area), on the rounded square
- **Applications** centred at x 436, y 189, on the folder

Each name sits just under its icon. New art should keep those centres, or the values in
`Scripts/release.sh` should be measured from it.

The current art is a flat lay of white printed parts (fan, propeller, controller, housings, gears) framing an empty middle, with an arrow
between the two icons. Finder draws the names in dark text on a background image in Light and Dark mode alike.

To change the window size or the icon positions, edit the values at the top of `Scripts/release.sh`; they must match
the art.

## Trying it

```bash
bash Scripts/release.sh --preview
```

builds the app, makes `dist/Resinroom-<version>-preview.dmg` with the current art and opens it. It's unsigned and
not notarized, for looking at only. Eject it before running it again.

`bash Scripts/release.sh` (no option) makes the real, signed and notarized DMG.
