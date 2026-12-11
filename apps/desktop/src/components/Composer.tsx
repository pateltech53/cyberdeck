import { forwardRef, useEffect, useImperativeHandle, useLayoutEffect, useRef, useState } from "react";
import { ArrowUp, Mic, Square } from "lucide-react";
import { VoicePanel } from "@/components/VoicePanel";
import { cn } from "@/lib/utils";

export interface ComposerHandle {
  focus(): void;
}

export const Composer = forwardRef<
  ComposerHandle,
  {
    busy: boolean;
    disabled?: boolean;
    placeholder?: string;
    onSend: (text: string) => void;
    onStop: () => void;
  }
>(function Composer({ busy, disabled, placeholder = "Message Berry", onSend, onStop }, ref) {
  const [text, setText] = useState("");
  const [voice, setVoice] = useState(false);
  const area = useRef<HTMLTextAreaElement>(null);

  useImperativeHandle(ref, () => ({ focus: () => area.current?.focus() }), []);

  // Grow with the text, up to about ten lines.
  useLayoutEffect(() => {
    const el = area.current;
    if (!el) return;
    el.style.height = "0px";
    el.style.height = Math.min(el.scrollHeight, 240) + "px";
  }, [text, voice]);

  useEffect(() => {
    if (!voice) return;
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setVoice(false);
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [voice]);

  const canSend = !!text.trim() && !busy && !disabled;
  const send = () => {
    if (!canSend) return;
    onSend(text.trim());
    setText("");
  };

  if (voice) {
    return (
      <VoicePanel
        onClose={() => {
          setVoice(false);
          requestAnimationFrame(() => area.current?.focus());
        }}
        onText={(t) => {
          setText((cur) => (cur.trim() ? cur.trimEnd() + " " + t : t));
          setVoice(false);
          requestAnimationFrame(() => area.current?.focus());
        }}
      />
    );
  }

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        send();
      }}
      // A click anywhere in the box (not on a button) puts the cursor in the text.
      onMouseDown={(e) => {
        if (!(e.target as HTMLElement).closest("button, textarea")) {
          e.preventDefault();
          area.current?.focus();
        }
      }}
      className="cursor-text rounded-[26px] border border-line-strong bg-surface shadow-[0_10px_40px_-12px_rgb(0_0_0/0.6)] transition-colors focus-within:border-white/20"
    >
      <label htmlFor="composer" className="sr-only">
        Message
      </label>
      <textarea
        id="composer"
        ref={area}
        rows={1}
        value={text}
        disabled={disabled}
        placeholder={placeholder}
        onChange={(e) => setText(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
            e.preventDefault();
            send();
          }
        }}
        className="block w-full resize-none bg-transparent px-5 pt-4 pb-1 text-[15px] leading-relaxed text-ink placeholder:text-faint focus:outline-none focus-visible:outline-none disabled:opacity-50"
      />
      <div className="flex items-center justify-between px-3 pb-3 pt-1">
        <button
          type="button"
          onClick={() => setVoice(true)}
          disabled={disabled}
          title="Voice input"
          aria-label="Voice input"
          className="grid size-9 place-items-center rounded-full text-dim transition-colors hover:bg-raised hover:text-ink disabled:opacity-40"
        >
          <Mic className="size-[18px]" />
        </button>
        {busy ? (
          <button
            type="button"
            onClick={onStop}
            title="Stop"
            aria-label="Stop the reply"
            className="grid size-9 place-items-center rounded-full bg-ink text-base transition-transform active:scale-95"
          >
            <Square className="size-3.5 fill-current" />
          </button>
        ) : (
          <button
            type="submit"
            disabled={!canSend}
            title="Send (Enter)"
            aria-label="Send"
            className={cn(
              "grid size-9 place-items-center rounded-full transition-all active:scale-95",
              canSend ? "bg-berry text-white hover:brightness-110" : "bg-raised text-faint",
            )}
          >
            <ArrowUp className="size-[18px]" strokeWidth={2.4} />
          </button>
        )}
      </div>
    </form>
  );
});
