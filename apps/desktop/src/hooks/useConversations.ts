import { useCallback, useEffect, useRef, useState } from "react";
import type { Role } from "@/lib/api";

// Conversations live only on this computer (localStorage). The Pi keeps no history.

export interface Message {
  id: string;
  role: Role;
  content: string;
  error?: string;
  /** Still streaming in. */
  pending?: boolean;
}

export interface Conversation {
  id: string;
  title: string;
  updatedAt: number;
  messages: Message[];
}

const KEY = "cdchat.conversations.v1";
export const uid = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36);

function load(): Conversation[] {
  try {
    const raw = JSON.parse(localStorage.getItem(KEY) || "[]") as Conversation[];
    // A reply that was streaming when the app closed is kept as far as it got.
    return raw.map((c) => ({ ...c, messages: c.messages.map((m) => ({ ...m, pending: false })) }));
  } catch {
    return [];
  }
}

export function titleFrom(text: string): string {
  const t = text.replace(/\s+/g, " ").trim();
  return t.length > 42 ? t.slice(0, 41).trimEnd() + "…" : t || "New chat";
}

export function useConversations() {
  const [list, setList] = useState<Conversation[]>(load);
  const [activeId, setActiveId] = useState<string | null>(() => list[0]?.id ?? null);
  const saveTimer = useRef<number>();

  // Streaming updates arrive many times a second; save at most twice a second.
  useEffect(() => {
    window.clearTimeout(saveTimer.current);
    saveTimer.current = window.setTimeout(() => localStorage.setItem(KEY, JSON.stringify(list)), 500);
  }, [list]);

  const active = list.find((c) => c.id === activeId) ?? null;

  const create = useCallback((first: Message): string => {
    const id = uid();
    setList((l) => [{ id, title: titleFrom(first.content), updatedAt: Date.now(), messages: [first] }, ...l]);
    setActiveId(id);
    return id;
  }, []);

  const update = useCallback((id: string, fn: (msgs: Message[]) => Message[]) => {
    setList((l) => {
      const i = l.findIndex((c) => c.id === id);
      if (i < 0) return l;
      const c = { ...l[i], messages: fn(l[i].messages), updatedAt: Date.now() };
      return [c, ...l.slice(0, i), ...l.slice(i + 1)];
    });
  }, []);

  const patchMessage = useCallback((convId: string, msgId: string, fn: (m: Message) => Message) => {
    // Edits a message in place without moving the conversation up the list.
    setList((l) => l.map((c) => (c.id !== convId ? c : { ...c, messages: c.messages.map((m) => (m.id === msgId ? fn(m) : m)) })));
  }, []);

  const remove = useCallback((id: string) => {
    setList((l) => l.filter((c) => c.id !== id));
    setActiveId((a) => (a === id ? null : a));
  }, []);

  const rename = useCallback((id: string, title: string) => {
    setList((l) => l.map((c) => (c.id === id ? { ...c, title: titleFrom(title) } : c)));
  }, []);

  return { list, active, activeId, setActiveId, create, update, patchMessage, remove, rename };
}
