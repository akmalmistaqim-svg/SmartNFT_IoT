"""UDP LAN discovery broadcaster so ESP32 and mobile can auto-find backend IP."""

from __future__ import annotations

import json
import socket
import threading
from collections.abc import Iterable

DISCOVERY_UDP_PORT = 42100


def get_local_ipv4_addresses() -> list[str]:
    """Return active non-loopback local IPv4 addresses on this machine."""
    ips: set[str] = set()

    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if ip and not ip.startswith("127."):
                ips.add(ip)
    except OSError:
        pass

    # Fallback probe for default route adapter IP (no packets sent).
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("10.255.255.255", 1))
            ip = s.getsockname()[0]
            if ip and not ip.startswith("127."):
                ips.add(ip)
    except OSError:
        pass

    return sorted(ips)


def _broadcast_targets_for_ip(ip: str) -> list[str]:
    parts = ip.split(".")
    targets = ["255.255.255.255"]
    if len(parts) == 4:
        subnet_bcast = f"{parts[0]}.{parts[1]}.{parts[2]}.255"
        if subnet_bcast not in targets:
            targets.append(subnet_bcast)
    return targets


def build_beacon_payload(ip: str, port: int) -> bytes:
    """Build JSON beacon payload consumed by ESP32 and Flutter discovery."""
    payload = {
        "service": "smart-nft-backend",
        "port": port,
        "ip": ip,
        "url": f"http://{ip}:{port}",
    }
    return json.dumps(payload, separators=(",", ":")).encode("utf-8")


def send_discovery_beacons(
    api_port: int,
    udp_port: int = DISCOVERY_UDP_PORT,
    ips: Iterable[str] | None = None,
) -> int:
    """Broadcast backend presence on each active IPv4 adapter; return packets sent."""
    target_ips = list(ips) if ips is not None else get_local_ipv4_addresses()
    sent = 0
    for ip in target_ips:
        data = build_beacon_payload(ip=ip, port=api_port)
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
                sock.settimeout(0.5)
                sock.bind((ip, 0))
                for dst in _broadcast_targets_for_ip(ip):
                    try:
                        sock.sendto(data, (dst, udp_port))
                        sent += 1
                    except OSError:
                        pass
        except OSError:
            pass
    return sent


class DiscoveryBroadcaster:
    """Background daemon broadcasting backend LAN address every interval_seconds."""

    def __init__(
        self,
        api_port: int = 8000,
        udp_port: int = DISCOVERY_UDP_PORT,
        interval_seconds: float = 3.0,
    ) -> None:
        self.api_port = api_port
        self.udp_port = udp_port
        self.interval_seconds = interval_seconds
        self._stop_event = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        if self._thread is not None and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(
            target=self._run_loop,
            name="smart-nft-discovery",
            daemon=True,
        )
        self._thread.start()

    def stop(self) -> None:
        self._stop_event.set()
        if self._thread is not None and self._thread.is_alive():
            self._thread.join(timeout=1.0)

    def _run_loop(self) -> None:
        while not self._stop_event.is_set():
            send_discovery_beacons(
                api_port=self.api_port,
                udp_port=self.udp_port,
            )
            self._stop_event.wait(self.interval_seconds)
