"""Bearer abstraction.

A *bearer* is anything that carries a frame from one node to another.
Real bearers include LoRa radios, WiFi ad-hoc links, Bluetooth LE, and
a USB-to-USB "sneakernet" synced via the archive module. The rest of
the system only cares that a bearer can ``deliver(frame) -> bool`` to
a neighbour and that it exposes a rough latency and loss model so the
simulator can reason about delivery time.

Real drivers will implement the same interface, minus the simulator
internals. See ``docs/specs/bearer-abstraction.md`` for a longer
discussion.
"""

from __future__ import annotations

import random
from dataclasses import dataclass


@dataclass
class BearerProfile:
    """Static parameters that describe a bearer's capacity and reliability."""

    name: str
    max_payload: int            # per-frame hard cap
    throughput_bps: float       # steady-state bits per second
    base_latency_ms: float      # min one-hop latency
    loss_rate: float            # 0..1 probability a frame is lost per hop
    duty_cycle: float = 1.0     # fraction of time we may transmit (regulatory)

    @classmethod
    def lora_sf9_eu(cls) -> BearerProfile:
        """EU868 LoRa, spreading factor 9, 125 kHz BW — a sensible default."""
        return cls(
            name="lora-sf9-eu868",
            max_payload=200,
            throughput_bps=1_760,
            base_latency_ms=300,
            loss_rate=0.08,
            duty_cycle=0.01,  # strict 1% duty cycle at 868 MHz
        )

    @classmethod
    def lora_sf7_na(cls) -> BearerProfile:
        return cls(
            name="lora-sf7-us915",
            max_payload=200,
            throughput_bps=5_470,
            base_latency_ms=120,
            loss_rate=0.05,
            duty_cycle=1.0,
        )

    @classmethod
    def wifi_adhoc(cls) -> BearerProfile:
        return cls(
            name="wifi-adhoc",
            max_payload=1500,
            throughput_bps=2_000_000,
            base_latency_ms=10,
            loss_rate=0.01,
            duty_cycle=1.0,
        )

    @classmethod
    def sneakernet(cls) -> BearerProfile:
        """A human carrying a Pi between sites. Huge latency, huge throughput."""
        return cls(
            name="sneakernet",
            max_payload=4096,
            throughput_bps=10_000_000_000,  # effectively unlimited per-trip
            base_latency_ms=60 * 60 * 1000,  # 1 hour average
            loss_rate=0.0,
            duty_cycle=1.0,
        )

    def sample_latency_ms(self, payload_len: int, rng: random.Random | None = None) -> float:
        """Rough latency model: base + time-on-air."""
        toa_ms = (payload_len * 8.0 / max(1.0, self.throughput_bps)) * 1000.0
        r = rng or random
        jitter = r.uniform(0.9, 1.3)
        return (self.base_latency_ms + toa_ms) * jitter

    def sample_loss(self, rng: random.Random | None = None) -> bool:
        r = rng or random
        return r.random() < self.loss_rate
