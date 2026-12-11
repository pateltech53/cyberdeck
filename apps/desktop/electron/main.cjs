// Cyberdeck Chat: the desktop window for the AI on your Pi.
//
// * Serves the built app from app://local (a secure origin, so the microphone works).
// * Makes every request to the Pi backend itself, so the token never enters the page.
// * Keeps the token encrypted with the system keyring when one exists (safeStorage),
//   otherwise in a file only your user can read (mode 600).
const { app, BrowserWindow, protocol, net, session, ipcMain, shell, safeStorage, Menu, screen, systemPreferences } = require("electron");
const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const crypto = require("node:crypto");

protocol.registerSchemesAsPrivileged([
  { scheme: "app", privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true, stream: true } },
]);

const DIST = path.join(__dirname, "..", "dist");
const DEFAULT_URL = "http://127.0.0.1:8765";

// ---------- settings ----------
const configFile = () => path.join(app.getPath("userData"), "settings.json");

function readConfig() {
  try {
    return JSON.parse(fs.readFileSync(configFile(), "utf8"));
  } catch {
    return {};
  }
}

function writeConfig(c) {
  fs.mkdirSync(path.dirname(configFile()), { recursive: true });
  fs.writeFileSync(configFile(), JSON.stringify(c, null, 2), { mode: 0o600 });
  fs.chmodSync(configFile(), 0o600);
}

function getToken() {
  const c = readConfig();
  if (process.env.CDC_TOKEN) return process.env.CDC_TOKEN.trim();
  if (c.tokenEnc && safeStorage.isEncryptionAvailable()) {
    try {
      return safeStorage.decryptString(Buffer.from(c.tokenEnc, "base64"));
    } catch {
      return "";
    }
  }
  return c.token || "";
}

function baseUrl() {
  const raw = (process.env.CDC_URL || readConfig().url || DEFAULT_URL).trim().replace(/\/+$/, "");
  const u = new URL(raw); // throws on nonsense
  if (u.protocol !== "http:" && u.protocol !== "https:") throw new Error("Address must start with http:// or https://");
  return u.toString().replace(/\/+$/, "");
}

function publicConfig() {
  let url = DEFAULT_URL;
  try {
    url = baseUrl();
  } catch {}
  return { url, hasToken: !!getToken() };
}

// ---------- requests to the Pi ----------
const API_PATHS = /^\/api\/v1\/(health|models|config|status|ai\/state|ai\/response)$/;

async function call(pathname, init = {}, timeoutMs = 6000) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const r = await fetch(baseUrl() + pathname, {
      ...init,
      signal: init.signal || ctrl.signal,
      headers: { Authorization: `Bearer ${getToken()}`, ...(init.headers || {}) },
    });
    const body = await r.json().catch(() => null);
    return { ok: r.ok, status: r.status, body };
  } catch (e) {
    return { ok: false, status: 0, body: { detail: e && e.name === "AbortError" ? "The Pi didn't answer in time." : "Can't reach the Pi backend. Is it running?" } };
  } finally {
    clearTimeout(timer);
  }
}

const streams = new Map(); // id -> AbortController

