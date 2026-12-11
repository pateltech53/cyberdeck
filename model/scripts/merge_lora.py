"""Merge the Cyberdeck LoRA adapter into SmolLM2-360M-Instruct.

The adapter and base files are only read, never written. The merged model is
saved as a new folder (float32 safetensors + the adapter's tokenizer).

Checks, each of which stops the merge if it fails:
  1. The adapter was made for this base model and its tensor shapes fit it.
  2. The adapter's tokenizer is identical to the base model's (same vocabulary,
     merges, special tokens and chat template), so the GGUF tokenizer is right.
  3. The merged model gives the same output as base+adapter (merge is exact).
  4. The merged model differs from the plain base model (the fine-tune is in it).

Usage:
  python scripts/merge_lora.py --base base --adapter adapter --out build/merged
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import torch
from peft import PeftModel
from transformers import AutoModelForCausalLM, AutoTokenizer

TOKENIZER_FILES = ["tokenizer.json", "vocab.json", "merges.txt"]
PROBES = [
    "What number do I call for an ambulance in the UAE?",
    "Explain photosynthesis in simple terms.",
    "What is a Raspberry Pi?",
]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fail(msg: str) -> None:
    print(f"\nERROR: {msg}", file=sys.stderr)
    sys.exit(1)


def check_tokenizer(base: Path, adapter: Path) -> None:
    for name in TOKENIZER_FILES:
        a, b = adapter / name, base / name
        if not a.exists() or not b.exists():
            fail(f"{name} missing in {'adapter' if not a.exists() else 'base'} folder")
        if sha(a) != sha(b):
            fail(f"{name} differs between adapter and base. The GGUF would get the wrong tokenizer.")
    ta = json.loads((adapter / "tokenizer_config.json").read_text())
    tb = json.loads((base / "tokenizer_config.json").read_text())
    for key in ("chat_template", "bos_token", "eos_token", "pad_token", "unk_token", "additional_special_tokens"):
        if ta.get(key) != tb.get(key):
            fail(f"tokenizer_config '{key}' differs: adapter={ta.get(key)!r} base={tb.get(key)!r}")
    print("  tokenizer: identical to base (vocab, merges, special tokens, chat template)")


@torch.no_grad()
def logits(model, tok, text: str) -> torch.Tensor:
    ids = tok.apply_chat_template([{"role": "user", "content": text}], add_generation_prompt=True, return_tensors="pt")
    return model(ids).logits[0, -1].float()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True, help="folder with SmolLM2-360M-Instruct (or a Hugging Face repo id)")
    ap.add_argument("--adapter", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    base, adapter, out = Path(args.base), Path(args.adapter), Path(args.out)
    cfg = json.loads((adapter / "adapter_config.json").read_text())
    print(f"adapter: {cfg['peft_type']} r={cfg['r']} alpha={cfg['lora_alpha']} targets={sorted(cfg['target_modules'])}")
    if not cfg["base_model_name_or_path"].endswith("SmolLM2-360M-Instruct"):
        fail(f"adapter was made for {cfg['base_model_name_or_path']}, not SmolLM2-360M-Instruct")
    if cfg.get("use_dora") or cfg.get("modules_to_save"):
        fail("DoRA / modules_to_save adapters need a different merge path")

    if base.is_dir():
        check_tokenizer(base, adapter)
    tok = AutoTokenizer.from_pretrained(adapter)

    print("loading base model (float32)…")
    model = AutoModelForCausalLM.from_pretrained(base, torch_dtype=torch.float32)
    model.eval()
    base_out = [logits(model, tok, p) for p in PROBES]

    print("applying adapter…")
    peft_model = PeftModel.from_pretrained(model, adapter)  # validates shapes against the base
    peft_model.eval()
    lora_out = [logits(peft_model, tok, p) for p in PROBES]

    print("merging…")
    merged = peft_model.merge_and_unload()
    merged.eval()
    merged_out = [logits(merged, tok, p) for p in PROBES]

    merge_err = max((m - l).abs().max().item() for m, l in zip(merged_out, lora_out))
    ft_shift = max((m - b).abs().max().item() for m, b in zip(merged_out, base_out))
    print(f"  merged vs base+adapter: max |Δlogit| = {merge_err:.2e}  (should be ~0)")
    print(f"  merged vs plain base:   max |Δlogit| = {ft_shift:.3f}  (should be clearly > 0)")
    if merge_err > 1e-3:
        fail("merged model does not match base+adapter")
    if ft_shift < 1e-2:
        fail("merged model is the same as the base model; the adapter had no effect")

    out.mkdir(parents=True, exist_ok=True)
    merged.save_pretrained(out, safe_serialization=True)
    tok.save_pretrained(out)
    (out / "MERGE_INFO.json").write_text(json.dumps({
        "base": str(args.base),
        "adapter_sha256": sha(adapter / "adapter_model.safetensors"),
        "adapter_config": cfg,
        "merge_max_abs_logit_error": merge_err,
        "finetune_max_abs_logit_shift": ft_shift,
    }, indent=2))
    print(f"saved merged model to {out}")


if __name__ == "__main__":
    main()
