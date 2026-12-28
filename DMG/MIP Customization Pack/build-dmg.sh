#!/bin/bash
# Builds "build/MIP Customization Pack.dmg": the plugins in PLUGINS, each built
# from this repository by its own build script, the prebuilt bundles in
# Resources/, Resources/Readme.txt and a link to /usr/share/mip/Bundles, laid
# out in a window whose background (background.m) shows the plugins being
# dragged onto the link.
#
#   ./build-dmg.sh
#
# Finder lays out the window, so the disk image is mounted and its window
# opened on screen for a few seconds. No other volume may be mounted with the
# pack's name while this runs.
#
# SnowLeopardScrollBars and SnowLeopardWindows build from artwork that their
# extract.sh takes from a Mac OS X 10.6 install DVD; run those first if the
# plugins' build/assets folders are missing.
set -e
cd "$(dirname "$0")"

NAME="MIP Customization Pack"
REPO="$(cd ../.. && pwd)"
BUILD="$PWD/build"
STAGE="$BUILD/stage"
RW="$BUILD/rw.dmg"
OUT="$BUILD/$NAME.dmg"
MOUNT="/Volumes/$NAME"
# A finished image larger than this gets a warning.
SIZE_LIMIT=$((24 * 1024 * 1024))

# Built here, from REPO/<plugin>/.
PLUGINS=(
    AggregateVolume
    ArchiveUtilityPlus
    ColorfulSidebar
    Goodbye
    GreenFullscreen
    iWorkScripting
    KeynoteScrollPresentation
    NoBluetoothLowBatteryWarnings
    PreviewPlus
    SnowLeopardScrollBars
    SnowLeopardWindows
    WFHAutomator
    WFHCalendar
    WFHDock
    WFHFinder
    WFHNotes
)
# Third-party, prebuilt, in Resources/.
PREBUILT=(
    SafariTabSwitching
)

# Window layout, in points from the top left of the window's content. Finder
# wraps a label at about 154 points, so columns are wider than that. The margin
# under the plugins is wide enough to leave a gap above the path bar, which
# covers the bottom 22 points in Finder windows that show it.
WIN_W=1142
WIN_H=530
WIN_LEFT=80           # on screen
WIN_TOP=110
ICON_SIZE=64
TEXT_SIZE=12
GRID_COLS=5           # all plugins, alphabetically, in rows; a short last row is centred
GRID_X=116            # centre of the first icon
GRID_Y=80
PITCH_X=164
PITCH_Y=112
TARGET_X=1040         # the Bundles link
TARGET_Y=254
README_X=1040
README_Y=416

if [ -e "$MOUNT" ]; then
    echo "$MOUNT is already mounted; eject it and run this again." >&2
    exit 1
fi

# --- The plugins ---------------------------------------------------------------

rm -rf "$STAGE" "$RW" "$OUT"
mkdir -p "$STAGE"

for plugin in "${PLUGINS[@]}"; do
    echo "== $plugin"
    script=$(ls "$REPO/$plugin/"[Bb]uild.sh)
    "$script"
    ditto "$REPO/$plugin/build/$plugin.bundle" "$STAGE/$plugin.bundle"
done
for plugin in "${PREBUILT[@]}"; do
    ditto "Resources/$plugin.bundle" "$STAGE/$plugin.bundle"
done

find "$STAGE" -name .DS_Store -delete
xattr -cr "$STAGE"
chmod -R u=rwX,go=rX "$STAGE"

