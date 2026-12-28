# NEMODictation

Local NEMO speech recognition behind the existing OS X 10.9 dictation interface.
MIP loads the plugin into DictationIM and System Preferences. Apple's shortcut,
microphone panel, language and microphone selection, sounds, and text insertion
are preserved. Recognition runs locally using the bundled precompiled NEMO runtime.
Preferences hooks follow the host's normal framework loading; the plugin does
not force DictationServices and its dependencies into System Preferences at startup.
The helper uses the SDK's automatic device selection: a discrete GPU through
OpenCL when one is present, otherwise the CPU. Integrated GPUs such as Intel HD
Graphics are slower than the CPU for these models and are not used. The SDK falls
back to the CPU when GPU initialization or execution fails.
The adapter accepts empty NEMO results and normalizes lowercase utterance starts
to Apple's sentence-cased input convention. Apple's existing recognizer routine
then applies casing and spacing for the insertion context.

Streaming keeps the SDK's 160 ms updates and waits for 1.6 seconds of silence
before splitting a phrase. The helper leaves the most recent phrase visible
as provisional text. When the next words arrive, it attaches any punctuation
the model supplied for the previous phrase, commits it, and displays the new
words. Stopping dictation flushes the pending text immediately. Cancelling
discards it. The helper never adds a period just because the user paused.

Both recognition models ship inside the plugin:

- **Nemotron Speech Streaming English 0.6B Q8_0** for English locales.
- **Nemotron 3.5 ASR Streaming 0.6B Q8_0** for the other supported locales.

The bundle is about 1.4 GiB and works offline from its first use. The plugin has
no model downloader, download UI, model cache, or network fallback. Models are
loaded exclusively from `Contents/Resources/Models/`. The English and multilingual
weights are not loaded simultaneously; changing between them replaces the helper.

The main dictation enable/disable switch and initial enable confirmation remain
Apple's. The obsolete “Use Enhanced Dictation” checkbox and explanation are hidden
in the confirmation and System Preferences. NEMO always uses local streaming
recognition, regardless of the previously saved Enhanced Dictation setting.
The Dictation pane also omits Apple's privacy/help buttons and compacts its
language and shortcut rows. The overall pane retains its native height.
The helper keeps the selected model loaded between sessions and exits after two
minutes of inactivity. If a helper that could use the GPU crashes, the plugin creates
`/private/tmp/Wowfunhappy.NEMODictation.<user ID>.cpu-only` and starts later helpers
on the CPU only, until the Mac restarts or the file is deleted. A dictation that was
waiting for the crashed helper continues on the CPU. Microphone audio is held in memory, not saved to recordings.

## Build and install

Place both model files listed in [Models/README.md](Models/README.md) in `Models/`,
then run:

```
./build.sh
```

The build verifies both SHA-256 hashes and packages the model weights and license
notices as regular files in `build/NEMODictation.bundle`. Neither building nor
running the plugin fetches models. Model weights are excluded from ordinary Git
history; distribute the compiled bundle with its complete Resources directory.

Install the bundle in `/usr/share/mip/Bundles/`. Quit DictationIM and reopen System
Preferences if they are running; no logout or reboot is needed. Enable dictation
and select your language in System Preferences as usual.

The plugin targets x86_64 Mavericks. Its build uses the repository's GC-compatible
compiler for System Preferences and Apple's compiler for the helper. `Runtime/`
contains precompiled NEMO binaries, dependencies, public C header, and licenses.
The build does not compile or modify a NEMO source checkout.

## Languages and validation

The existing language selector exposes 32 usable locales. Regional English,
French, German, Italian, and Spanish settings are mapped to supported prompts.
Cantonese is not mapped to Mandarin, and locales that NVIDIA lists as requiring
fine-tuning are not advertised.

Run `./tests/run.sh` for streaming revisions, late punctuation, model selection,
language mapping, GC compatibility, and
adapter tests against an isolated copy of the installed Mavericks DictationIM
classes. For real offline and streaming checks against both packaged models,
pass the NEMO checkout's JFK test recording:

```
./tests/run.sh /path/to/jfk.wav
```

The runtime, microphone startup/cancellation, and English recording recognition
were verified on OS X 10.9.5. Other spoken languages and the complete shortcut-to-
text workflow require interactive validation. The integration uses private
Mavericks interfaces and checks the required recognizer layout before replacing
its factories. Other system versions may need different integration points.

Runtime licenses are in `Runtime/licenses/`; model licenses, attribution, and
pinned model cards are in `Models/Licenses/`. Both are included in the bundle.
