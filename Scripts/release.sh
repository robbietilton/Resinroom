#!/bin/zsh
# Builds a signed, notarized Resinroom DMG that opens without warnings on any Mac. Output: dist/Resinroom-<version>.dmg
#
#   bash Scripts/release.sh            the real thing: archive, sign, notarize, DMG, notarize the DMG
#   bash Scripts/release.sh --preview  just the DMG window, from a quick local build, unsigned and not notarized,
#                                      opened when done: for trying the window art. Output: dist/Resinroom-<version>-preview.dmg
#
# The DMG window's art lives in Packaging/DMG (see its README): background.png and background@2x.png, and optionally
# volume.icns for the mounted disk's icon (the app's icon otherwise). Without a background the window is plain.
# The window's size and where the two icons sit are set just below and must match the art.
#
# Needs, all kept out of this repository:
#   - a "Developer ID Application" certificate in the login keychain (its team is read from it)
#   - notarization credentials saved in the keychain once, for that team:
#       xcrun notarytool store-credentials "<profile>" --apple-id "…" --team-id "<team>"
#     Use resinroom-notary by default. RESINROOM_NOTARY_PROFILE selects another saved profile.
#   - create-dmg (brew install create-dmg) and the Rust toolchain (for the bundled model importer)
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP=Resinroom
PREVIEW=0
[[ "${1:-}" == "--preview" ]] && PREVIEW=1

# The DMG window, in points. Icon positions are the icons' centres, from the window's top-left (below the title bar).
WINDOW_W=600 WINDOW_H=380 TITLE_BAR=32
ICON_SIZE=148 TEXT_SIZE=13
APP_X=157 APP_Y=189
APPLICATIONS_X=436 APPLICATIONS_Y=189
ART="$PROJECT_DIR/Packaging/DMG"

# Makes the DMG at $2 from the app at $1, laid out with the art in Packaging/DMG.
make_dmg() {
  local app_path="$1" dmg="$2" stage="$WORK/dmg"
  rm -rf "$stage" "$dmg"; mkdir -p "$stage"
  cp -R "$app_path" "$stage/"
  local options=(
    --volname "$APP"
    --window-pos 200 120 --window-size $WINDOW_W $((WINDOW_H + TITLE_BAR))
    --icon-size $ICON_SIZE --text-size $TEXT_SIZE
    --icon "$APP.app" $APP_X $APP_Y --hide-extension "$APP.app"
    --app-drop-link $APPLICATIONS_X $APPLICATIONS_Y
  )
  if [[ -f "$ART/background.png" ]]; then
    local background="$ART/background.png"
    if [[ -f "$ART/background@2x.png" ]]; then
      # One TIFF holding both sizes, so the window is sharp on Retina screens. Each is stamped with its density
      # (72 and 144 dpi) so Finder draws both at the window's size in points.
      background="$WORK/background.tiff"
      sips -s dpiWidth 72 -s dpiHeight 72 "$ART/background.png" --out "$WORK/background.png" >/dev/null
      sips -s dpiWidth 144 -s dpiHeight 144 "$ART/background@2x.png" --out "$WORK/background@2x.png" >/dev/null
      tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$background" >/dev/null 2>&1
    else
      echo "    (no background@2x.png: the window will look soft on Retina screens)"
    fi
    local size=$(sips -g pixelWidth -g pixelHeight "$ART/background.png" | awk '/pixelWidth/ {w=$2} /pixelHeight/ {h=$2} END {print w "x" h}')
    [[ "$size" == "${WINDOW_W}x${WINDOW_H}" ]] || echo "    (background.png is $size; the window is ${WINDOW_W}x${WINDOW_H})"
    options+=(--background "$background")
  else
    echo "    (no Packaging/DMG/background.png yet: plain window)"
  fi
  local volume_icon="$ART/volume.icns"
  [[ -f "$volume_icon" ]] || volume_icon="$app_path/Contents/Resources/AppIcon.icns"
  [[ -f "$volume_icon" ]] && options+=(--volicon "$volume_icon")
  create-dmg "${options[@]}" "$dmg" "$stage" >/dev/null
}
NOTARY_PROFILE="${RESINROOM_NOTARY_PROFILE:-resinroom-notary}"
# Built outside Dropbox: the extended attributes it adds to files make code signing fail.
WORK="$HOME/Library/Caches/ResinroomRelease"
DIST="$PROJECT_DIR/dist"

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/App/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PROJECT_DIR/App/Info.plist")
command -v create-dmg >/dev/null || { echo "create-dmg is missing: brew install create-dmg"; exit 1; }

