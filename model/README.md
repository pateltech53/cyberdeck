# Cyberdeck model: your LoRA, ready for Ollama on the Pi

This folder turns your fine-tuned LoRA adapter into one file the Pi can run:
`cyberdeck-smollm2-360m-q8_0.gguf`. The work happens **once, on a Mac or Linux PC**;
the Pi only downloads the finished file.

```
adapter (6.6 MB) + SmolLM2-360M-Instruct (724 MB)
   └─ merge ─▶ merged model (float32)
                └─ convert ─▶ GGUF f32 (1.4 GB)
                               └─ quantise ─▶ Q8_0 (~370 MB, default) and Q4_K_M (~260 MB)
                                               └─ ollama create cyberdeck -f Modelfile
```

## Your adapter (checked)

From `cyberdeck_v3_export.zip`:

| Property | Value |
|---|---|
| Base model | `HuggingFaceTB/SmolLM2-360M-Instruct` |
| Method | LoRA, rank 8, alpha 16 (scale 2.0), dropout 0.05, PEFT 0.14.0 |
| Layers changed | `q_proj`, `k_proj`, `v_proj`, `o_proj` in all 32 layers (attention only) |
| Weights | 256 float32 tensors, 1,638,400 parameters, no NaN/Inf, all trained (no all-zero B matrices) |
| Tokenizer | identical to the base model's: 49,152 tokens, ChatML (`<|im_start|>`, `<|im_end|>`) |

SHA-256 of `adapter_model.safetensors`:
`1b287673a39c5e476e3168a077279956706c6df020b7a805eb3e3461610d9790`

## Files you need to provide

Nothing here is committed to git (see `.gitignore`).

**1. `model/adapter/`: your adapter.** Unzip `cyberdeck_v3_export.zip` into it:

```
model/adapter/adapter_config.json
model/adapter/adapter_model.safetensors
model/adapter/tokenizer.json
model/adapter/tokenizer_config.json
model/adapter/special_tokens_map.json
model/adapter/vocab.json
model/adapter/merges.txt
model/adapter/README.md
```

**2. `model/base/`: the original SmolLM2-360M-Instruct.** From
<https://huggingface.co/HuggingFaceTB/SmolLM2-360M-Instruct/tree/main>, download:

```
model/base/config.json
model/base/generation_config.json
model/base/model.safetensors          (about 724 MB)
model/base/tokenizer.json
model/base/tokenizer_config.json
model/base/special_tokens_map.json
model/base/vocab.json
model/base/merges.txt
```

On a network that allows huggingface.co, one command does it:

```bash
.venv/bin/hf download HuggingFaceTB/SmolLM2-360M-Instruct --local-dir base --include "*.json" "*.safetensors" "*.txt"
```

The merge script checks that the base tokenizer is byte-for-byte the same as the
adapter's, so a wrong or modified base model is caught before anything is built.

## Steps (Mac)

**1. Tools (once):**

```bash
brew install llama.cpp
```

```bash
uv venv .venv --python 3.11 && uv pip install --python .venv/bin/python torch==2.5.1 transformers==4.47.1 peft==0.14.0 safetensors accelerate huggingface_hub numpy sentencepiece "protobuf<6"
```

```bash
git clone --depth 1 --branch b12977 https://github.com/ggml-org/llama.cpp build/llama.cpp && uv pip install --python .venv/bin/python -e build/llama.cpp/gguf-py
```

Use the converter tag that matches your llama.cpp build: `llama-cli --version` shows
the build number (`b12977` was used here).

**2. Build:**

```bash
scripts/build_gguf.sh
```

**3. Check quality** (writes `build/EVALUATION.md`):

```bash
.venv/bin/python scripts/evaluate.py
```

**4. Try it in Ollama:**

```bash
cp Modelfile dist/ && cd dist && ollama create cyberdeck -f Modelfile && ollama run cyberdeck "What number do I call for an ambulance in the UAE?"
```

**5. Publish:** upload `dist/cyberdeck-smollm2-360m-q8_0.gguf` and `dist/SHA256SUMS` to a
GitHub Release. The Pi installer downloads it from there and checks the checksum.

## Why Q8_0 for the Pi

A 360M-parameter model has little spare capacity, so heavy quantisation costs it more
quality than it would cost a large model. Q8_0 is close to lossless and still small
(about 370 MB, well under 1 GB of RAM in use). Q4_K_M is built too, for a Pi with
2 GB of RAM. `evaluate.py` measures the difference so the choice rests on numbers.

## Prompt format

The adapter was trained with SmolLM2's ChatML template. If a conversation has no
system message, that template adds *"You are a helpful AI assistant named SmolLM,
trained by Hugging Face"*. The `Modelfile` copies this template exactly. It was checked
in Ollama 0.40.21: the token counts matched the training template for three
conversation shapes. Whether the Berry system prompt helps or hurts your fine-tune is
measured by `evaluate.py` ("default" vs "berry").

## What has been tested

On macOS (arm64), with your real adapter and a **stand-in base model** (SmolLM2-360M
architecture, random weights), because huggingface.co is blocked on the network used:

- the merge is exact (max logit difference 7e-6), and the adapter changes the model
- GGUF conversion: correct architecture, tokenizer (`smollm`), stop token, chat template
- Q8_0 and Q4_K_M quantisation, loading in llama.cpp, Ollama import and template

**Not yet tested:** the real merged model's answers and quality (needs the base model),
and anything on a Raspberry Pi.
