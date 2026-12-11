# Troubleshooting

Start with **Settings › Test Connection** on the watch. It says which of these you have.

| The watch says | Meaning | Fix |
|---|---|---|
| Can't reach the Pi. Same Wi-Fi? | No answer at that address | See "Unreachable" below |
| Pi did not answer in time | Reached the network, but the request took more than 4 s | Is the Pi overloaded? Run `top` on the Pi. Try the IP instead of `.local`. |
| Token rejected | Token doesn't match `CDC_TOKEN` | Re-enter it in Settings; check `.env` on the Pi for spaces or quotes. After editing `.env`: `sudo systemctl restart cyberdeck-companion` |
| Add the API token in Settings | No token saved | Enter it in Settings |
| Enter the Pi's hostname or IP | Host empty or contains spaces | Fix it in Settings |
| Pi sent data the app can't read | Wrong service on that port, or versions don't match | Open `http://<pi>:8765/api/v1/health` in a browser; it should say `cyberdeck-companion` |
| Watch is offline | The watch has no network at all | Bring the iPhone nearby, or join the watch to Wi-Fi |

## Unreachable: check in this order

1. **Is the service running?** On the Pi: `systemctl status cyberdeck-companion`.
2. **Can your Mac reach it?** `curl http://raspberrypi.local:8765/api/v1/health`. If that fails too, the problem is the Pi or the network, not the watch.
3. **Try the IP address** instead of `raspberrypi.local`. On the Pi, `hostname -I` prints it. If the IP works and the name doesn't, mDNS is blocked on your network; use the IP and give the Pi a fixed one (a DHCP reservation in your router).
4. **Firewall on the Pi?** If you enabled `ufw`: `sudo ufw allow from 192.168.0.0/16 to any port 8765`.
5. **Router "client isolation" / "AP isolation".** Common on guest networks, mesh "IoT" networks and school or office Wi-Fi: devices can reach the internet but not each other. Use your main home network, or turn isolation off in the router.
6. **Different networks.** The iPhone and the Pi must be on the same Wi-Fi (not one on 5 GHz guest and one on the main network). Some routers keep 2.4 GHz and 5 GHz apart.
7. **iPhone Local Network permission.** When the iPhone relays the watch's traffic, iOS may need permission: iPhone **Settings › Privacy & Security › Local Network**. If Cyberdeck or Watch is listed, turn it on.
8. **VPN or iCloud Private Relay** on the iPhone can route traffic away from the LAN. Turn the VPN off to test.

## The AI page says Offline but System works

That's correct until something reports an AI state. Either connect your assistant (AI_INTEGRATION.md) or set `CDC_AI_PROVIDER=mock` in `.env` and restart the service to see the demo cycle.

## The temperature shows "--"

The service couldn't read `/sys/class/thermal/thermal_zone0/temp`. On a Pi 5 it exists; check with `cat /sys/class/thermal/thermal_zone0/temp`. On a Mac running the backend for testing, "--" is expected: there's no such file, and the app shows it as unavailable rather than inventing a number.

## Data is marked CACHED

The watch couldn't get fresh data for more than three refresh intervals. The numbers are the last good ones, with their age. Nothing is wrong with the app; see "Unreachable" above.

## The app closes when I lower my wrist

watchOS decides that. By default the watch face returns after 2 minutes. To keep the app in front longer: on the watch, **Settings › General › Return to Clock › Cyberdeck** › **After 1 hour**. The screen still turns off; raise your wrist to see the app again. Your watch doesn't have Always-On, and the app doesn't try to work around that.

## The complication is grey or old

It shows what the app last saw, and greys out after 20 minutes without an update. Open the app to refresh it. Background refreshes happen when watchOS allows, typically a few times an hour at most.

## Xcode: "Failed to register bundle identifier" / App Group errors

The bundle ID or App Group is already taken. Make both unique (SETUP.md, part 2) and use the same group in both targets and in `SharedSnapshot.swift`.

## Xcode can't see the watch

Unlock the iPhone and the watch, connect the iPhone by cable, turn on Developer Mode on both, and in Xcode open **Window › Devices and Simulators** and wait for "Preparing". The first connection can take 10 minutes.
