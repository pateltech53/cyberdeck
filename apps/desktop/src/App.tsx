import { useCallback, useEffect, useRef, useState } from "react";
import { ArrowDown, ChevronDown, PanelLeftOpen, SquarePen } from "lucide-react";
import { Sidebar, type Link } from "@/components/Sidebar";
import { MessageView } from "@/components/MessageView";
import { Composer, type ComposerHandle } from "@/components/Composer";
import { SettingsDialog } from "@/components/SettingsDialog";
import { useConversations, uid, type Message } from "@/hooks/useConversations";
import { getConfig, health, models as fetchModels, streamChat, type ModelList } from "@/lib/api";
import { cn } from "@/lib/utils";

const SUGGESTIONS = [
  { title: "Explain", body: "how a Raspberry Pi 5 runs a language model locally" },
  { title: "Write", body: "a Python script that logs CPU temperature every minute" },
  { title: "Help me", body: "plan a weekend cyberdeck upgrade" },
  { title: "Quiz me", body: "on basic Linux terminal commands" },
];

export default function App() {
  const convs = useConversations();
  const [link, setLink] = useState<Link>("checking");
  const [host, setHost] = useState("");
  const [modelList, setModelList] = useState<ModelList | null>(null);
  const [model, setModel] = useState<string | null>(() => localStorage.getItem("cdchat.model"));
  const [sidebar, setSidebar] = useState(() => window.innerWidth >= 900);
  const [settings, setSettings] = useState<"closed" | "open" | "first">("closed");
  const [busyId, setBusyId] = useState<string | null>(null);
  const stopRef = useRef<(() => void) | null>(null);
  const composer = useRef<ComposerHandle>(null);
  const scroller = useRef<HTMLDivElement>(null);
  const [atBottom, setAtBottom] = useState(true);

  // ---- connection ----
  const refresh = useCallback(async () => {
    const cfg = await getConfig();
    setHost(cfg.url.replace(/^https?:\/\//, ""));
    if (!cfg.hasToken) {
      setLink("offline");
      setSettings((s) => (s === "closed" ? "first" : s));
      return;
    }
    try {
      await health();
      const m = await fetchModels();
      setModelList(m);
      setLink("online");
    } catch {
      setLink("offline");
    }
  }, []);

  useEffect(() => {
    refresh();
    const t = window.setInterval(refresh, 15_000);
    return () => window.clearInterval(t);
  }, [refresh]);

  useEffect(() => {
    if (model) localStorage.setItem("cdchat.model", model);
  }, [model]);

  const chosenModel = modelList && model && modelList.models.includes(model) ? model : modelList?.default ?? null;

  // ---- sending ----
  const run = useCallback(
    (convId: string, history: Message[]) => {
      const reply: Message = { id: uid(), role: "assistant", content: "", pending: true };
      convs.update(convId, (msgs) => [...msgs, reply]);
      setBusyId(convId);

      // Tokens can arrive faster than the screen refreshes; batch them per frame.
      let buffer = "";
      let raf = 0;
      const flush = () => {
        raf = 0;
        if (!buffer) return;
        const add = buffer;
        buffer = "";
        convs.patchMessage(convId, reply.id, (m) => ({ ...m, content: m.content + add }));
      };
      const finish = (error?: string) => {
        cancelAnimationFrame(raf);
        flush();
        convs.patchMessage(convId, reply.id, (m) => ({ ...m, pending: false, ...(error ? { error } : {}) }));
        setBusyId(null);
        stopRef.current = null;
      };

      const payload = history
        .filter((m) => m.content.trim())
        .map((m) => ({ role: m.role, content: m.content }));

      const stop = streamChat(payload, chosenModel, (e) => {
        if (e.type === "token") {
          buffer += e.text;
          if (!raf) raf = requestAnimationFrame(flush);
        } else if (e.type === "done") finish();
        else if (e.type === "error") finish(e.message);
      });
      stopRef.current = () => {
        stop();
        finish();
      };
    },
    [convs, chosenModel],
  );

  const send = (text: string) => {
    const msg: Message = { id: uid(), role: "user", content: text };
    let id = convs.active?.id;
    let history: Message[];
    if (!id) {
      id = convs.create(msg);
      history = [msg];
    } else {
      history = [...convs.active!.messages, msg];
      convs.update(id, (msgs) => [...msgs, msg]);
    }
    setAtBottom(true);
    run(id, history);
  };

  const retry = () => {
    const c = convs.active;
    if (!c || busyId) return;
    const last = c.messages[c.messages.length - 1];
    const history = last?.role === "assistant" ? c.messages.slice(0, -1) : c.messages;
    convs.update(c.id, () => history);
    run(c.id, history);
  };

  const newChat = useCallback(() => convs.setActiveId(null), [convs]);

  // The composer moves between the welcome screen and the thread; keep the cursor in it.
  useEffect(() => {
    composer.current?.focus();
  }, [convs.activeId]);

  // ---- keyboard ----
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const mod = e.ctrlKey || e.metaKey;
      if (mod && e.key.toLowerCase() === "n") {
        e.preventDefault();
        newChat();
      } else if (mod && e.key.toLowerCase() === "b") {
        e.preventDefault();
        setSidebar((s) => !s);
      } else if (e.key === "Escape" && stopRef.current) stopRef.current();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [newChat]);

  // ---- scrolling: follow the reply unless you scrolled up to read ----
  const messages = convs.active?.messages ?? [];
  const lastLen = messages[messages.length - 1]?.content.length ?? 0;
  useEffect(() => {
    const el = scroller.current;
    if (el && atBottom) el.scrollTop = el.scrollHeight;
  }, [messages.length, lastLen, atBottom, convs.activeId]);

  const busy = busyId !== null;
  const empty = messages.length === 0;
  const composerEl = (
    <Composer
      ref={composer}
      busy={busy}
      placeholder={link === "offline" ? "Message Berry (Pi not reachable)" : "Message Berry"}
      onSend={send}
      onStop={() => stopRef.current?.()}
    />
  );

  return (
    <div className="flex h-full">
      {sidebar && (
        <Sidebar
          conversations={convs.list}
          activeId={convs.activeId}
          link={link}
          host={host}
          onSelect={(id) => {
            convs.setActiveId(id);
            setAtBottom(true);
          }}
          onNew={newChat}
          onDelete={(id) => {
            if (busyId === id) stopRef.current?.();
            if (window.confirm("Delete this chat? This can't be undone.")) convs.remove(id);
          }}
          onSettings={() => setSettings("open")}
          onCollapse={() => setSidebar(false)}
        />
      )}

      <main className="relative flex min-w-0 flex-1 flex-col">
        <header className="flex h-14 shrink-0 items-center gap-1 px-3">
          {!sidebar && (
            <>
              <button
                type="button"
                onClick={() => setSidebar(true)}
                title="Show sidebar (Ctrl+B)"
                aria-label="Show sidebar"
                className="grid size-9 place-items-center rounded-lg text-faint hover:bg-raised hover:text-ink"
              >
                <PanelLeftOpen className="size-[18px]" />
              </button>
              <button
                type="button"
                onClick={newChat}
                title="New chat (Ctrl+N)"
                aria-label="New chat"
                className="grid size-9 place-items-center rounded-lg text-faint hover:bg-raised hover:text-ink"
              >
                <SquarePen className="size-[18px]" />
              </button>
            </>
          )}
          <label className="relative ml-1 flex items-center rounded-xl text-[15px] font-semibold transition-colors hover:bg-raised">
            <span className="sr-only">Model</span>
            <select
              value={chosenModel ?? ""}
              onChange={(e) => setModel(e.target.value)}
              disabled={!modelList?.models.length}
              className="cursor-pointer appearance-none bg-transparent py-1.5 pr-8 pl-3 focus:outline-none disabled:cursor-default"
            >
              {!modelList?.models.length && <option value="">Berry</option>}
              {modelList?.models.map((m) => (
                <option key={m} value={m} className="bg-surface text-sm font-normal">
                  {m === "mock" ? "Berry · mock mode" : `Berry · ${m}`}
                </option>
              ))}
            </select>
            <ChevronDown className="pointer-events-none absolute right-2.5 size-4 text-faint" aria-hidden />
          </label>
          {modelList?.error && <span className="ml-2 truncate text-[13px] text-amber">{modelList.error}</span>}
        </header>

        {empty ? (
          <div className="flex min-h-0 flex-1 flex-col items-center overflow-y-auto px-6 py-4 [justify-content:safe_center]">
            <div className="w-full max-w-[720px]">
              <div className="mb-8 flex flex-col items-center text-center">
                <img src="./berry.png" alt="Berry" className="mb-5 size-[88px] rounded-full" draggable={false} />
                <h1 className="text-[28px] font-semibold tracking-tight">What can I help with?</h1>
                <p className="mt-2 text-[15px] text-dim">Running on your cyberdeck. Nothing leaves your network.</p>
              </div>
              {composerEl}
              <div className="mt-4 grid grid-cols-1 gap-2 sm:grid-cols-2">
                {SUGGESTIONS.map((s) => (
                  <button
                    key={s.title}
                    type="button"
                    onClick={() => send(`${s.title} ${s.body}`)}
                    className="rounded-2xl border border-line px-4 py-3 text-left transition-colors hover:border-line-strong hover:bg-surface"
                  >
                    <span className="block text-sm font-medium">{s.title}</span>
                    <span className="block truncate text-[13px] text-faint">{s.body}</span>
                  </button>
                ))}
              </div>
            </div>
          </div>
        ) : (
          <>
            <div
              ref={scroller}
              onScroll={(e) => {
                const el = e.currentTarget;
                setAtBottom(el.scrollHeight - el.scrollTop - el.clientHeight < 80);
              }}
              className="min-h-0 flex-1 overflow-y-auto"
            >
              <div className="mx-auto flex max-w-[760px] flex-col gap-8 px-6 pt-4 pb-10">
                {messages.map((m, i) => (
                  <MessageView
                    key={m.id}
                    message={m}
                    isLast={i === messages.length - 1}
                    onRetry={!busy && m.role === "assistant" ? retry : undefined}
                  />
                ))}
              </div>
            </div>
            <div className="relative mx-auto w-full max-w-[760px] px-6 pb-3">
              <button
                type="button"
                onClick={() => setAtBottom(true)}
                aria-label="Scroll to the latest message"
                className={cn(
                  "absolute -top-12 left-1/2 grid size-9 -translate-x-1/2 place-items-center rounded-full border border-line-strong bg-surface text-dim shadow-lg transition-all hover:text-ink",
                  atBottom ? "pointer-events-none translate-y-2 opacity-0" : "opacity-100",
                )}
              >
                <ArrowDown className="size-4" />
              </button>
              {composerEl}
              <p className="mt-2 text-center text-[12px] text-faint">
                Berry runs locally and can make mistakes. Check important answers.
              </p>
            </div>
          </>
        )}
      </main>

      <SettingsDialog
        open={settings !== "closed"}
        firstRun={settings === "first"}
        onClose={() => setSettings("closed")}
        onSaved={refresh}
      />
    </div>
  );
}