ALL=($(cd "$STAGE" && ls -d *.bundle | sed 's/\.bundle$//' | LC_ALL=C sort -f))
GRID_ROWS=$(( (${#ALL[@]} + GRID_COLS - 1) / GRID_COLS ))

cp Resources/Readme.txt "$STAGE/Readme.txt"
chmod 644 "$STAGE/Readme.txt"
xattr -c "$STAGE/Readme.txt"
# So TextEdit reads it as UTF-8.
xattr -w com.apple.TextEncoding "utf-8;134217984" "$STAGE/Readme.txt"
ln -s /usr/share/mip/Bundles "$STAGE/Bundles"

# --- The background ------------------------------------------------------------

echo "== Background"
clang -arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -fno-objc-arc -framework Cocoa \
    -o "$BUILD/background" background.m
export WIN_W WIN_H GRID_X GRID_Y PITCH_X PITCH_Y GRID_COLS GRID_ROWS TARGET_X TARGET_Y
"$BUILD/background" "$BUILD/background.png" 1
"$BUILD/background" "$BUILD/background@2x.png" 2
mkdir -p "$STAGE/.background"
# One TIFF with both sizes, so Retina displays get the sharp one.
tiffutil -cathidpicheck "$BUILD/background.png" "$BUILD/background@2x.png" \
    -out "$STAGE/.background/background.tiff" 2> /dev/null
SetFile -a V "$STAGE/.background"

# --- The disk image ------------------------------------------------------------

echo "== Disk image"
# Room for the files plus Finder's .DS_Store; free space compresses to nothing.
SIZE_KB=$(( $(du -sk "$STAGE" | cut -f1) + 4096 ))
hdiutil create -quiet -srcfolder "$STAGE" -volname "$NAME" -fs HFS+ \
    -format UDRW -size ${SIZE_KB}k "$RW"
DEVICE=$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | awk '/^\/dev\// && !found {print $1; found = 1}')
detach() { [ -n "$DEVICE" ] && hdiutil detach "$DEVICE" -quiet -force; DEVICE=; }
trap detach EXIT
[ -d "$MOUNT" ] || { echo "$NAME did not mount at $MOUNT." >&2; exit 1; }

# Finder records the layout in the volume's .DS_Store as it applies it.
{
    echo "tell application \"Finder\""
    echo "  tell disk \"$NAME\""
    echo "    open"
    echo "    set win to container window"
    echo "    set current view of win to icon view"
    echo "    set toolbar visible of win to false"
    echo "    set statusbar visible of win to false"
    echo "    set bounds of win to {$WIN_LEFT, $WIN_TOP, $((WIN_LEFT + WIN_W)), $((WIN_TOP + WIN_H))}"
    echo "    set opts to icon view options of win"
    echo "    set arrangement of opts to not arranged"
    echo "    set icon size of opts to $ICON_SIZE"
    echo "    set text size of opts to $TEXT_SIZE"
    echo "    set label position of opts to bottom"
    echo "    set shows item info of opts to false"
    echo "    set shows icon preview of opts to false"
    echo "    set background picture of opts to file \".background:background.tiff\""
    LAST_ROW=$(( ${#ALL[@]} - (GRID_ROWS - 1) * GRID_COLS ))
    i=0
    for plugin in "${ALL[@]}"; do
        row=$(( i / GRID_COLS ))
        x=$(( GRID_X + (i % GRID_COLS) * PITCH_X ))
        if [ $row = $((GRID_ROWS - 1)) ]; then
            x=$(( x + (GRID_COLS - LAST_ROW) * PITCH_X / 2 ))
        fi
        y=$(( GRID_Y + row * PITCH_Y ))
        echo "    set position of item \"$plugin.bundle\" to {$x, $y}"
        echo "    set extension hidden of item \"$plugin.bundle\" to true"
        i=$((i + 1))
    done
    echo "    set position of item \"Bundles\" to {$TARGET_X, $TARGET_Y}"
    echo "    set position of item \"Readme.txt\" to {$README_X, $README_Y}"
    echo "    update without registering applications"
    echo "    delay 2"
    echo "    close"
    echo "  end tell"
    echo "end tell"
} | osascript

for i in $(seq 1 20); do
    [ -s "$MOUNT/.DS_Store" ] && break
    sleep 1
done
[ -s "$MOUNT/.DS_Store" ] || { echo "Finder did not save the window layout." >&2; exit 1; }

rm -rf "$MOUNT/.fseventsd" 2> /dev/null || true
chmod -R go-w "$MOUNT" 2> /dev/null || true
sync
detach
trap - EXIT

# bzip2 (UDBZ) is the smallest format that OS X 10.9 can open.
hdiutil convert -quiet "$RW" -format UDBZ -o "$OUT"
rm -f "$RW"

BYTES=$(stat -f %z "$OUT")
echo
echo "Built $OUT ($(echo "scale=2; $BYTES / 1048576" | bc) MB)"
if [ "$BYTES" -gt "$SIZE_LIMIT" ]; then
    echo "Warning: this is over 24 MB." >&2
fi
