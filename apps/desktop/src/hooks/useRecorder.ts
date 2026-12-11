import { useCallback, useEffect, useRef, useState } from "react";

// The microphone: a live 0..1 level for Dictation Dune's mound, and a recording
// that is sent to the Pi for offline transcription when you stop.

export function useRecorder() {
  const [level, setLevel] = useState(0);
  const [recording, setRecording] = useState(false);
  const rec = useRef<{ stream: MediaStream; ctx: AudioContext; mr: MediaRecorder; chunks: Blob[]; raf: number } | null>(null);

  const release = useCallback(() => {
    const r = rec.current;
    if (!r) return;
    cancelAnimationFrame(r.raf);
    r.stream.getTracks().forEach((t) => t.stop());
    r.ctx.close().catch(() => {});
    rec.current = null;
    setRecording(false);
    setLevel(0);
  }, []);

  useEffect(() => release, [release]);

  const start = useCallback(async () => {
    if (rec.current) return;
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true, channelCount: 1 },
    });
    const ctx = new AudioContext();
    const analyser = ctx.createAnalyser();
    analyser.fftSize = 512;
    ctx.createMediaStreamSource(stream).connect(analyser);
    const buf = new Float32Array(analyser.fftSize);
    const mime = ["audio/webm;codecs=opus", "audio/ogg;codecs=opus", "audio/webm"].find((m) => MediaRecorder.isTypeSupported(m));
    const mr = new MediaRecorder(stream, mime ? { mimeType: mime } : undefined);
    const chunks: Blob[] = [];
    mr.ondataavailable = (e) => e.data.size && chunks.push(e.data);
    mr.start(250);
    let smooth = 0;
    const tick = () => {
      analyser.getFloatTimeDomainData(buf);
      let sum = 0;
      for (let i = 0; i < buf.length; i++) sum += buf[i] * buf[i];
      const rms = Math.sqrt(sum / buf.length);
      // Speech sits around 0.02-0.2 RMS; map it onto 0..1 with a quick attack and slow release.
      const target = Math.min(1, Math.max(0, (Math.log10(rms + 1e-4) + 2.6) / 1.9));
      smooth += (target - smooth) * (target > smooth ? 0.5 : 0.12);
      setLevel(smooth);
      if (rec.current) rec.current.raf = requestAnimationFrame(tick);
    };
    rec.current = { stream, ctx, mr, chunks, raf: 0 };
    rec.current.raf = requestAnimationFrame(tick);
    setRecording(true);
  }, []);

  /** Stops and returns the recording (or null if nothing was captured). */
  const stop = useCallback(async (): Promise<Blob | null> => {
    const r = rec.current;
    if (!r) return null;
    const done = new Promise<void>((res) => (r.mr.onstop = () => res()));
    if (r.mr.state !== "inactive") r.mr.stop();
    await done;
    const blob = r.chunks.length ? new Blob(r.chunks, { type: r.mr.mimeType || "audio/webm" }) : null;
    release();
    return blob;
  }, [release]);

  return { level, recording, start, stop, cancel: release };
}
