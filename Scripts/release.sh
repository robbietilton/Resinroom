#!/bin/zsh
# Builds a signed, notarized Resinroom DMG that opens without warnings on any Mac. Output: dist/Resinroom-<version>.dmg
#
# Needs, all kept out of this repository:
#   - a "Developer ID Application" certificate in the login keychain (its team is read from it)
#   - notarization credentials saved in the keychain once, for that team:
#       xcrun notarytool store-credentials "<profile>" --apple-id "…" --team-id "<team>"
#     The profile defaults to the one saved for Compositor (same team); RESINROOM_NOTARY_PROFILE picks another.
#   - create-dmg (brew install create-dmg) and the Rust toolchain (for the bundled model importer)
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP=Resinroom
NOTARY_PROFILE="${RESINROOM_NOTARY_PROFILE:-compositor-notary}"
# Built outside Dropbox: the extended attributes it adds to files make code signing fail.
WORK="$HOME/Library/Caches/ResinroomRelease"
DIST="$PROJECT_DIR/dist"

identity_line=$(security find-identity -v -p codesigning | grep -m1 '"Developer ID Application:' || true)
[[ -n "$identity_line" ]] || { echo "No Developer ID Application certificate in the keychain."; exit 1; }
IDENTITY=$(print -r -- "$identity_line" | awk '{print $2}')
TEAM=$(print -r -- "$identity_line" | sed -E 's/.*\(([A-Z0-9]{10})\)".*/\1/')
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
  || { echo "No notarization credentials saved as \"$NOTARY_PROFILE\". See the top of this script."; exit 1; }
command -v create-dmg >/dev/null || { echo "create-dmg is missing: brew install create-dmg"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/App/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PROJECT_DIR/App/Info.plist")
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
STAGE="$WORK/dmg"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"
DMG="$DIST/$APP-$VERSION.dmg"
rm -f "$DMG"
create-dmg \
  --volname "$APP" \
  --window-pos 200 120 --window-size 600 380 \
  --icon-size 128 --text-size 13 \
  --icon "$APP.app" 160 180 --hide-extension "$APP.app" \
  --app-drop-link 440 180 \
  "$DMG" "$STAGE"

echo "==> Signing and notarizing the DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> What Gatekeeper will say on another Mac"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
spctl --assess --type execute --verbose=2 "$APP_PATH"
# Extra signed copies of the app confuse macOS Local Network privacy for the one you run, so keep only the DMG.
rm -rf "$WORK"
echo "==> Done: $DMG"
