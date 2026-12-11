# What has been tested, and how

Tested on 10 December 2026, on a Mac with Xcode 26.5 and the watchOS 26.5 simulator. **Nothing here has been run on a Raspberry Pi or on a physical Apple Watch yet.** Those are on the checklist at the end.

## Automated

**Backend: 14 tests, all pass** (`PiBackend/tests/test_api.py`, pytest, Python 3.11).
Covers: refuses to start without a token or with one under 16 characters; `/health` is public; all four protected endpoints return 401 without a token or with a wrong one, and 200 with it; `/status` has every field, with temperature a number or null; AI state is offline until reported; the push round trip (thinking → responding with preview → idle); previews cut to 140 characters; POST needs the token; an invalid state gives 422; a stale busy state falls back to idle; the mock provider; `/config` doesn't contain the token.

**Watch app: 21 tests, all pass** (`Tests/CompanionTests.swift`, Swift Testing, Apple Watch SE 3 40 mm simulator).
- JSON decoding: a full status; missing metrics decode to nil and display as unavailable; an unknown AI state decodes as `.unknown` and shows as idle; malformed JSON throws; three Python date formats parse.
- State mapping: every Pi state maps to the expected watch state; unreachable is always offline.
- Thresholds; endpoint validation (empty host, bad port, spaces); URL errors map to readable messages (timeout, unreachable, no network); a client with no token refuses before touching the network.
- Repository: an online fetch shows live data; when offline, the last data is kept but marked stale and mood is offline; AI endpoint down while the Pi is up shows AI offline with system data live; backoff grows to a 60 s cap and stops on a wrong token; the cache is restored on relaunch and shown as stale.
- Animation: the pose blends from the old face to the new over 0.45 s; the pose is a pure function of time; intensity Off means no movement but the same expression; every mood has a distinct face.
- Freshness wording (LIVE, CACHED · 4m AGO, NO DATA YET, DEMO DATA).

## Manual, in the simulator, against the real backend

The backend ran on the Mac in mock mode (`CDC_AI_PROVIDER=mock`), and the simulator app connected to it over HTTP with a real token. Checked by screenshot:

- [x] Connects; toolbar indicator green; Berry waves hello on first connection.
- [x] AI states change on screen as the backend's mock cycle moves: Ready, Listening (violet glass tint, waveforms), Thinking (hand to chin, gear cloud, orbit), Answering (preview in the pill).
- [x] Tapping the pill opens the latest answer (fetched from `/ai/response`), even after the assistant has gone back to idle. *A bug found and fixed here: the sheet first showed "Nothing yet."*
- [x] SYSTEM mode shows live CPU, RAM and disk; temperature shows "--" because the Mac has no thermal zone (correct: not invented).
- [x] Backend stopped: data stays, header turns `CACHED · 24s AGO` in amber, gauges grey, red "Can't reach the Pi", red indicator; the AI page shows Berry asleep with "Unreachable".
- [x] Backend restarted and app relaunched: immediately LIVE again.
- [x] Settings: labelled fields; the saved token isn't shown ("Token · saved").
- [x] Demo mode: DEMO badge, violet indicator, the ⏩ glass button steps through the states.
- [x] Bonjour: `dns-sd -B _cyberdeck._tcp` on the Mac sees "Cyberdeck".
- [x] All six faces rendered to images and compared with your reference sheet.

## Not yet verified (do these on the real hardware)

- [ ] Backend on the Pi 5: real CPU temperature, `wlan0` address, the systemd unit, the CPU and memory limits.
- [ ] Watch app on your physical watch, reaching the Pi both with the iPhone nearby and with the iPhone away (Wi-Fi only).
- [ ] Battery use over a 10-minute session with Berry animating.
- [ ] Lowering the wrist pauses polling and animation; raising it resumes them. (Coded and unit-tested at the repository level; the simulator doesn't reproduce wrist-down.)
- [ ] Background refresh and the complication updating on a real watch face. (These build and run, but the simulator doesn't schedule background refresh realistically.)
- [ ] Test Connection, Reset Configuration and the pickers in Settings: the simulator wouldn't scroll the form, so these weren't tapped. The logic underneath is unit-tested.
- [ ] VoiceOver read-through on the watch.

## Demonstration checklist

1. Pi on, service running (`systemctl status cyberdeck-companion`).
2. Watch on the same Wi-Fi as the Pi (or iPhone nearby); open Cyberdeck. Green indicator.
3. AI page: Berry idle. Run `python cyberdeck_reporter.py listening`, then `thinking`, then `responding "Hello"`, then `idle "Hello"` on the Pi; show each face.
4. Tap the pill: the latest answer.
5. Turn the Crown to SYSTEM: live gauges; tap Details.
6. Stop the service (`sudo systemctl stop cyberdeck-companion`): within about 15 s the data is labelled CACHED and Berry falls asleep. Start it again: he wakes up and waves.
7. Show the complication on the watch face.
8. For a demo without the Pi: Settings › Demo Mode and the ⏩ button.
