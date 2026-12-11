// The only bridge between the page and the system: a small, fixed API.
// The token stays in the main process; the page can ask for a fixed set of
// backend paths and nothing else.
const { contextBridge, ipcRenderer } = require("electron");

const listeners = new Map(); // stream id -> callback
const early = new Map(); // events that arrived before the id was returned

ipcRenderer.on("chat:event", (_e, id, ev) => {
  const cb = listeners.get(id);
  if (cb) {
    cb(ev);
    if (ev.type === "done" || ev.type === "error") listeners.delete(id);
  } else {
    if (!early.has(id)) early.set(id, []);
    early.get(id).push(ev);
  }
});

contextBridge.exposeInMainWorld("deck", {
  getConfig: () => ipcRenderer.invoke("config:get"),
  setConfig: (c) => ipcRenderer.invoke("config:set", c),
  request: (path) => ipcRenderer.invoke("api:get", path),
  pairCode: () => ipcRenderer.invoke("api:pairCode"),
  transcribe: (audio, mime) => ipcRenderer.invoke("api:transcribe", audio, mime),
  chat: async (body, onEvent) => {
    const id = await ipcRenderer.invoke("chat:start", body);
    listeners.set(id, onEvent);
    for (const ev of early.get(id) || []) onEvent(ev);
    early.delete(id);
    return id;
  },
  cancel: (id) => {
    listeners.delete(id);
    return ipcRenderer.invoke("chat:cancel", id);
  },
});
