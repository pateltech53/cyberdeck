"""Local knowledge search: finds passages in your dataset files to ground answers.

Works fully offline: plain keyword search (BM25) over the *.jsonl files in the
knowledge folder. No embedding model, no internet, a few milliseconds per query
on a Pi. The passages found are given to the model with the question, and their
ids, topics, sources and verification status are sent to the app.

Each JSONL line needs an "id" and one of "text", "information" or
"prompt"+"response". Verification status comes from sources*.csv when present
(column verification_status) and from "NEEDS VERIFICATION" in the text.
"""

from __future__ import annotations

import csv
import json
import math
import re
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

WORD = re.compile(r"[a-z0-9]+")
STOP = set("""a an and are as at be by can do for from has have how i if in is it its me my of on or our so
that the their them there these they this to was we what when where which who why will with you your
tell please know like give get about any some does did should would could much many""".split())


def tokens(text: str) -> list[str]:
    return [w for w in WORD.findall(text.lower()) if w not in STOP and len(w) > 1]


@dataclass
class Passage:
    id: str
    topic: str
    text: str
    file: str
    source_urls: list[str] = field(default_factory=list)
    verified: bool = False
    note: str = ""

    def public(self) -> dict:
        return {"id": self.id, "topic": self.topic, "file": self.file, "source_urls": self.source_urls,
                "verified": self.verified, "note": self.note}


class KnowledgeBase:
    K1, B = 1.4, 0.75

    def __init__(self, folder: Path | None) -> None:
        self.folder = folder
        self.passages: list[Passage] = []
        self.errors: list[str] = []
        if folder and folder.is_dir():
            self._load(folder)
        self._index()

    # ---- loading ----
    def _load(self, folder: Path) -> None:
        status: dict[str, str] = {}
        for csv_path in sorted(folder.glob("sources*.csv")):
            with csv_path.open(newline="", encoding="utf-8") as f:
                for row in csv.DictReader(f):
                    if row.get("id"):
                        status[row["id"]] = row.get("verification_status", "")
        for path in sorted(folder.glob("*.jsonl")):
            for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if not line.strip():
                    continue
                try:
                    rec = json.loads(line)
                except ValueError:
                    self.errors.append(f"{path.name}:{n} is not valid JSON")
                    continue
                text = rec.get("text") or rec.get("information")
                if not text and rec.get("prompt") and rec.get("response"):
                    text = f"Q: {rec['prompt']}\nA: {rec['response']}"
                if not text or not rec.get("id"):
                    continue
                pid = str(rec["id"])
                st = status.get(pid, "")
                needs = "NEEDS VERIFICATION" in json.dumps(rec).upper()
                # Strict: only an explicit "Verified"/"Confirmed" status counts. "Checked against a
                # search snippet" or "spot-check before use" is shown, but not as verified.
                verified = not needs and st.strip().lower().startswith(("verified", "confirmed"))
                note = "Needs verification" if needs else (st or "No verification record")
                self.passages.append(Passage(
                    id=pid, topic=str(rec.get("topic") or rec.get("category") or pid), text=str(text),
                    file=path.name, source_urls=list(rec.get("source_urls") or []), verified=verified, note=note))

    def _index(self) -> None:
        self.docs = [Counter(tokens(p.topic + " " + p.topic + " " + p.text)) for p in self.passages]
        self.lens = [sum(d.values()) for d in self.docs]
        self.avg = (sum(self.lens) / len(self.lens)) if self.lens else 0.0
        df: Counter = Counter()
        for d in self.docs:
            df.update(d.keys())
        n = len(self.docs)
        self.idf = {w: math.log(1 + (n - c + 0.5) / (c + 0.5)) for w, c in df.items()}

    # ---- search ----
    def search(self, query: str, k: int = 3, min_score: float = 2.5) -> list[tuple[Passage, float]]:
        q = tokens(query)
        if not q or not self.docs:
            return []
        scored = []
        for p, d, ln in zip(self.passages, self.docs, self.lens):
            s = 0.0
            for w in q:
                tf = d.get(w, 0)
                if tf:
                    s += self.idf[w] * tf * (self.K1 + 1) / (tf + self.K1 * (1 - self.B + self.B * ln / self.avg))
            if s >= min_score:
                scored.append((p, s))
        scored.sort(key=lambda x: -x[1])
        # Drop weak tail matches: keep only passages close to the best one.
        if scored:
            top = scored[0][1]
            scored = [x for x in scored if x[1] >= 0.45 * top]
        return scored[:k]

    def context_block(self, hits: list[tuple[Passage, float]], limit_chars: int = 1800) -> str:
        """The notes given to the model. Kept short: a 360M model has a small attention budget."""
        parts, used = [], 0
        for p, _ in hits:
            body = p.text if len(p.text) < 700 else p.text[:700].rsplit(" ", 1)[0] + "…"
            flag = "" if p.verified else " (not verified)"
            chunk = f"[{p.topic}]{flag}\n{body}"
            if used + len(chunk) > limit_chars:
                break
            parts.append(chunk)
            used += len(chunk)
        return "\n\n".join(parts)
