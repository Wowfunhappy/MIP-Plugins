#!/bin/bash
# Builds the plugin, installs it (asks for an administrator's password),
# relaunches Pages, Keynote and Numbers, and runs every test script in the
# app it is addressed to. Each script makes its own documents, closes them
# without saving and returns "OK".
#
#     tests/run.sh              all of them
#     tests/run.sh Tables Text  only tests/Tables*.applescript and tests/Text*.applescript
#
# Quit the three apps first if they have documents you care about: they are
# quit here without saving.
cd "$(dirname "$0")/.."

./build.sh || exit 1
python tests/terminology.py || exit 1

sudo mkdir -p /usr/share/mip/Bundles "/Library/Script Libraries"
sudo rm -rf /usr/share/mip/Bundles/iWorkScripting.bundle
sudo cp -R build/iWorkScripting.bundle /usr/share/mip/Bundles/
for APP in Pages Keynote Numbers; do
    sudo rm -rf "/Library/Script Libraries/$APP Scripting.scptd"
    sudo cp -R "build/$APP Scripting.scptd" "/Library/Script Libraries/"
    osascript -e "tell application \"$APP\" to quit saving no" 2> /dev/null
done
sleep 2
for APP in Pages Keynote Numbers; do
    open -g -a $APP
done
sleep 8

FAILED=0
for TEST in tests/*.applescript; do
    NAME=$(basename "$TEST" .applescript)
    if [ $# -gt 0 ]; then
        WANTED=no
        for PREFIX in "$@"; do
            case "$NAME" in "$PREFIX"*) WANTED=yes ;; esac
        done
        [ $WANTED = yes ] || continue
    fi
    RESULT=$(osascript "$TEST" 2>&1)
    if [ "$RESULT" = "OK" ]; then
        echo "$NAME: OK"
    else
        echo "$NAME: FAILED"
        echo "    $RESULT"
        FAILED=1
    fi
done
exit $FAILED
