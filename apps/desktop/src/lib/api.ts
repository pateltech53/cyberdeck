// Talks to the Pi backend (CyberdeckCompanion/PiBackend).
//
// Inside the desktop app, every request goes through the Electron main process
// (window.deck, from electron/preload.cjs): the token never enters this page.
// In a plain browser during development, requests go straight to the backend
// and the token is kept in this browser's localStorage.

export type Role = "user" | "assistant";
export type ChatEvent =
  | { type: "token"; text: string }
  | { type: "done" }
  | { type: "error"; message: string }
  | { type: "sources"; items: { id: string; topic: string; verified: boolean }[] };

export interface DeckConfig {
  url: string;
  hasToken: boolean;
}

export interface ModelList {
  provider: string;
  models: string[];
  default: string | null;
  error: string | null;
}

export class ApiError extends Error {
  constructor(message: string, readonly status = 0) {
    super(message);
  }
}

interface Bridge {
  getConfig(): Promise<DeckConfig>;
  setConfig(c: { url: string; token?: string }): Promise<DeckConfig>;
  request(path: string): Promise<{ ok: boolean; status: number; body: unknown }>;
  pairCode(): Promise<{ ok: boolean; status: number; body: unknown }>;
  chat(body: unknown, onEvent: (e: ChatEvent) => void): Promise<string>;
  cancel(id: string): Promise<void>;
  transcribe(audio: ArrayBuffer, mime: string): Promise<{ ok: boolean; status: number; body: unknown }>;
}

declare global {
  interface Window {
    deck?: Bridge;
  }
}

export const isDesktop = typeof window !== "undefined" && !!window.deck;
export const DEFAULT_URL = "http://127.0.0.1:8765";

function detail(body: unknown, status: number): string {
  if (body && typeof body === "object" && "detail" in body) {
    const d = (body as { detail: unknown }).detail;
    if (typeof d === "string") return d;
  }
  if (status === 401) return "The token was refused. Check it in Settings.";
  if (status === 0) return "Can't reach the Pi backend. Is it running?";
  return `The backend answered ${status}.`;
}

// ---- plain-browser fallback (development only) ----
const LS_URL = "cdchat.url";
const LS_TOKEN = "cdchat.token";

const web = {
  base: () => (localStorage.getItem(LS_URL) || DEFAULT_URL).replace(/\/+$/, ""),
  headers: (): Record<string, string> => {
    const t = localStorage.getItem(LS_TOKEN);
    return t ? { Authorization: `Bearer ${t}` } : {};
  },
  async send(path: string, init: RequestInit = {}) {
    try {
      const r = await fetch(web.base() + path, { ...init, headers: { ...web.headers(), ...(init.headers as Record<string, string>) } });
      const body = await r.json().catch(() => null);
      return { ok: r.ok, status: r.status, body };
    } catch {
      return { ok: false, status: 0, body: null };
    }
  },
};

// ---- public API ----

export async function getConfig(): Promise<DeckConfig> {
  if (window.deck) return window.deck.getConfig();
  return { url: web.base(), hasToken: !!localStorage.getItem(LS_TOKEN) };
}

export async function setConfig(c: { url: string; token?: string }): Promise<DeckConfig> {
  if (window.deck) return window.deck.setConfig(c);
  localStorage.setItem(LS_URL, c.url.trim() || DEFAULT_URL);
  if (c.token !== undefined) localStorage.setItem(LS_TOKEN, c.token.trim());
  return getConfig();
}

async function get<T>(path: string): Promise<T> {
  const r = window.deck ? await window.deck.request(path) : await web.send(path);
  if (!r.ok) throw new ApiError(detail(r.body, r.status), r.status);
  return r.body as T;
}

export const health = () => get<{ ok: boolean; version: string }>("/api/v1/health");
export const models = () => get<ModelList>("/api/v1/models");
export const features = () => get<{ hostname: string; features: Record<string, boolean> }>("/api/v1/config");

/** Streams a reply. Returns a function that stops it. */
export function streamChat(
  messages: { role: Role; content: string }[],
  model: string | null,
  onEvent: (e: ChatEvent) => void,
): () => void {
  const body = { messages, model: model || null };
  if (window.deck) {
    let id: string | null = null;
    let stopped = false;
    window.deck.chat(body, onEvent).then((i) => {
      id = i;
      if (stopped) window.deck!.cancel(i);
    });
    return () => {
      stopped = true;
      if (id) window.deck!.cancel(id);
    };
  }
  const ctrl = new AbortController();
  (async () => {
    try {
      const r = await fetch(web.base() + "/api/v1/chat", {
        method: "POST",
        headers: { ...web.headers(), "Content-Type": "application/json" },
        body: JSON.stringify(body),
        signal: ctrl.signal,
      });
      if (!r.ok || !r.body) {
        onEvent({ type: "error", message: detail(await r.json().catch(() => null), r.status) });
        return;
      }
      await readSSE(r.body, onEvent);
    } catch (e) {
      if (!ctrl.signal.aborted) onEvent({ type: "error", message: detail(null, 0) });
    }
  })();
  return () => ctrl.abort();
}

export async function readSSE(stream: ReadableStream<Uint8Array>, onEvent: (e: ChatEvent) => void) {
  const reader = stream.getReader();
  const dec = new TextDecoder();
  let buf = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += dec.decode(value, { stream: true });
    let i;
    while ((i = buf.indexOf("\n\n")) >= 0) {
      const chunk = buf.slice(0, i);
      buf = buf.slice(i + 2);
      for (const line of chunk.split("\n")) {
        if (line.startsWith("data: ")) {
          try {
            onEvent(JSON.parse(line.slice(6)));
          } catch {
            /* ignore a malformed line */
          }
        }
      }
    }
  }
}

export async function transcribe(audio: Blob): Promise<string> {
  const mime = audio.type || "audio/webm";
  const r = window.deck
    ? await window.deck.transcribe(await audio.arrayBuffer(), mime)
    : await web.send("/api/v1/transcribe", { method: "POST", body: audio, headers: { "Content-Type": mime } });
  if (!r.ok) throw new ApiError(detail(r.body, r.status), r.status);
  return ((r.body as { text?: string })?.text || "").trim();
}

/** Asks the Pi for a 6-digit Apple Watch pairing code. */
export async function pairCode(): Promise<{ code: string; expires_in: number }> {
  const r = window.deck ? await window.deck.pairCode() : await web.send("/api/v1/pair/code", { method: "POST" });
  if (!r.ok) throw new ApiError(detail(r.body, r.status), r.status);
  return r.body as { code: string; expires_in: number };
}