function registerIpc() {
  ipcMain.handle("config:get", () => publicConfig());
  ipcMain.handle("config:set", (_e, c) => {
    const cur = readConfig();
    const next = { ...cur };
    if (c && typeof c.url === "string") {
      const u = c.url.trim() || DEFAULT_URL;
      new URL(u); // validate
      next.url = u.slice(0, 300);
    }
    if (c && typeof c.token === "string" && c.token.trim()) {
      const t = c.token.trim().slice(0, 500);
      delete next.token;
      delete next.tokenEnc;
      if (safeStorage.isEncryptionAvailable()) next.tokenEnc = safeStorage.encryptString(t).toString("base64");
      else next.token = t; // file is mode 600
    }
    writeConfig(next);
    return publicConfig();
  });

  ipcMain.handle("api:get", (_e, pathname) => {
    if (typeof pathname !== "string" || !API_PATHS.test(pathname)) return { ok: false, status: 400, body: { detail: "Not allowed" } };
    return call(pathname);
  });

  ipcMain.handle("api:pairCode", () => call("/api/v1/pair/code", { method: "POST" }));

  ipcMain.handle("api:transcribe", (_e, audio, mime) => {
    if (!(audio instanceof ArrayBuffer) && !ArrayBuffer.isView(audio)) return { ok: false, status: 400, body: { detail: "No audio" } };
    const type = typeof mime === "string" && /^audio\/[\w.+-]+(;.*)?$/.test(mime) ? mime : "audio/webm";
    return call("/api/v1/transcribe", { method: "POST", body: Buffer.from(audio), headers: { "Content-Type": type } }, 120_000);
  });

  ipcMain.handle("chat:start", (e, body) => {
    const id = crypto.randomUUID();
    const ctrl = new AbortController();
    streams.set(id, ctrl);
    const send = (ev) => {
      if (!e.sender.isDestroyed()) e.sender.send("chat:event", id, ev);
    };
    (async () => {
      try {
        const r = await fetch(baseUrl() + "/api/v1/chat", {
          method: "POST",
          signal: ctrl.signal,
          headers: { Authorization: `Bearer ${getToken()}`, "Content-Type": "application/json" },
          body: JSON.stringify(body),
        });
        if (!r.ok || !r.body) {
          const b = await r.json().catch(() => null);
          const msg = b && typeof b.detail === "string" ? b.detail : r.status === 401 ? "The token was refused. Check it in Settings." : `The backend answered ${r.status}.`;
          send({ type: "error", message: msg });
          return;
        }
        // Forward Server-Sent Events as they arrive.
        const dec = new TextDecoder();
        let buf = "";
        for await (const chunk of r.body) {
          buf += dec.decode(chunk, { stream: true });
          let i;
          while ((i = buf.indexOf("\n\n")) >= 0) {
            const block = buf.slice(0, i);
            buf = buf.slice(i + 2);
            for (const line of block.split("\n")) {
              if (!line.startsWith("data: ")) continue;
              try {
                send(JSON.parse(line.slice(6)));
              } catch {}
            }
          }
        }
      } catch (err) {
        if (!ctrl.signal.aborted) send({ type: "error", message: "Can't reach the Pi backend. Is it running?" });
      } finally {
        streams.delete(id);
      }
    })();
    return id;
  });

  ipcMain.handle("chat:cancel", (_e, id) => {
    streams.get(id)?.abort();
    streams.delete(id);
  });
}

// ---------- window ----------
async function createWindow() {
  if (process.platform === "darwin") {
    try { await systemPreferences.askForMediaAccess("microphone"); } catch {}
  }
  const win = new BrowserWindow({
    width: 1200,
    height: 800,
    minWidth: 480,
    minHeight: 400,
    backgroundColor: "#0d0e11",
    show: false,
    title: "Cyberdeck Chat",
    icon: path.join(__dirname, "..", "dist", "berry.png"),
    autoHideMenuBar: true,
    webPreferences: { contextIsolation: true, sandbox: true, nodeIntegration: false, preload: path.join(__dirname, "preload.cjs") },
  });
  win.once("ready-to-show", () => {
    win.show();
    // Small screens (a 7" cyberdeck display): fill it.
    if (process.argv.includes("--fullscreen")) win.setFullScreen(true);
    else if (win.getBounds().width >= screen.getPrimaryDisplay().workAreaSize.width) win.maximize();
  });

  // Links in answers open in the system browser; the app window never navigates away.
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:\/\//.test(url)) shell.openExternal(url);
    return { action: "deny" };
  });
  win.webContents.on("will-navigate", (e, url) => {
    if (!url.startsWith("app://local/") && url !== process.env.CYBERDECK_DEV_URL + "/") e.preventDefault();
  });

  await win.loadURL(process.env.CYBERDECK_DEV_URL || "app://local/index.html");
}

app.whenReady().then(() => {
  registerIpc();
  protocol.handle("app", (req) => {
    const { pathname } = new URL(req.url);
    const file = path.normalize(path.join(DIST, decodeURIComponent(pathname)));
    if (!file.startsWith(DIST)) return new Response("Not found", { status: 404 });
    return net.fetch(pathToFileURL(file).toString());
  });
  // Only the microphone (for voice input) is ever granted.
  session.defaultSession.setPermissionRequestHandler((_wc, permission, cb, details) =>
    cb(permission === "media" && (!details.mediaTypes || details.mediaTypes.every((t) => t === "audio"))),
  );
  session.defaultSession.setPermissionCheckHandler((_wc, permission) => permission === "media");
  Menu.setApplicationMenu(
    Menu.buildFromTemplate([
      ...(process.platform === "darwin" ? [{ role: "appMenu" }] : []),
      { label: "View", submenu: [{ role: "togglefullscreen" }, { role: "reload" }, { role: "toggleDevTools" }, { type: "separator" }, { role: "resetZoom" }, { role: "zoomIn" }, { role: "zoomOut" }] },
      { role: "editMenu" },
    ]),
  );
  createWindow();
});

app.on("window-all-closed", () => app.quit());