if (( PREVIEW )); then
  WORK="$HOME/Library/Caches/ResinroomDMGPreview"
  rm -rf "$WORK"; mkdir -p "$WORK" "$DIST"
  echo "==> Building $APP $VERSION ($BUILD) for a DMG preview"
  built=$(bash "$PROJECT_DIR/Scripts/build.sh" 2>&1 | awk '/^App: / {print $2}')
  [[ -d "$built" ]] || { echo "The build failed: run Scripts/build.sh to see why."; exit 1; }
  DMG="$DIST/$APP-$VERSION-preview.dmg"
  echo "==> Laying out the DMG window"
  make_dmg "$built" "$DMG"
  rm -rf "$WORK"
  echo "==> Done: $DMG (unsigned, for looking at only)"
  [[ -n "${RESINROOM_DMG_NO_OPEN:-}" ]] || open "$DMG"
  exit 0
fi

identity_line=$(security find-identity -v -p codesigning | grep -m1 '"Developer ID Application:' || true)
[[ -n "$identity_line" ]] || { echo "No Developer ID Application certificate in the keychain."; exit 1; }
IDENTITY=$(printf "%s\n" "$identity_line" | awk '{print $2}')
TEAM=$(printf "%s\n" "$identity_line" | sed -E 's/.*\(([A-Z0-9]{10})\)".*/\1/')
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
  || { echo "No notarization credentials saved as \"$NOTARY_PROFILE\". See the top of this script."; exit 1; }
echo "==> $APP $VERSION ($BUILD)"

rm -rf "$WORK"
mkdir -p "$WORK" "$DIST"

echo "==> Archiving a Release build"
xcodebuild archive -quiet \
  -project "$PROJECT_DIR/$APP.xcodeproj" -scheme "$APP" -configuration Release \
  -destination "generic/platform=macOS" \
  -archivePath "$WORK/$APP.xcarchive" -derivedDataPath "$WORK/DerivedData" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM" \
  OTHER_CODE_SIGN_FLAGS="--timestamp"

echo "==> Exporting, signed with Developer ID"
cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>manual</string>
    <key>teamID</key><string>$TEAM</string>
    <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -quiet \
  -archivePath "$WORK/$APP.xcarchive" -exportOptionsPlist "$WORK/ExportOptions.plist" -exportPath "$WORK/export"
APP_PATH="$WORK/export/$APP.app"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
codesign --verify --strict --verbose=2 "$APP_PATH/Contents/Helpers/resinroom-import"

echo "==> Notarizing the app"
ditto -c -k --keepParent "$APP_PATH" "$WORK/$APP.zip"
xcrun notarytool submit "$WORK/$APP.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP_PATH"

echo "==> Building the DMG"
DMG="$DIST/$APP-$VERSION.dmg"
make_dmg "$APP_PATH" "$DMG"

echo "==> Signing and notarizing the DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> What Gatekeeper will say on another Mac"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
spctl --assess --type execute --verbose=2 "$APP_PATH"
# Retain only the two Sparkle tools needed to stage the update after cleaning the archive.
mkdir -p "$HOME/Library/Caches/ResinroomSparkle"
cp "$WORK/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/"{generate_keys,sign_update} "$HOME/Library/Caches/ResinroomSparkle/"
# Extra signed copies of the app confuse macOS Local Network privacy for the one you run, so keep only the DMG.
rm -rf "$WORK"
echo "==> Done: $DMG"
