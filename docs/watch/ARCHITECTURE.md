# Architecture

```
┌──────────────── Raspberry Pi 5 ────────────────┐         ┌────────────── Apple Watch ──────────────┐
│ your assistant ─POST─▶ FastAPI service :8765   │  Wi-Fi  │ PiAPIClient (URLSession, 4 s timeout)    │
│                        ├ SystemMonitor (psutil)│◀────────│   ▲                                      │
│                        ├ AIStateProvider       │  HTTP + │ StatusRepository (@Observable)           │
│                        └ Advertiser (Bonjour)  │  Bearer │   ├ poll loop, backoff, stale rules      │
└────────────────────────────────────────────────┘         │   ├ StatusCache (last good JSON)         │
                                                            │   └ SharedSnapshot ─▶ App Group ─▶ Widget│
                                                            │ Views: AIModeView · SystemOverviewView   │
                                                            │ BerryBotView = TimelineView + Canvas     │
                                                            └──────────────────────────────────────────┘
```

## Files

| Path | Role |
|---|---|
| `Shared/APIModels.swift` | Codable mirror of the API. Every metric optional. Tolerant date parsing for Python's microseconds. |
| `Shared/CompanionMood.swift` | **The only Pi-to-watch state mapping**, plus the metric threshold bands. |
| `Shared/DeckTheme.swift` | Colour tokens (with computed contrast) and number formatting. |
| `Shared/SharedSnapshot.swift` | The tiny summary handed to the complication through the App Group. |
| `WatchApp/Networking/PiAPIClient.swift` | Requests, auth header, error mapping (`PiError`). Behind the `PiDataSource` protocol so demo mode and tests swap in. |
| `WatchApp/Services/StatusRepository.swift` | Owns all state: polling, backoff, staleness, cache, complication updates. Views only read it. |
| `WatchApp/Services/DemoDataSource.swift` | Simulated Pi. Never cached, always badged DEMO. |
| `WatchApp/Persistence/` | Keychain for the token; a JSON file for the last good data. |
| `WatchApp/Animations/BerryPose.swift` | Berry's motion as a pure function of time. |
| `WatchApp/Animations/BerryRenderer.swift` | Draws a pose into a `Canvas`. |
| `WatchApp/Animations/BerryBotView.swift` | `TimelineView` driver, pausing rules, accessibility. |
| `WatchWidgets/` | WidgetKit complication. |
| `PiBackend/app/` | FastAPI service: `main.py` (routes, auth), `services/` (monitor, AI adapter, Bonjour), `models/schemas.py`. |

## Lifecycle: what happens when

| Moment | What the app does |
|---|---|
| Launch | Restores the cached status from disk, so it's on screen immediately, labelled CACHED. Then `resume()` starts the poll loop. |
| Active | Polls every *refresh* seconds (default 5), or every 2 s while Berry is listening, thinking or responding. |
| Wrist down (`inactive`) | `pause()`: cancels the loop and writes the cache. The screen keeps its content. Berry's `TimelineView` is paused (scene not active, luminance reduced), showing a still pose with the same expression. |
| Back to the app | `resume()`: cached data is already showing; an immediate fetch follows, and Berry waves if he was offline. The selected page is kept. |
| `background` | Pauses and books one background refresh about 30 min out. |
| Background refresh | One fetch, no retries. Updates the cache and complication, then books the next. watchOS decides when it actually runs. |
| Pi unreachable | Last data stays, labelled `CACHED · 4m AGO` in amber, with grey gauges and a red message. Retries back off 5 → 10 → 20 → 40 → 60 s. A wrong token or empty address stops retrying until Settings change. |
| Pi up, AI down | SYSTEM stays live; AI shows OFFLINE, "AI offline". |

## Why these choices (watchOS constraints)

- **No screen-on tricks.** No workout, mindfulness or audio session is used to stay awake: that would be misuse, drains the battery, and the App Store rejects it. Extended runtime sessions aren't used either, since none of their supported purposes (workouts, mindfulness, physical therapy, alarms) fits. You raise your wrist and the app is there.
- **TimelineView where time drives the picture, not the network.** Berry (`.animation`, 30 fps, paused when the scene isn't active or the wrist is down; static unless `context.cadence == .live`), the freshness label and uptime (`.periodic` every 1 s), and the stale check (every 5 s). Each computes from the timeline's `context.date`, never `Date.now`, so a frame for a future date is correct. Berry's pose is deterministic (hashed noise instead of `random()`) for the same reason. TimelineView never fetches data.
- **Bonjour browsing isn't possible on the watch.** Since watchOS 9, the Network framework (`NWBrowser`, `NWConnection`) is limited to apps that stream audio (Apple TN3135). The watch uses `URLSession` with a hostname or IP; `raspberrypi.local` resolves through the system's mDNS. The Pi still advertises `_cyberdeck._tcp` for other clients.
- **How the request travels.** When the iPhone is nearby, watchOS usually sends the watch's requests through the iPhone over Bluetooth, and the iPhone forwards them to your Wi-Fi. When it's away, the watch uses Wi-Fi directly, but only networks it knows. Either way, the Pi must be reachable from your home Wi-Fi.
- **ATS.** `NSAllowsLocalNetworking` permits plain HTTP to `.local` names; IP addresses aren't subject to ATS. Nothing reaches the internet.
- **Liquid Glass only on the control layer.** The status pill (a button that opens the answer) and the demo ⏩ button use `glassEffect` inside one `GlassEffectContainer`; toolbar buttons get system glass. Gauges and readouts are content, so they sit on solid graphite, per Apple's guidance to keep glass off content.
- **Complication honesty.** It reads only what the app last saw. Entries at +0, +10 and +20 min let it turn grey on its own after 20 min; it never claims second-by-second freshness. Reloads are limited to a mood change or once every 10 min, within the WidgetKit budget.

## Berry, the companion

Your raspberry robot from the reference sheet, drawn in code: no image assets. The motion system is a port of the Frogurt three.js mascot's: one `pose(t)` function per state; a 0.45 s smootherstep (6t⁵−15t⁴+10t³) blend from the old pose to the new; breathing (`sin(1.6t)` squash and stretch around the seat); eye saccades to a new target every 2.8 s; blinks at a hashed moment every 4.2 s; the "done" hop (crouch, parabola, landing squash) when an answer starts; the "limit" startle-shake every 2.2 s for errors; staggered rising thought bubbles; and an orbiting spark that passes **behind** the head (drawn before the body when its depth is negative). Intensity *Subtle* scales motion to 55 %; *Off*, or Reduce Motion, shows a still pose that keeps the expression.
