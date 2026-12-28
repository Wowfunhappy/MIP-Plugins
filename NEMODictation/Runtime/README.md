Precompiled NeMo-Speech.cpp 0.3.1 Mavericks runtime. The CLI (2026-12-07)
and ASR C SDK (2026-12-24) come from
`/Users/Jonathan/Developer/nemo/MavericksSupport/dist/`. Automatic device
selection uses a discrete GPU, else the CPU. OpenCL results were verified on a
GeForce GTX TITAN Black and, when requested explicitly, Intel HD Graphics 5000.

`lib/libnemo_speech_asr_c.dylib` is the packaged ASR C SDK, copied directly with
its matching public header. `BuildInputs.json` records the packaged inputs
and their SHA-256 hashes. The SDK adds a read-only C accessor for the same
`Result::late_punctuation` field that the CLI already uses. Its value is
owned by the result and belongs to the preceding phrase, even when delivered
with a new interim or the final empty result.

The adjacent Mavericks checkout already contains this change. To reproduce
it on a matching checkout without the accessor, apply `late-punctuation.patch`
with `git apply` from the NeMo root and run `MavericksSupport/build.sh`.
Refresh the packaged SDK, header, build inputs and checksums together.
The plugin build uses only the precompiled files here.

The executable and SDK each contain their C++ runtime, CPU variants and OpenCL
kernels. Their dynamic dependencies are Mavericks' system libraries/frameworks.
The helper uses the stable ASR C ABI in `include/nemo_speech/asr.h`; it does not
load C++ libraries into DictationIM. Keep the binary, SDK and header in sync.

Model weights and model notices are packaged separately from `../Models/`.
`SHA256SUMS` records regular files in this runtime snapshot. Original runtime and
third-party licenses, including the CLI's current embedded notices and the SDK's
packaged notices, are in `licenses/`.
