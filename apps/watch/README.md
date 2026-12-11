# Cyberdeck Companion

An Apple Watch app for a Raspberry Pi 5 cyberdeck. **SYSTEM** mode is a live hardware dashboard. **AI** mode is Berry, an animated raspberry robot who shows what the Pi's local assistant is doing. The watch talks to the Pi over your home Wi-Fi; no cloud, no account.

![Berry's six states](Documentation/berry-states.png)

| | |
|---|---|
| Watch app | SwiftUI, watchOS 26+, Liquid Glass controls, WidgetKit complication, demo mode |
| Pi backend | Python 3.11+, FastAPI, psutil; token-protected; about 15 % of one core at most |
| Tests | 14 backend (pytest), 21 watch (Swift Testing), all passing in the simulator |

## Start here
1. [Documentation/SETUP.md](Documentation/SETUP.md): Pi service, Xcode signing, installing on your watch.
2. [Documentation/AI_INTEGRATION.md](Documentation/AI_INTEGRATION.md): five `report_state()` calls connect your assistant.
3. [Documentation/TROUBLESHOOTING.md](Documentation/TROUBLESHOOTING.md): when the watch can't reach the Pi.

Reference: [API.md](Documentation/API.md) · [ARCHITECTURE.md](Documentation/ARCHITECTURE.md) · [TESTING.md](Documentation/TESTING.md) (what has and hasn't been tested)

## Layout
```
CyberdeckCompanion.xcodeproj   generated from project.yml (XcodeGen), committed
WatchApp/                      App · Views · Components · Animations (Berry) · Networking · Services · Persistence · Settings
WatchWidgets/                  complication
Shared/                        API models, state mapping, design tokens (app + widget)
Tests/                         watch unit tests
PiBackend/                     FastAPI service, tests, systemd unit, cyberdeck_reporter.py
Documentation/
```

Berry is drawn entirely in code from the reference character sheet. His motion system is adapted from the Frogurt three.js mascot component (see ARCHITECTURE.md).
