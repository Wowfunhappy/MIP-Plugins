#!/bin/bash
set -e
cd "$(dirname "$0")/.."
./build.sh
# Load a temporary bundle copy of Preview's classes in the test process.
# Neither the installed app nor a running Preview process is changed.
python - <<'PY'
import struct
binary = bytearray(open('/Applications/Preview.app/Contents/MacOS/Preview', 'rb').read())
assert struct.unpack_from('<I', binary, 0)[0] == 0xfeedfacf
struct.pack_into('<I', binary, 12, 8) # MH_BUNDLE
flags = struct.unpack_from('<I', binary, 24)[0]
struct.pack_into('<I', binary, 24, flags & ~0x200000) # Clear MH_PIE.
open('build/Preview-test.bundle', 'wb').write(binary)
PY
TEST_APP="$PWD/build/FindTests.app"
mkdir -p "$TEST_APP/Contents/MacOS"
cat > "$TEST_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>Wowfunhappy.PreviewPlus.FindTests</string>
<key>CFBundleExecutable</key><string>FindTests</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleAllowMixedLocalizations</key><true/>
</dict></plist>
PLIST
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra \
    -Wno-unused-parameter -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa -framework Quartz -framework CoreText \
    -o "$TEST_APP/Contents/MacOS/FindTests" tests/FindTests.m
CURSOR_APP="$PWD/build/CursorTests.app"
mkdir -p "$CURSOR_APP/Contents/MacOS"
sed -e 's/FindTests/CursorTests/g' "$TEST_APP/Contents/Info.plist" > "$CURSOR_APP/Contents/Info.plist"
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra \
    -Wno-unused-parameter -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa \
    -o "$CURSOR_APP/Contents/MacOS/CursorTests" tests/CursorTests.m
find Resources -name '*.strings' -exec plutil -lint '{}' + > /dev/null
PREVIEWPLUS_WORD_TITLE='Any Word' PREVIEWPLUS_EXACT_TITLE='Exact Match' \
    "$TEST_APP/Contents/MacOS/FindTests" "$PWD/build/Preview-test.bundle" "$PWD/build/PreviewPlus.bundle" -AppleLanguages '(en)'
PREVIEWPLUS_WORD_TITLE='N’importe quel mot' PREVIEWPLUS_EXACT_TITLE='Correspondance exacte' \
    "$TEST_APP/Contents/MacOS/FindTests" "$PWD/build/Preview-test.bundle" "$PWD/build/PreviewPlus.bundle" -AppleLanguages '(fr)'
PREVIEWPLUS_WORD_TITLE='いずれかの単語' PREVIEWPLUS_EXACT_TITLE='完全一致' \
    "$TEST_APP/Contents/MacOS/FindTests" "$PWD/build/Preview-test.bundle" "$PWD/build/PreviewPlus.bundle" -AppleLanguages '(ja)'
"$CURSOR_APP/Contents/MacOS/CursorTests" "$PWD/build/Preview-test.bundle" "$PWD/build/PreviewPlus.bundle"
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra \
    -Wno-unused-parameter -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa -framework Quartz \
    -o build/PDFSecurityR6Tests tests/PDFSecurityR6Tests.m
./build/PDFSecurityR6Tests baseline
if [ -f /usr/share/mip/loader.dylib ]; then
    DYLD_INSERT_LIBRARIES=/usr/share/mip/loader.dylib \
        ./build/PDFSecurityR6Tests plugin "$PWD/build/PreviewPlus.bundle"
else
    echo "Skipping PDFSecurityR6Tests plugin check (/usr/share/mip/loader.dylib not found)."
fi
