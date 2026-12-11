"""Optional Bonjour advertisement (_cyberdeck._tcp) so the watch can find the Pi.

Needs the `zeroconf` package. If it is missing or fails, the service runs
without it and the watch uses the hostname or IP you typed in.
"""

from __future__ import annotations

import logging
import socket
import threading

log = logging.getLogger("cyberdeck.discovery")


class Advertiser:
    def __init__(self, name: str, port: int, version: str) -> None:
        self.name, self.port, self.version = name, port, version
        self._zc = None
        self._info = None

    def start(self) -> None:
        # Name lookups and multicast setup can block for seconds; never make
        # the API wait for them.
        threading.Thread(target=self._register, name="bonjour", daemon=True).start()

    @staticmethod
    def _lan_ip() -> str | None:
        # The address the OS would use to reach the LAN. No packet is sent.
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.connect(("10.255.255.255", 1))
                ip = s.getsockname()[0]
                return None if ip.startswith("127.") else ip
        except OSError:
            return None

    def _register(self) -> None:
        try:
            from zeroconf import ServiceInfo, Zeroconf
        except ImportError:
            log.info("zeroconf not installed; Bonjour advertisement off")
            return
        ip = self._lan_ip()
        host = socket.gethostname().removesuffix(".local")
        try:
            self._info = ServiceInfo(
                "_cyberdeck._tcp.local.",
                f"{self.name}._cyberdeck._tcp.local.",
                port=self.port,
                addresses=[socket.inet_aton(ip)] if ip else None,
                properties={"version": self.version, "path": "/api/v1"},
                server=f"{host}.local.",
            )
            self._zc = Zeroconf()
            self._zc.register_service(self._info)
            log.info("Advertising _cyberdeck._tcp on port %s", self.port)
        except Exception as exc:  # never let discovery take the service down
            log.warning("Bonjour advertisement failed: %s", exc)
            self._zc = None

    def stop(self) -> None:
        if self._zc and self._info:
            try:
                self._zc.unregister_service(self._info)
                self._zc.close()
            except Exception:
                pass
