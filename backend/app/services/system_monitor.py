"""Reads the Pi's hardware state with psutil and the kernel's thermal zone.

Cheap by design: one psutil call per metric, cached for about a second, so a
watch polling every few seconds costs the LLM nothing noticeable.
"""

from __future__ import annotations

import socket
import threading
import time
from datetime import datetime, timezone
from pathlib import Path

import psutil

from app.models.schemas import Network, NetworkInterface, Usage

THERMAL_ZONE = Path("/sys/class/thermal/thermal_zone0/temp")


def read_cpu_temp_c() -> float | None:
    """CPU temperature in Celsius, or None where the hardware does not expose it."""
    try:
        milli = int(THERMAL_ZONE.read_text().strip())
        return round(milli / 1000.0, 1)
    except (OSError, ValueError):
        pass
    try:
        temps = psutil.sensors_temperatures()  # type: ignore[attr-defined]
    except (AttributeError, OSError):
        return None
    for key in ("cpu_thermal", "coretemp", "k10temp", "soc_thermal"):
        if temps.get(key):
            return round(temps[key][0].current, 1)
    return None


def _kind(name: str) -> str:
    if name.startswith("wl"):  # wlan0, wlp2s0
        return "wifi"
    if name.startswith(("eth", "en")):
        return "ethernet"
    return "other"


def read_network() -> Network:
    stats = psutil.net_if_stats()
    addrs = psutil.net_if_addrs()
    interfaces: list[NetworkInterface] = []
    for name, st in stats.items():
        if name == "lo" or name.startswith(("lo", "utun", "awdl", "llw", "bridge", "anpi", "ap", "gif", "stf")):
            continue
        ipv4 = next((a.address for a in addrs.get(name, []) if a.family == socket.AF_INET), None)
        if not ipv4 and not name.startswith(("wlan", "eth")):
            continue
        interfaces.append(NetworkInterface(name=name, ipv4=ipv4, is_up=st.isup, kind=_kind(name)))
    connected = any(i.is_up and i.ipv4 for i in interfaces)
    return Network(connected=connected, interfaces=interfaces)


class SystemMonitor:
    def __init__(self, disk_path: str = "/", cache_seconds: float = 1.0) -> None:
        self.disk_path = disk_path
        self.cache_seconds = cache_seconds
        self._lock = threading.Lock()
        self._cached: dict | None = None
        self._cached_at = 0.0
        # psutil's first non-blocking cpu_percent call returns 0.0; prime it.
        psutil.cpu_percent(interval=None)

    def sample(self) -> dict:
        with self._lock:
            now = time.monotonic()
            if self._cached and now - self._cached_at < self.cache_seconds:
                return self._cached
            self._cached = self._read()
            self._cached_at = now
            return self._cached

    def _read(self) -> dict:
        try:
            vm = psutil.virtual_memory()
            memory = Usage(used_bytes=vm.total - vm.available, total_bytes=vm.total, percent=round(vm.percent, 1))
        except Exception:
            memory = Usage()
        try:
            du = psutil.disk_usage(self.disk_path)
            storage = Usage(used_bytes=du.used, total_bytes=du.total, percent=round(du.percent, 1))
        except Exception:
            storage = Usage()
        try:
            boot = psutil.boot_time()
            uptime = int(time.time() - boot)
            boot_dt = datetime.fromtimestamp(boot, tz=timezone.utc)
        except Exception:
            uptime, boot_dt = None, None
        try:
            cpu = round(min(100.0, max(0.0, psutil.cpu_percent(interval=None))), 1)
        except Exception:
            cpu = None
        return {
            "hostname": socket.gethostname(),
            "cpu_percent": cpu,
            "cpu_temp_c": read_cpu_temp_c(),
            "memory": memory,
            "storage": storage,
            "uptime_seconds": uptime,
            "boot_time": boot_dt,
            "network": read_network(),
            "measured_at": datetime.now(timezone.utc),
        }
