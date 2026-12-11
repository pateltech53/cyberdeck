import { useEffect, useRef, useState } from "react";
import { X } from "lucide-react";
import { DictationDune } from "@/components/ui/dictation-dune";
import { useRecorder } from "@/hooks/useRecorder";
import { transcribe } from "@/lib/api";

/**
 * Voice input, drawn with Dictation Dune.
 *
 * The mound follows the live microphone level. When you stop, the recording is
 * transcribed on the Pi (faster-whisper, offline) and the words fly out of the
 * mound into the transcript; then they drop into the message box.
 *
 * Dictation Dune's own `microphone` mode uses the browser's Web Speech API,
 * which sends audio to Google and doesn't work in Electron, so it stays off.
 */
export function VoicePanel({ onText, onClose }: { onText: (text: string) => void; onClose: () => void }) {
  const mic = useRecorder();
  const [text, setText] = useState("");
  const [processing, setProcessing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const handoff = useRef<number>();

  useEffect(() => () => window.clearTimeout(handoff.current), []);

  const start = async () => {
    setError(null);
    setText("");
    try {
      await mic.start();
    } catch (e) {
      setError(e instanceof DOMException && e.name === "NotAllowedError" ? "Microphone access was refused." : "No microphone found.");
    }
  };

  const stop = async () => {
    const audio = await mic.stop();
    if (!audio) return;
    setProcessing(true);
    try {
      const words = await transcribe(audio);
      if (!words) {
        setError("Didn't catch anything. Try again a little closer to the mic.");
        return;
      }
      setText(words);
      // Let the grains land (words fly in one after another) before they move to the message box.
      const count = words.split(/\s+/).length;
      handoff.current = window.setTimeout(() => onText(words), Math.min(3200, 1000 + count * 220));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setProcessing(false);
    }
  };

  const close = () => {
    mic.cancel();
    onClose();
  };

  return (
    <div className="rise relative overflow-hidden rounded-[26px] border border-line-strong bg-surface" style={{ height: 200 }}>
      <DictationDune
        look="glyphs"
        value={text}
        listening={mic.recording}
        processing={processing}
        level={mic.level}
        onStart={start}
        onStop={stop}
        placeholder={text || processing ? "" : "Press the mic and start talking"}
        listeningLabel="Listening… press stop when you're done"
        processingLabel="transcribing on the Pi"
        ariaLabel="Voice input"
        color="#ececf1"
        muted="#80838e"
        surface="transparent"
        border="transparent"
        buttonColor="#ec3c63"
        // The component's own CSS has min-height: 360px; this panel is shorter.
        style={{ width: "100%", height: "100%", minHeight: 0 }}
      />
      <button
        type="button"
        onClick={close}
        aria-label="Close voice input"
        title="Close voice input (Esc)"
        className="absolute right-3 top-3 grid size-8 place-items-center rounded-full text-faint transition-colors hover:bg-raised hover:text-ink"
      >
        <X className="size-4" />
      </button>
      {error && (
        <p role="alert" className="absolute inset-x-0 bottom-2.5 text-center text-[13px] text-[#ff9fb4]">
          {error}
        </p>
      )}
    </div>
  );
}
