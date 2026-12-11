"""Offline speech-to-text for the chat window's microphone.

Chromium's built-in speech recognition sends audio to Google and does not work
inside Electron, so voice is transcribed here, on the Pi, with faster-whisper.
It is optional: install it with `pip install faster-whisper` (about 150 MB with
the tiny.en model). Without it, /transcribe answers 501 and the app says
"voice input needs faster-whisper on the Pi".
"""

from __future__ import annotations

import tempfile
import threading


class TranscriptionUnavailable(Exception):
    pass


class Transcriber:
    def __init__(self, model_size: str = "tiny.en", model_dir: str | None = None) -> None:
        # model_dir: where the installer downloaded the Whisper model. When set,
        # nothing is ever fetched from the internet (local_files_only).
        self.model_size = model_size
        self.model_dir = model_dir
        self._model = None
        self._lock = threading.Lock()

    def available(self) -> bool:
        try:
            import faster_whisper  # noqa: F401
        except ImportError:
            return False
        return self.model_dir is None or self.model_ready()

    def model_ready(self) -> bool:
        """True when the Whisper model is on disk (so voice works offline)."""
        if not self.model_dir:
            return False
        from pathlib import Path
        return any(Path(self.model_dir).rglob("model.bin"))

    def _load(self):
        if self._model is None:
            try:
                from faster_whisper import WhisperModel
            except ImportError as exc:
                raise TranscriptionUnavailable("Voice input needs faster-whisper on the Pi: pip install faster-whisper") from exc
            # int8 on CPU is the fast path on a Pi 5.
            kwargs = {"download_root": self.model_dir, "local_files_only": True} if self.model_dir else {}
            self._model = WhisperModel(self.model_size, device="cpu", compute_type="int8", cpu_threads=2, **kwargs)
        return self._model

    def transcribe(self, audio: bytes, suffix: str = ".webm") -> str:
        with self._lock:  # one at a time: the Pi has four cores and an LLM to run
            model = self._load()
            with tempfile.NamedTemporaryFile(suffix=suffix, delete=True) as f:
                f.write(audio)
                f.flush()
                segments, _ = model.transcribe(f.name, beam_size=1, vad_filter=True)
                return " ".join(s.text.strip() for s in segments).strip()
