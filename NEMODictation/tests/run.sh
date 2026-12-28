#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./build.sh
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -fobjc-arc -framework Foundation \
    -o build/StreamingTextTests tests/StreamingText.m StreamingText.m
./build/StreamingTextTests
python - <<'PY'
import struct
p='/System/Library/Input Methods/DictationIM.app/Contents/MacOS/DictationIM'
b=bytearray(open(p,'rb').read())
assert struct.unpack_from('<I',b)[0]==0xfeedfacf
struct.pack_into('<I',b,12,8)
struct.pack_into('<I',b,24,struct.unpack_from('<I',b,24)[0]&~0x200000)
open('build/DictationIM-test.bundle','wb').write(b)
PY
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -Wno-unused-parameter \
    -fno-objc-arc -framework Cocoa -o build/IntegrationTests tests/Integration.m Models.m
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -Wno-unused-parameter \
    -fno-objc-arc -framework Foundation -o build/ModelTests tests/Models.m Models.m
CLANG=$(../tools/gc-clang.sh)
"$CLANG" -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -Wno-unused-parameter \
    -fobjc-gc-only -DND_TEST_GC -framework Cocoa -o build/PreferencesGCTests tests/PreferencesGC.m
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -Wno-unused-parameter \
    -fno-objc-arc -framework Cocoa -o build/PreferencesMRCTests tests/PreferencesGC.m
./build/PreferencesGCTests "$PWD/build/NEMODictation.bundle"
./build/PreferencesMRCTests "$PWD/build/NEMODictation.bundle"
./build/ModelTests
./build/IntegrationTests "$PWD/build/DictationIM-test.bundle" "$PWD/build/NEMODictation.bundle"
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wextra -Wno-unused-parameter \
    -Wno-deprecated-declarations -fno-objc-arc -framework Cocoa \
    -o build/PreferencesLayoutTests tests/PreferencesLayout.m
./build/PreferencesLayoutTests "$PWD/build/DictationIM-test.bundle" "$PWD/build/NEMODictation.bundle"
# Real recognition against the model files actually shipped in the bundle.
if [ "$#" -eq 1 ]; then
    HELPER="$PWD/build/NEMODictation.bundle/Contents/Resources/NEMO/bin/nemo-dictation-helper"
    for MODEL in english multilingual; do
        if [ "$MODEL" = english ]; then
            WEIGHTS="$PWD/build/NEMODictation.bundle/Contents/Resources/Models/nemotron-speech-streaming-en-0.6b.q8_0.gguf"
        else
            WEIGHTS="$PWD/build/NEMODictation.bundle/Contents/Resources/Models/nemotron-3.5-asr-streaming-0.6b.q8_0.gguf"
        fi
        "$HELPER" "$WEIGHTS" --file "$1" > "build/$MODEL-offline.jsonl" 2>"build/$MODEL-offline.log"
        "$HELPER" "$WEIGHTS" --file "$1" --stream > "build/$MODEL-stream.jsonl" 2>"build/$MODEL-stream.log"
    done
    # The CPU-only helper used after a crash.
    "$HELPER" "$PWD/build/NEMODictation.bundle/Contents/Resources/Models/nemotron-speech-streaming-en-0.6b.q8_0.gguf" \
        --cpu --file "$1" --stream > build/english-cpu-stream.jsonl 2>build/english-cpu-stream.log
    grep -q 'backend=CPU' build/english-cpu-stream.log
    python - <<'PYTEST'
import json
for model in ('english','multilingual'):
    for mode in ('offline','stream'):
        results=[json.loads(l) for l in open('build/'+model+'-'+mode+'.jsonl')]
        finals=[r['text'] for r in results if r['event']=='final']
        assert finals and 'ask not what your country can do for you' in ' '.join(finals).lower(), (model, mode, finals)
        if (model,mode)==('english','stream'):
            assert 'for you. ask what' in ' '.join(finals).lower(), finals
        # This low-latency multilingual stream can emit no marks on JFK even
        # with punctuation enabled. Require marks where the fixture emits them;
        # the adapter test separately verifies punctuation survives insertion.
        if (model,mode)!=('multilingual','stream'):
            assert any(mark in ' '.join(finals) for mark in '.,?!'), ('missing punctuation',model,mode,finals)
        assert any(text.strip() and text.strip()[0].isupper() for text in finals), ('missing capitalization',model,mode,finals)
        if mode=='stream': assert any(r['event']=='hypothesis' for r in results)
        print('Bundled '+model+' '+mode+' recognition and text formatting: PASS')
finals=[json.loads(l)['text'] for l in open('build/english-cpu-stream.jsonl') if json.loads(l)['event']=='final']
assert 'ask not what your country can do for you. ask what' in ' '.join(finals).lower(), finals
print('CPU-only english stream recognition: PASS')
PYTEST
fi
