#!/bin/bash
# Builds build/iWorkScripting.bundle (x86_64: iWork is 64-bit only) and three
# script libraries, build/Pages Scripting.scptd and so on.
# To install, copy the bundle into /usr/share/mip/Bundles/ and the libraries
# into /Library/Script Libraries/, then relaunch the iWork apps.
set -e
cd "$(dirname "$0")"

NAME=iWorkScripting
SUFFIX="Scripting"
BUNDLE="build/$NAME.bundle"

rm -rf build
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

FLAGS="-arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wno-deprecated-declarations -I../ZKSwizzle"

# ZKSwizzle doesn't use ARC; the plugin does.
clang $FLAGS -fno-objc-arc -c -o build/ZKSwizzle.o ../ZKSwizzle/ZKSwizzle.m
clang -bundle $FLAGS -fobjc-arc \
    -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    *.m build/ZKSwizzle.o
rm build/ZKSwizzle.o

for APP in Pages Keynote Numbers; do
    # The app loads its additions from a bundle of its own inside this one.
    SUB="$BUNDLE/Contents/Resources/$APP.bundle/Contents"
    mkdir -p "$SUB/Resources"
    xmllint --xinclude --nonet Terminology/$APP.sdef > "$SUB/Resources/$APP.sdef"
    cat > "$SUB/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>Wowfunhappy.$NAME.$APP</string>
	<key>CFBundlePackageType</key>
	<string>BNDL</string>
	<key>OSAScriptingDefinition</key>
	<string>$APP.sdef</string>
</dict>
</plist>
PLIST

    # Scripts get the whole dictionary, the app's own and the additions, from
    # a script library:  using terms from script "Pages Scripting"
    # It is put together from the copy of the app that is installed here.
    APPSDEF="/Applications/$APP.app/Contents/Resources/$APP.sdef"
    if [ ! -f "$APPSDEF" ]; then
        echo "$APP isn't in /Applications; not building $APP $SUFFIX.scptd"
        continue
    fi
    LIBRARY="$APP $SUFFIX"
    SCPTD="build/$LIBRARY.scptd"
    osacompile -o "$SCPTD" Terminology/Library.applescript
    xmllint --xinclude --nonet - > "$SCPTD/Contents/Resources/$LIBRARY.sdef" <<SDEF
<?xml version="1.0" encoding="UTF-8"?>
<dictionary title="$APP Terminology" xmlns:xi="http://www.w3.org/2003/XInclude">
    <xi:include href="file://$APPSDEF" xpointer="xpointer(/dictionary/suite)"/>
    <xi:include href="file://$PWD/Terminology/$APP.sdef" xpointer="xpointer(/dictionary/suite)"/>
</dictionary>
SDEF
    cat > "$SCPTD/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>Wowfunhappy.$NAME.$APP.Library</string>
	<key>CFBundleName</key>
	<string>$LIBRARY</string>
	<key>CFBundleShortVersionString</key>
	<string>$(date +%Y.%m.%d)</string>
	<key>OSAScriptingDefinition</key>
	<string>$LIBRARY.sdef</string>
</dict>
</plist>
PLIST
done

echo "Built $BUNDLE and the script libraries"
