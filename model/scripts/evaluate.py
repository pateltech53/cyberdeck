"""Quality check for the built GGUF files, run on the Mac before shipping.

1. Perplexity of each GGUF (f32 reference, Q8_0, Q4_K_M) on the knowledge texts:
   how much quality each quantisation loses. Lower is better; compare to f32.
2. Answers to the prompts in instructions.jsonl, scored against your reference
   answers (word-overlap F1), in two prompt styles:
     - "default": no system message (the chat template then adds SmolLM's own line)
     - "berry":   the backend's Berry system prompt
   Whichever scores higher is closer to how the adapter was trained.

Writes build/EVALUATION.md. Uses llama.cpp's CLI tools (CPU, temperature 0).

Usage: python scripts/evaluate.py [--data ../..]   (folder holding the *.jsonl files)
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from collections import Counter
from pathlib import Path

NAME = "cyberdeck-smollm2-360m"
BERRY = ("You are Berry, the friendly assistant living on a Raspberry Pi 5 cyberdeck. "
         "Answer clearly and concisely. Use Markdown for lists and code.")
DEFAULT_SYS = "You are a helpful AI assistant named SmolLM, trained by Hugging Face"


def chatml(user: str, system: str) -> str:
    return f"<|im_start|>system\n{system}<|im_end|>\n<|im_start|>user\n{user}<|im_end|>\n<|im_start|>assistant\n"


def generate(model: Path, prompt: str, n: int = 200) -> str:
    r = subprocess.run(
        ["llama-completion", "-m", str(model), "-p", prompt, "-n", str(n), "--temp", "0",
         "-no-cnv", "--no-display-prompt", "-ngl", "0", "-r", "<|im_end|>"],
        capture_output=True, text=True, timeout=300)
    return r.stdout.replace("<|im_end|>", "").strip()


def perplexity(model: Path, text_file: Path) -> str:
    r = subprocess.run(["llama-perplexity", "-m", str(model), "-f", str(text_file), "-c", "512", "-ngl", "0"],
                       capture_output=True, text=True, timeout=1200)
    m = re.search(r"Final estimate: PPL = ([\d.]+) \+/- ([\d.]+)", r.stdout + r.stderr)
    return f"{float(m.group(1)):.3f} ± {float(m.group(2)):.3f}" if m else "failed"


def f1(pred: str, ref: str) -> float:
    tok = lambda s: re.findall(r"[a-z0-9]+", s.lower())
    p, r = Counter(tok(pred)), Counter(tok(ref))
    common = sum((p & r).values())
    if not common:
        return 0.0
    prec, rec = common / sum(p.values()), common / sum(r.values())
    return 2 * prec * rec / (prec + rec)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="../knowledge", help="folder with the dataset *.jsonl files")
    args = ap.parse_args()
    root = Path(__file__).resolve().parent.parent
    data = (root / args.data).resolve()

    models = {"f32": root / f"build/{NAME}-f32.gguf",
              "Q8_0": root / f"dist/{NAME}-q8_0.gguf",
              "Q4_K_M": root / f"dist/{NAME}-q4_k_m.gguf"}
    models = {k: v for k, v in models.items() if v.exists()}
    if not models:
        raise SystemExit("No GGUF files found. Run scripts/build_gguf.sh first.")

    texts = []
    for f in ("general_knowledge.jsonl", "technology_knowledge.jsonl", "uae_knowledge.jsonl"):
        p = data / f
        if p.exists():
            texts += [json.loads(l)["text"] for l in p.read_text().splitlines() if l.strip()]
    ppl_file = root / "build/eval_text.txt"
    ppl_file.write_text("\n\n".join(texts))

    inst_path = data / "instructions.jsonl"
    insts = [json.loads(l) for l in inst_path.read_text().splitlines() if l.strip()] if inst_path.exists() else []

    out = ["# Model evaluation", "", f"Knowledge text: {len(texts)} passages from {data}", "",
           "Note: if these passages were in the training data, perplexity measures how well the model "
           "fits them, not general quality. It is still a fair way to compare quantisations.", "",
           "## Perplexity (lower is better)", "", "| Model | Size | PPL |", "|---|---|---|"]
    for name, path in models.items():
        out.append(f"| {name} | {path.stat().st_size / 1e6:.0f} MB | {perplexity(path, ppl_file)} |")
        print(out[-1])

    if insts:
        out += ["", "## Instruction answers (word-overlap F1 with your reference answers)", "",
                "| Model | Prompt style | mean F1 |", "|---|---|---|"]
        samples = []
        for name, path in models.items():
            if name == "f32":
                continue
            for style, system in (("default", DEFAULT_SYS), ("berry", BERRY)):
                scores = []
                for it in insts:
                    ans = generate(path, chatml(it["prompt"], system))
                    scores.append(f1(ans, it["response"]))
                    if name == "Q8_0":
                        samples.append((style, it["prompt"], ans, it["response"]))
                out.append(f"| {name} | {style} | {sum(scores) / len(scores):.3f} |")
                print(out[-1])
        out += ["", "## Sample answers (Q8_0)", ""]
        for style, q, a, ref in samples:
            out += [f"**[{style}] {q}**", "", f"> {a[:600]}", "", f"_Reference:_ {ref}", ""]

    (root / "build/EVALUATION.md").write_text("\n".join(out) + "\n")
    print("wrote build/EVALUATION.md")


if __name__ == "__main__":
    main()
