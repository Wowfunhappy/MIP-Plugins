#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
NAME=NEMODictation
BUNDLE="build/$NAME.bundle"
# Both verified model files must already be present. Building never fetches data.
(cd Models && LC_ALL=C /usr/bin/shasum -a 256 -c SHA256SUMS)
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources/NEMO"
cp Info.plist "$BUNDLE/Contents/"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" >/dev/null
cp -R Runtime/bin Runtime/lib Runtime/licenses "$BUNDLE/Contents/Resources/NEMO/"
mkdir -p "$BUNDLE/Contents/Resources/Models"
while read -r MODEL_SHA MODEL_FILE; do
    cp "Models/$MODEL_FILE" "$BUNDLE/Contents/Resources/Models/"
done < Models/SHA256SUMS
cp Models/SHA256SUMS Models/README.md "$BUNDLE/Contents/Resources/Models/"
cp -R Models/Licenses "$BUNDLE/Contents/Resources/Models/"
clang -arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wextra \
    -Wno-unused-parameter -Wno-missing-field-initializers -fobjc-arc -I Runtime/include \
    -framework Foundation -framework AudioToolbox -framework CoreAudio \
    -L Runtime/lib -lnemo_speech_asr_c \
    -Wl,-rpath,@executable_path/../lib \
    -o "$BUNDLE/Contents/Resources/NEMO/bin/nemo-dictation-helper" Helper.m StreamingText.m
CLANG=$(../tools/gc-clang.sh)
"$CLANG" -bundle -arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wextra \
    -Wno-unused-parameter -fobjc-gc -fno-objc-arc -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" NEMODictation.m Models.m
echo "Built $PWD/$BUNDLE"
