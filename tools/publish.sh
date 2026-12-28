#!/bin/bash
# Builds every plugin and puts the results where they are kept:
#
#   - "MIP Customization Pack.dmg", built by the pack's build-dmg.sh, goes into
#     the Mavericks Forever site's downloads, and the "Last Updated" date on
#     the pack's card in the site's index.html becomes today's.
#   - Every plugin in the pack, and those in NOT_IN_PACK, goes into the
#     Archive's MIP folder.
#   - The same plugins are installed on this Mac, in /usr/share/mip/Bundles.
#     This uses sudo. Apps load an installed plugin when they next start.
#
#   tools/publish.sh
#
# Which plugins are in the pack is the PLUGINS list in its build-dmg.sh; a
# plugin kept out of the pack belongs in NOT_IN_PACK here. The pack's
# Readme.txt and the Archive's "Notes & Instructions.txt" are written by hand:
# this warns when the Readme and the pack disagree about which plugins there
# are.
#
# Nothing is committed or deployed, and no plugin is removed from the Archive
# or from this Mac: one that has been renamed or dropped stays in both until
# it is deleted by hand, and this warns about it. Plugins from elsewhere that
# belong there are named in THIRD_PARTY, and get no warning.
set -e
cd "$(dirname "$0")/.."

REPO="$PWD"
PACK="$REPO/DMG/MIP Customization Pack"
DMG="$PACK/build/MIP Customization Pack.dmg"
STAGE="$PACK/build/stage"
SITE="$HOME/Developer/Mavericks Forever/public"
ARCHIVE="/Volumes/Archive/Software/Mac OS X/System Customizations/MIP"
INSTALLED="/usr/share/mip/Bundles"

# Built from REPO/<plugin>/, archived and installed, but not in the pack.
NOT_IN_PACK=(
    FusionRunInBackground
    NEMODictation
    WFHDictionary
)
# Not built here, and not in the pack, but meant to be in the Archive or
# installed.
THIRD_PARTY=(
    Binventory
)

[ -d "$SITE/downloads" ] || { echo "$SITE/downloads is missing." >&2; exit 1; }
[ -d "$ARCHIVE" ] || { echo "$ARCHIVE is missing; is the Archive mounted?" >&2; exit 1; }

# Makes the folder at $2 the same as the one at $1, copying only files whose
# contents differ.
mirror() {
    rsync -rlpt --checksum --delete --exclude .DS_Store "$1/" "$2/"
}

# The same, into a folder that belongs to root.
install() {
    sudo rsync -rlpt --checksum --delete --exclude .DS_Store "$1/" "$2/"
    sudo chown -R root:wheel "$2"
}

# Warns about each plugin in the folder $2 (called $1) that is neither one of
# those in UPDATED nor in THIRD_PARTY.
leftovers() {
    local bundle name
    for bundle in "$2"/*.bundle; do
        name=$(basename "$bundle" .bundle)
        case " ${UPDATED[*]} ${THIRD_PARTY[*]} " in
            *" $name "*) ;;
            *) echo "Warning: $name is $1 but this does not put it there; delete it if it has been renamed or dropped: $bundle" >&2 ;;
        esac
    done
}

# --- Build ---------------------------------------------------------------------

"$PACK/build-dmg.sh"
for plugin in "${NOT_IN_PACK[@]}"; do
    echo "== $plugin"
    "$(ls "$REPO/$plugin/"[Bb]uild.sh)"
done

# --- The site ------------------------------------------------------------------

echo "== Mavericks Forever"
cp "$DMG" "$SITE/downloads/"
TODAY=$(date "+%B %-d, %Y")
sed -i '' "/<h3>MIP Customization Pack<\/h3>/,/Last Updated/ s/Last Updated [^<]*</Last Updated $TODAY</" \
    "$SITE/index.html"
grep -A3 "<h3>MIP Customization Pack</h3>" "$SITE/index.html" | grep -q "Last Updated $TODAY<" ||
    echo "Warning: the pack's Last Updated date in index.html was not found; set it by hand." >&2

# --- The Archive and this Mac --------------------------------------------------

echo "== Archive and $INSTALLED"
sudo -v
sudo mkdir -p "$INSTALLED"
UPDATED=()
for bundle in "$STAGE"/*.bundle; do
    UPDATED+=("$(basename "$bundle" .bundle)")
done
UPDATED+=("${NOT_IN_PACK[@]}")
for plugin in "${UPDATED[@]}"; do
    bundle="$STAGE/$plugin.bundle"
    [ -d "$bundle" ] || bundle="$REPO/$plugin/build/$plugin.bundle"
    mirror "$bundle" "$ARCHIVE/$plugin.bundle"
    install "$bundle" "$INSTALLED/$plugin.bundle"
done

# --- Report --------------------------------------------------------------------

echo
echo "Pack:     $SITE/downloads/$(basename "$DMG")"
echo "Archive:  ${#UPDATED[@]} plugins updated in $ARCHIVE"
echo "This Mac: ${#UPDATED[@]} plugins installed in $INSTALLED"

# Each plugin's heading in the Readme is its bundle's name.
IN_PACK=$(cd "$STAGE" && ls -d *.bundle | sed 's/\.bundle$//' | LC_ALL=C sort)
IN_README=$(grep -B1 -E '^-{3,}$' "$PACK/Resources/Readme.txt" | grep -v -E '^-+$' | LC_ALL=C sort)
ONLY_PACK=$(comm -23 <(echo "$IN_PACK") <(echo "$IN_README"))
ONLY_README=$(comm -13 <(echo "$IN_PACK") <(echo "$IN_README"))
[ -z "$ONLY_PACK" ] || echo "Warning: in the pack but not in its Readme: "$ONLY_PACK >&2
[ -z "$ONLY_README" ] || echo "Warning: in the Readme but not in the pack: "$ONLY_README >&2

leftovers "in the Archive" "$ARCHIVE"
leftovers "installed" "$INSTALLED"
