# Bundled recognition models

Both model files are distributed unchanged from NVIDIA's GGUF artifacts. The
plugin selects the English model for English locales and the multilingual model
for all other supported locales. Both use Q8_0 quantization.

| File | Source repository | Pinned revision | Bytes |
| --- | --- | --- | ---: |
| nemotron-speech-streaming-en-0.6b.q8_0.gguf | https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b | ebe59e5a817142986528bbbee5dba8db7b38ed50 | 699872960 |
| nemotron-3.5-asr-streaming-0.6b.q8_0.gguf | https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b | 1c8deaecc64b91f034d73e08dd8b64625eb3395d | 741548352 |

`SHA256SUMS` pins the exact files; `build.sh` verifies them before packaging.
Weights are kept out of ordinary Git history because of their size, but are
included as regular files in the compiled bundle. A source checkout must have
both verified files in this directory before building. There is no fetching code
in the build or plugin.

Model license agreements, original model cards, and attribution notices are in
`Licenses/` and are packaged with the weights. The runtime's separate licenses
are under `Runtime/licenses/`.
