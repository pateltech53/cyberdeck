#!/usr/bin/env bash
# Builds the Cyberdeck model for the Pi, on a Mac or Linux PC (not on the Pi).
#
#   model/adapter/  your LoRA adapter (from cyberdeck_v3_export.zip), read-only
#   model/base/     SmolLM2-360M-Instruct (see model/README.md for the exact files)
#
# Produces in model/dist/:
#   cyberdeck-smollm2-360m-q8_0.gguf    (default for the Pi)
#   cyberdeck-smollm2-360m-q4_k_m.gguf  (smaller, lower quality)
#   SHA256SUMS
set -euo pipefail
cd "$(dirname "$0")/.."

PY=.venv/bin/python
CONVERT=build/llama.cpp/convert_hf_to_gguf.py
NAME=cyberdeck-smollm2-360m

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

[ -x "$PY" ] || die "Python tools missing. See model/README.md, step 1."
[ -f "$CONVERT" ] || die "llama.cpp converter missing. See model/README.md, step 1."
command -v llama-quantize >/dev/null || die "llama-quantize not found. Install llama.cpp (brew install llama.cpp)."
[ -f adapter/adapter_model.safetensors ] || die "model/adapter/ is empty. Unzip cyberdeck_v3_export.zip into it."
[ -f base/model.safetensors ] || die "model/base/model.safetensors missing. See model/README.md for the base model files."

mkdir -p build dist

say "1/4 Merging LoRA adapter into the base model"
"$PY" scripts/merge_lora.py --base base --adapter adapter --out build/merged

say "2/4 Converting to GGUF (float32, lossless)"
"$PY" "$CONVERT" build/merged --outtype f32 --outfile "build/$NAME-f32.gguf"

say "3/4 Quantising"
llama-quantize "build/$NAME-f32.gguf" "dist/$NAME-q8_0.gguf" Q8_0
llama-quantize "build/$NAME-f32.gguf" "dist/$NAME-q4_k_m.gguf" Q4_K_M

say "4/4 Checksums"
(cd dist && shasum -a 256 ./*.gguf | sed 's# \./# #' > SHA256SUMS && cat SHA256SUMS)
ls -lh dist/
say "Done. Next: python scripts/evaluate.py (quality check), then see model/README.md."
