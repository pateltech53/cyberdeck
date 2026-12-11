# Setup guide

Two halves: the **Pi backend** (a small Python service on the Raspberry Pi 5) and the **watch app** (built on your Mac with Xcode and installed on your Apple Watch). Do part 1 first: you need its token for part 3.

What you need:
- Raspberry Pi 5 running Raspberry Pi OS (Bookworm or newer), on the same Wi-Fi as your iPhone and watch.
- A Mac with Xcode 26.5 or newer. (This project was built with Xcode 26.5.)
- An Apple Watch on **watchOS 26.0 or newer**, paired to an iPhone. watchOS 26 runs on Series 6 and later, SE (2nd gen) and later, and every Ultra. The app does not need Always-On Display.
- A free Apple ID is enough to install on your own watch. (Free-account builds expire after 7 days; reinstall from Xcode when that happens.)

---

## Part 1: Pi backend

Run these commands **on the Pi** (over SSH or in its terminal).

**1. Copy the project to the Pi.** From your Mac, in the folder that contains `CyberdeckCompanion`:
```bash
scp -r CyberdeckCompanion/PiBackend pi@raspberrypi.local:/home/pi/CyberdeckCompanion/
```
If your Pi's user is not `pi`, change both `pi` parts. If `raspberrypi.local` does not work, use the Pi's IP address (find it on the Pi with `hostname -I`).

**2. Make a virtual environment and install dependencies.** On the Pi:
```bash
cd ~/CyberdeckCompanion/PiBackend
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
```
Expected: it ends with `Successfully installed fastapi… psutil… uvicorn… zeroconf…`.

**3. Create your token.**
```bash
python3 -c 'import secrets; print(secrets.token_urlsafe(24))'
```
It prints something like `q3V…` (32 characters). Copy it somewhere safe; you'll type it into the watch in part 3.

**4. Create `.env`.**
```bash
cp .env.example .env
nano .env
```
Paste the token after `CDC_TOKEN=` (no spaces, no quotes). Leave `CDC_AI_PROVIDER=push`, or set it to `mock` to watch Berry cycle through every state before your real assistant is connected. Save with Ctrl+O, Enter, then Ctrl+X. `.env` is in `.gitignore`: never commit it.

**5. Run it once by hand.**
```bash
.venv/bin/python -m app
```
Expected: `Uvicorn running on http://0.0.0.0:8765`. Leave it running.

**6. Check it from your Mac**, in a new Terminal window (replace TOKEN):
```bash
curl http://raspberrypi.local:8765/api/v1/health
```
```bash
curl -H "Authorization: Bearer TOKEN" http://raspberrypi.local:8765/api/v1/status
```
The first prints `{"ok":true,…}`. The second prints JSON with `"cpu_temp_c"` showing a real number on the Pi. If you get `{"detail":"Missing or wrong token"}`, the token doesn't match `.env`. Stop the service on the Pi with Ctrl+C.

**7. Start it automatically at boot.**
```bash
sudo cp deploy/cyberdeck-companion.service /etc/systemd/system/
```
If your user is not `pi`, edit the `User=`, `WorkingDirectory=` and `ExecStart=` lines first: `sudo nano /etc/systemd/system/cyberdeck-companion.service`.
```bash
sudo systemctl daemon-reload
```
```bash
sudo systemctl enable --now cyberdeck-companion
```
```bash
systemctl status cyberdeck-companion
```
Expected: `active (running)`. Logs: `journalctl -u cyberdeck-companion -f`.

The service is limited to 15 % of one CPU core and 150 MB of memory (in the unit file), so it can't starve the LLM.

---

## Part 2: Open and sign the watch app

On your Mac:

1. Open `CyberdeckCompanion/CyberdeckCompanion.xcodeproj` in Xcode.
2. In the left sidebar, click the blue **CyberdeckCompanion** project icon, then the **CyberdeckCompanion** target, then the **Signing & Capabilities** tab.
3. Tick **Automatically manage signing** and choose your **Team** (your Apple ID; add it in Xcode › Settings › Accounts if it isn't listed).
4. Change **Bundle Identifier** from `com.cyberdeck.companion` to something unique, for example `com.yourname.cyberdeck`.
5. Under **App Groups**, replace `group.com.cyberdeck.companion` with `group.com.yourname.cyberdeck`.
6. Repeat steps 3–5 for the **CyberdeckWidgets** target. Its bundle ID must start with the app's, for example `com.yourname.cyberdeck.widgets`, and it must use the **same** App Group.
7. Open `Shared/SharedSnapshot.swift` and change `appGroup` to the same group name.

Expected: no red errors in Signing & Capabilities.

> If you change `project.yml` and regenerate with XcodeGen, steps 4–7 are overwritten; edit the IDs in `project.yml` instead.

## Part 3: Run it

**In the simulator first (no Pi needed):**
1. In the Xcode toolbar, choose the scheme **CyberdeckCompanion** and a simulator such as **Apple Watch SE 3 (40mm)**.
2. Press ⌘R. Berry appears; the app has no address yet, so he's asleep ("Offline").
3. Tap the ⚙ button (top left), scroll down, and turn on **Demo Mode**. Close Settings. Berry wakes up with a violet DEMO badge. Tap the ⏩ glass button to step through every state.

**On your watch:**
1. Unlock your iPhone, keep the watch on your wrist and unlocked, and connect the iPhone to the Mac with a cable the first time.
2. On the watch: **Settings › Privacy & Security › Developer Mode** → On (the watch restarts). If Developer Mode isn't listed, run the app once from Xcode first; the option appears after that.
3. In Xcode's device menu, choose your watch (it appears under your iPhone) and press ⌘R. The first install can take several minutes.
4. On the watch, open **Cyberdeck**, tap ⚙ and enter:
   - **Host**: `raspberrypi.local` (or the Pi's IP, e.g. `192.168.1.42`)
   - **Port**: `8765`
   - **Token**: the token from part 1. Typing on the watch is slow: with your iPhone nearby, a notification lets you type it on the iPhone keyboard instead.
5. Tap **Test Connection**. Expected: ✓ `Connected to <hostname> · v1.0.0`.
6. Tap ✓ (top right). The toolbar dot turns green; swipe up or turn the Digital Crown for SYSTEM mode.

**Add the complication:** long-press the watch face › **Edit** › swipe to **Complications** › tap a slot › choose **Cyberdeck**.

## Part 4: Connect your real assistant

See [AI_INTEGRATION.md](AI_INTEGRATION.md). Until you do, with `CDC_AI_PROVIDER=push` Berry shows **Offline** on the AI page while SYSTEM mode works normally. That is correct: nothing has reported an AI state yet.

## Dependencies

| Where | What | Install |
|---|---|---|
| Pi | Python 3.11+ (ships with Raspberry Pi OS) | – |
| Pi | fastapi, uvicorn, pydantic, psutil, zeroconf (optional) | `pip install -r requirements.txt` |
| Mac, tests only | pytest, httpx | `pip install -r requirements-dev.txt` |
| Mac | Xcode 26.5+, watchOS 26 SDK | App Store |
| Mac, optional | XcodeGen (only to regenerate the project) | `brew install xcodegen` |

The watch app uses only Apple frameworks: SwiftUI, WidgetKit, WatchKit, Security, Foundation. There are no third-party Swift packages.

## Running the tests

Backend (on the Mac or the Pi):
```bash
cd CyberdeckCompanion/PiBackend && .venv/bin/pip install -r requirements-dev.txt && .venv/bin/python -m pytest -q
```
Watch app: in Xcode press ⌘U, or:
```bash
cd CyberdeckCompanion && xcodebuild test -project CyberdeckCompanion.xcodeproj -scheme CyberdeckCompanion -destination 'platform=watchOS Simulator,name=Apple Watch SE 3 (40mm)'
```

## Using HTTPS (optional)

Plain HTTP on your home network means someone else on the **same Wi-Fi** could read the status JSON and the token. That's acceptable on a trusted home network; not on school or café Wi-Fi. To add HTTPS, put Caddy in front of the service (`sudo apt install caddy`) with a certificate from your own local CA (`mkcert`). You'd then also have to install that CA's profile on the iPhone and trust it, and change the app's `http://` to `https://` in `Endpoint.baseURL()`. It's doable, but it's a project of its own; the simplest real protection is to keep the Pi on your home network only.
