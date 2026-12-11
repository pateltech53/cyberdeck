import { useEffect, useRef, useState } from "react";
import { CheckCircle2, Loader2, X, XCircle } from "lucide-react";
import { getConfig, health, isDesktop, models, pairCode, setConfig, DEFAULT_URL } from "@/lib/api";

export function SettingsDialog({
  open,
  firstRun,
  onClose,
  onSaved,
}: {
  open: boolean;
  firstRun?: boolean;
  onClose: () => void;
  onSaved: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [url, setUrl] = useState(DEFAULT_URL);
  const [token, setToken] = useState("");
  const [hasToken, setHasToken] = useState(false);
  const [pair, setPair] = useState<{ code?: string; error?: string }>({});
  const [test, setTest] = useState<{ state: "idle" | "busy" | "ok" | "fail"; text?: string }>({ state: "idle" });

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (open && !d.open) {
      d.showModal();
      setTest({ state: "idle" });
      setToken("");
      getConfig().then((c) => {
        setUrl(c.url);
        setHasToken(c.hasToken);
      });
    } else if (!open && d.open) d.close();
  }, [open]);

  const save = async () => {
    await setConfig({ url: url.trim() || DEFAULT_URL, ...(token.trim() ? { token: token.trim() } : {}) });
    setToken("");
  };

  const runTest = async () => {
    setTest({ state: "busy" });
    await save();
    try {
      await health();
      const m = await models();
      setHasToken(true);
      setTest({
        state: "ok",
        text: m.error
          ? `Connected, but ${m.error}`
          : m.provider === "mock"
            ? "Connected. The backend is in mock mode (placeholder replies)."
            : `Connected. ${m.models.length} model${m.models.length === 1 ? "" : "s"} on ${m.provider}.`,
      });
    } catch (e) {
      setTest({ state: "fail", text: e instanceof Error ? e.message : String(e) });
    }
  };

  return (
    <dialog
      ref={ref}
      onCancel={(e) => {
        if (firstRun) e.preventDefault();
        else onClose();
      }}
      className="m-auto w-[min(480px,calc(100vw-32px))] rounded-3xl border border-line-strong bg-surface p-0 text-ink shadow-2xl backdrop:bg-black/60 backdrop:backdrop-blur-sm"
    >
      <form
        method="dialog"
        onSubmit={async (e) => {
          e.preventDefault();
          await save();
          onSaved();
          onClose();
        }}
        className="p-6"
      >
        <div className="mb-5 flex items-start justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold tracking-tight">{firstRun ? "Connect to your Pi" : "Settings"}</h2>
            <p className="mt-1 text-[13px] leading-relaxed text-dim">
              The chat talks to the Cyberdeck Companion backend on your Pi. If this app runs on the Pi itself, keep the
              address as it is.
            </p>
          </div>
          {!firstRun && (
            <button
              type="button"
              onClick={onClose}
              aria-label="Close settings"
              className="grid size-8 shrink-0 place-items-center rounded-full text-faint hover:bg-raised hover:text-ink"
            >
              <X className="size-4" />
            </button>
          )}
        </div>

        <label className="block text-[13px] font-medium" htmlFor="set-url">
          Backend address
        </label>
        <input
          id="set-url"
          value={url}
          onChange={(e) => setUrl(e.target.value)}
          spellCheck={false}
          placeholder={DEFAULT_URL}
          className="mt-1.5 w-full rounded-xl border border-line-strong bg-base px-3.5 py-2.5 font-mono text-[13px] focus:border-berry focus:outline-none"
        />

        <label className="mt-4 block text-[13px] font-medium" htmlFor="set-token">
          Token
        </label>
        <input
          id="set-token"
          type="password"
          value={token}
          onChange={(e) => setToken(e.target.value)}
          autoComplete="off"
          spellCheck={false}
          placeholder={hasToken ? "Saved · type to replace" : "Paste CDC_TOKEN from PiBackend/.env"}
          className="mt-1.5 w-full rounded-xl border border-line-strong bg-base px-3.5 py-2.5 font-mono text-[13px] focus:border-berry focus:outline-none"
        />
        <p className="mt-1.5 text-[12px] leading-relaxed text-faint">
          On the Pi: <code className="font-mono text-dim">grep CDC_TOKEN ~/CyberdeckCompanion/PiBackend/.env</code>
          <br />
          {isDesktop
            ? "Stored encrypted with the system keyring when one is available, otherwise in a file only your user can read."
            : "Browser preview: stored in this browser's local storage."}
        </p>

        {test.state !== "idle" && (
          <div
            role="status"
            className="mt-4 flex items-start gap-2.5 rounded-xl bg-base px-3.5 py-3 text-[13px] leading-relaxed"
          >
            {test.state === "busy" && <Loader2 className="mt-0.5 size-4 shrink-0 animate-spin text-dim" />}
            {test.state === "ok" && <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-leaf" />}
            {test.state === "fail" && <XCircle className="mt-0.5 size-4 shrink-0 text-berry" />}
            <span className={test.state === "fail" ? "text-[#ffb3c3]" : "text-dim"}>
              {test.state === "busy" ? "Testing…" : test.text}
            </span>
          </div>
        )}

        {!firstRun && (
          <div className="mt-5 rounded-xl border border-line-strong p-3 text-sm">
            <div className="flex items-center justify-between gap-2">
              <span className="font-medium">Apple Watch</span>
              <button
                type="button"
                onClick={() => pairCode().then((r) => setPair({ code: r.code }), (e) => setPair({ error: String(e.message || e) }))}
                className="rounded-full border border-line-strong px-3 py-1.5 text-xs font-medium hover:bg-raised"
              >
                Pair Apple Watch
              </button>
            </div>
            {pair.code && (
              <p className="mt-2 text-dim">
                On the watch: Settings → Pair with code →{" "}
                <span className="font-mono text-lg font-semibold tracking-widest text-white">{pair.code.slice(0, 3)} {pair.code.slice(3)}</span>
                <br />Works once, for 2 minutes.
              </p>
            )}
            {pair.error && <p className="mt-2 text-[#ffb3c3]">{pair.error}</p>}
          </div>
        )}

        <div className="mt-6 flex justify-end gap-2">
          <button
            type="button"
            onClick={runTest}
            disabled={test.state === "busy"}
            className="rounded-full border border-line-strong px-4 py-2 text-sm font-medium transition-colors hover:bg-raised disabled:opacity-50"
          >
            Test connection
          </button>
          <button
            type="submit"
            className="rounded-full bg-berry px-5 py-2 text-sm font-semibold text-white transition hover:brightness-110"
          >
            {firstRun ? "Start chatting" : "Save"}
          </button>
        </div>
      </form>
    </dialog>
  );
}
