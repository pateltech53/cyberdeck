import { memo, useState } from "react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { AlertTriangle, Check, Copy, RotateCcw } from "lucide-react";
import type { Message } from "@/hooks/useConversations";
import { ThinkingOrb } from "@/components/ThinkingIndicator";
import { cn } from "@/lib/utils";

const Markdown = memo(function Markdown({ text }: { text: string }) {
  return (
    <ReactMarkdown
      remarkPlugins={[remarkGfm]}
      components={{
        // Links open in the system browser (Electron routes them out of the app window).
        a: ({ node: _n, ...p }) => <a {...p} target="_blank" rel="noreferrer noopener" />,
      }}
    >
      {text}
    </ReactMarkdown>
  );
});

function IconButton({ label, onClick, children }: { label: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      title={label}
      aria-label={label}
      className="grid size-8 place-items-center rounded-lg text-faint transition-colors hover:bg-raised hover:text-ink"
    >
      {children}
    </button>
  );
}

export function MessageView({
  message,
  isLast,
  onRetry,
}: {
  message: Message;
  isLast: boolean;
  onRetry?: () => void;
}) {
  const [copied, setCopied] = useState(false);

  if (message.role === "user") {
    return (
      <div className="rise flex justify-end">
        <div className="max-w-[78%] whitespace-pre-wrap rounded-3xl bg-raised px-5 py-2.5 text-[15px] leading-relaxed">
          {message.content}
        </div>
      </div>
    );
  }

  const waiting = message.pending && !message.content;
  const copy = async () => {
    await navigator.clipboard.writeText(message.content);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1400);
  };

  return (
    <div className="rise group flex gap-4">
      {waiting ? (
        <ThinkingOrb size={36} className="-m-0.5" />
      ) : (
        <img src="./berry.png" alt="" className="mt-0.5 size-8 shrink-0 rounded-full ring-1 ring-line" draggable={false} />
      )}
      <div className="min-w-0 flex-1 pt-1">
        {waiting ? (
          <p role="status" className="shimmer text-[15px] leading-7">
            Thinking…
          </p>
        ) : (
          <div className={cn("md", message.pending && "caret")}>
            <Markdown text={message.content} />
          </div>
        )}

        {message.error && (
          <div className={cn("flex items-start gap-2.5 rounded-xl border border-berry/30 bg-berry-soft px-3.5 py-2.5 text-sm text-[#ffc2cf]", message.content ? "mt-3" : "-mt-0.5")}>
            <AlertTriangle className="mt-0.5 size-4 shrink-0" aria-hidden />
            <span>{message.error}</span>
          </div>
        )}

        {!message.pending && (message.content || message.error) && (
          <div
            className={cn(
              "mt-1.5 -ml-1.5 flex gap-0.5 transition-opacity",
              isLast ? "opacity-100" : "opacity-0 group-hover:opacity-100 focus-within:opacity-100",
            )}
          >
            {message.content && (
              <IconButton label={copied ? "Copied" : "Copy"} onClick={copy}>
                {copied ? <Check className="size-4 text-leaf" /> : <Copy className="size-4" />}
              </IconButton>
            )}
            {isLast && onRetry && (
              <IconButton label="Regenerate" onClick={onRetry}>
                <RotateCcw className="size-4" />
              </IconButton>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
