#!/bin/bash
# Packs the built app into a drag-to-install disk image. Run build.sh first.
# macOS may ask once whether this can control Finder, which arranges the window.
set -euo pipefail
cd "$(dirname "$0")"
NAME="BIU Mac Remote Desktop Office Connect"
OUT="BIU-Mac-Remote-Desktop-Office-Connect.dmg"
VOLUME="/Volumes/$NAME"
[ -d "$NAME.app" ] || { echo "Run build.sh first"; exit 1; }
[ ! -e "$VOLUME" ] || { echo "Eject \"$NAME\" first"; exit 1; }
WORK="$(mktemp -d)"
trap 'hdiutil detach "$VOLUME" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/files/.background"
ditto "$NAME.app" "$WORK/files/$NAME.app"
ln -s /Applications "$WORK/files/Applications"
swift dmg-background.swift "$WORK/files/.background/background.tiff"
hdiutil create -quiet -volname "$NAME" -srcfolder "$WORK/files" -fs HFS+ -format UDRW -size 20m "$WORK/draft.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$WORK/draft.dmg"
osascript - "$NAME" <<'APPLESCRIPT'
on run argv
    set volumeName to item 1 of argv
    with timeout of 60 seconds
        tell application "Finder"
            tell disk volumeName
                open
                set w to container window
                set current view of w to icon view
                set toolbar visible of w to false
                set statusbar visible of w to false
                set bounds of w to {300, 200, 900, 608}
                set o to icon view options of w
                set arrangement of o to not arranged
                set icon size of o to 112
                set text size of o to 13
                set background picture of o to file ".background:background.tiff"
                set position of item (volumeName & ".app") of w to {150, 175}
                set position of item "Applications" of w to {450, 175}
                update without registering applications
                delay 2
                close
            end tell
        end tell
    end timeout
end run
APPLESCRIPT
sync
for _ in 1 2 3 4 5; do hdiutil detach "$VOLUME" -quiet && break; sleep 1; done
rm -f "$OUT"
hdiutil convert -quiet "$WORK/draft.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT"
echo "Built $PWD/$OUT"
