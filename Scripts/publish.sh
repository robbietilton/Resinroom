#!/bin/bash
# bash Scripts/publish.sh stages the signed update locally. --publish uploads it and pushes the feed.
# RELEASE_NOTES supplies plain text, one change per line. Increase both app and extension builds each release.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=robbietilton/Resinroom
version=$(plutil -extract CFBundleShortVersionString raw App/Info.plist)
build=$(plutil -extract CFBundleVersion raw App/Info.plist)
tag="v$version"
src="dist/Resinroom-$version.dmg"
bin="${SPARKLE_BIN:-$HOME/Library/Caches/ResinroomSparkle}"
if [[ ! -x "$bin/sign_update" && -z "${SPARKLE_BIN:-}" ]]; then
  bin="${TMPDIR:-/tmp}/Resinroom-build/SourcePackages/artifacts/sparkle/Sparkle/bin"
fi
[[ -x "$bin/sign_update" ]] || { echo "Run bash Scripts/build.sh or set SPARKLE_BIN."; exit 1; }
[[ "$("$bin/generate_keys" --account resinroom -p)" == "$(plutil -extract SUPublicEDKey raw App/Info.plist)" ]] || { echo "Wrong Sparkle key"; exit 1; }
xcrun stapler validate "$src"
spctl --assess --type open --context context:primary-signature "$src"
stage=dist/update
mkdir -p "$stage"
mount=$(mktemp -d)
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$mount" "$src" >/dev/null
trap 'hdiutil detach "$mount" >/dev/null; rmdir "$mount"' EXIT
app="$mount/Resinroom.app"
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
for key in CFBundleVersion CFBundleShortVersionString SUPublicEDKey SUFeedURL; do
  [[ "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" == "$(plutil -extract "$key" raw App/Info.plist)" ]] || { echo "Mismatched $key"; exit 1; }
done
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
hdiutil detach "$mount" >/dev/null
trap - EXIT
rmdir "$mount"
dmg="$stage/Resinroom.dmg"
cp "$src" "$dmg"
sig=$("$bin/sign_update" --account resinroom -p "$dmg")
"$bin/sign_update" --account resinroom --verify "$dmg" "$sig"
notes="${RELEASE_NOTES:?Set RELEASE_NOTES to one change per line}"
[[ "$notes" != *']]>'* ]] || exit 1
cat > "$stage/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Resinroom</title>
    <item>
      <title>Version $version</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <link>https://github.com/$repo/releases/tag/$tag</link>
      <changes><![CDATA[$notes]]></changes>
      <enclosure url="https://github.com/$repo/releases/download/$tag/Resinroom.dmg" sparkle:edSignature="$sig" length="$(stat -f%z "$dmg")" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$stage/appcast.xml"
printf '%s\n' "$notes" | sed 's/^/- /' > "$stage/notes.md"
echo "Verified $tag ($build) in $stage"
[[ "${1:-}" == --publish ]] || exit 0
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || { echo "Use a clean main branch."; exit 1; }
[[ "$(git rev-parse HEAD)" == "$(git ls-remote origin refs/heads/main | cut -f1)" ]] || exit 1
if [[ -f appcast.xml ]]; then
  old=$(xmllint --xpath 'string(/rss/channel/item[1]/*[local-name()="version"])' appcast.xml)
  [[ "$build" -gt "${old:-0}" ]] || { echo "Increase the build number."; exit 1; }
fi
gh release create "$tag" "$dmg" --repo "$repo" --target "$(git rev-parse HEAD)" --title "Resinroom $version" --notes-file "$stage/notes.md"
cp "$stage/appcast.xml" appcast.xml
git add appcast.xml
git commit -m "Publish Resinroom $version update feed" -- appcast.xml
git push origin main
