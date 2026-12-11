import { MessageSquare, PanelLeftClose, Settings, SquarePen, Trash2 } from "lucide-react";
import type { Conversation } from "@/hooks/useConversations";
import { cn } from "@/lib/utils";

export type Link = "checking" | "online" | "offline";

function groupOf(ts: number): string {
  const day = 86_400_000;
  const start = new Date();
  start.setHours(0, 0, 0, 0);
  if (ts >= start.getTime()) return "Today";
  if (ts >= start.getTime() - day) return "Yesterday";
  if (ts >= start.getTime() - 7 * day) return "Previous 7 days";
  return "Older";
}

export function Sidebar({
  conversations,
  activeId,
  link,
  host,
  onSelect,
  onNew,
  onDelete,
  onSettings,
  onCollapse,
}: {
  conversations: Conversation[];
  activeId: string | null;
  link: Link;
  host: string;
  onSelect: (id: string) => void;
  onNew: () => void;
  onDelete: (id: string) => void;
  onSettings: () => void;
  onCollapse: () => void;
}) {
  const groups: [string, Conversation[]][] = [];
  for (const c of conversations) {
    const g = groupOf(c.updatedAt);
    const last = groups[groups.length - 1];
    if (last && last[0] === g) last[1].push(c);
    else groups.push([g, [c]]);
  }

  return (
    <aside className="flex h-full w-[264px] shrink-0 flex-col border-r border-line bg-side">
      <div className="flex items-center justify-between px-3 pt-3 pb-2">
        <div className="flex items-center gap-2.5 pl-1.5">
          <img src="./berry.png" alt="" className="size-7 rounded-full" draggable={false} />
          <span className="text-[15px] font-semibold tracking-tight">Cyberdeck</span>
        </div>
        <button
          type="button"
          onClick={onCollapse}
          title="Hide sidebar (Ctrl+B)"
          aria-label="Hide sidebar"
          className="grid size-8 place-items-center rounded-lg text-faint hover:bg-raised hover:text-ink"
        >
          <PanelLeftClose className="size-[18px]" />
        </button>
      </div>

      <div className="px-3">
        <button
          type="button"
          onClick={onNew}
          className="flex w-full items-center gap-2.5 rounded-xl px-3 py-2 text-sm font-medium text-ink transition-colors hover:bg-raised"
        >
          <SquarePen className="size-4" />
          New chat
          <kbd className="ml-auto font-sans text-[11px] text-faint">Ctrl N</kbd>
        </button>
      </div>

      <nav className="mt-3 min-h-0 flex-1 overflow-y-auto px-3 pb-3" aria-label="Conversations">
        {conversations.length === 0 && (
          <p className="px-3 py-6 text-center text-[13px] leading-relaxed text-faint">
            Your chats will appear here. They're saved on this computer only.
          </p>
        )}
        {groups.map(([label, items]) => (
          <section key={label} className="mb-4">
            <h2 className="px-3 pb-1.5 text-[11px] font-semibold uppercase tracking-wider text-faint">{label}</h2>
            <ul>
              {items.map((c) => (
                <li key={c.id} className="group relative">
                  <button
                    type="button"
                    onClick={() => onSelect(c.id)}
                    aria-current={c.id === activeId ? "page" : undefined}
                    className={cn(
                      "flex w-full items-center gap-2.5 rounded-lg py-2 pr-9 pl-3 text-left text-sm transition-colors",
                      c.id === activeId ? "bg-raised text-ink" : "text-dim hover:bg-raised/60 hover:text-ink",
                    )}
                  >
                    <MessageSquare className="size-3.5 shrink-0 opacity-60" aria-hidden />
                    <span className="truncate">{c.title}</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => onDelete(c.id)}
                    title="Delete chat"
                    aria-label={`Delete “${c.title}”`}
                    className="absolute top-1/2 right-1.5 grid size-7 -translate-y-1/2 place-items-center rounded-md text-faint opacity-0 transition-opacity hover:text-berry focus:opacity-100 group-hover:opacity-100"
                  >
                    <Trash2 className="size-3.5" />
                  </button>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </nav>

      <div className="border-t border-line p-3">
        <button
          type="button"
          onClick={onSettings}
          className="flex w-full items-center gap-3 rounded-xl px-3 py-2.5 text-left transition-colors hover:bg-raised"
        >
          <span className="relative grid size-2.5 place-items-center" aria-hidden>
            <span
              className={cn(
                "size-2.5 rounded-full",
                link === "online" ? "bg-leaf" : link === "offline" ? "bg-berry" : "bg-amber",
              )}
            />
            {link === "online" && <span className="absolute size-2.5 animate-ping rounded-full bg-leaf/40 [animation-duration:2.4s]" />}
          </span>
          <span className="min-w-0 flex-1">
            <span className="block text-[13px] font-medium">
              {link === "online" ? "Pi connected" : link === "offline" ? "Pi not reachable" : "Connecting…"}
            </span>
            <span className="block truncate text-[12px] text-faint">{host}</span>
          </span>
          <Settings className="size-4 text-faint" aria-label="Settings" />
        </button>
      </div>
    </aside>
  );
}
