"""Discrete-event simulator.

The simulator runs a virtual AtlasMesh network entirely in-process.
It is used for: smoke tests, protocol experiments, demos to funders,
NGO training exercises, and CI. It is NOT a radio-level simulator —
the bearer model is a coarse latency + loss approximation suitable
for reasoning about reachability and delivery classes.

Usage::

    sim = Simulator(seed=0)
    alice = sim.add_node("alice")
    bob = sim.add_node("bob")
    sim.link(alice.node_id, bob.node_id, BearerProfile.lora_sf9_eu())
    sim.send_text(alice, bob.node_id, "hello")
    sim.run_for(seconds=5)
"""

from __future__ import annotations

import heapq
import itertools
import random
from collections.abc import Callable
from dataclasses import dataclass, field

from .bearer import BearerProfile
from .frame import DeliveryClass, Frame
from .identity import Identity
from .node import Node


@dataclass(order=True)
class _Event:
    at_ms: float
    seq: int
    kind: str = field(compare=False)
    data: dict = field(compare=False, default_factory=dict)


@dataclass
class Link:
    a: str
    b: str
    profile: BearerProfile
    bidirectional: bool = True


class Simulator:
    """In-memory discrete-event network simulator."""

    def __init__(self, seed: int = 0, event_sink: Callable[[dict], None] | None = None) -> None:
        self.rng = random.Random(seed)
        self.now_ms: float = 0.0
        self._queue: list[_Event] = []
        self._seq = itertools.count()
        self.nodes: dict[str, Node] = {}
        self.nodes_by_name: dict[str, Node] = {}
        self.links: list[Link] = []
        self.event_sink = event_sink or (lambda ev: None)
        self._trace: list[dict] = []

    # -- topology ------------------------------------------------------------

    def add_node(self, name: str, *, seed: bytes | None = None) -> Node:
        ident = Identity.from_seed(seed) if seed else Identity.generate()
        node = Node(identity=ident)
        self.nodes[node.node_id] = node
        self.nodes_by_name[name] = node
        self._emit({"t": self.now_ms, "type": "node.add", "name": name, "node_id": node.node_id})
        return node

    def link(self, a: str, b: str, profile: BearerProfile, *, bidirectional: bool = True) -> Link:
        node_a = self.nodes.get(a) or self._by_name(a)
        node_b = self.nodes.get(b) or self._by_name(b)
        link = Link(a=node_a.node_id, b=node_b.node_id, profile=profile, bidirectional=bidirectional)
        self.links.append(link)
        # beacon exchange so routers know about the neighbour
        node_a.router.observe_beacon(node_b.node_id, bearer=profile.name)
        if bidirectional:
            node_b.router.observe_beacon(node_a.node_id, bearer=profile.name)
        self._emit(
            {
                "t": self.now_ms,
                "type": "link.add",
                "a": node_a.node_id,
                "b": node_b.node_id,
                "bearer": profile.name,
            }
        )
        return link

    def partition(self, a: str, b: str) -> None:
        """Remove every link between ``a`` and ``b``."""
        node_a = self.nodes.get(a) or self._by_name(a)
        node_b = self.nodes.get(b) or self._by_name(b)
        self.links = [
            lk
            for lk in self.links
            if not (
                (lk.a == node_a.node_id and lk.b == node_b.node_id)
                or (lk.bidirectional and lk.a == node_b.node_id and lk.b == node_a.node_id)
            )
        ]
        self._emit({"t": self.now_ms, "type": "partition", "a": node_a.node_id, "b": node_b.node_id})

    def _by_name(self, name: str) -> Node:
        if name in self.nodes_by_name:
            return self.nodes_by_name[name]
        if name in self.nodes:
            return self.nodes[name]
        raise KeyError(f"unknown node: {name}")

    # -- sending -------------------------------------------------------------

    def send_text(
        self,
        src: Node | str,
        dst: str,
        text: str,
        *,
        delivery: DeliveryClass = DeliveryClass.BEST_EFFORT,
    ) -> Frame:
        src_node = src if isinstance(src, Node) else self._by_name(src)
        dst_id = dst if dst in self.nodes or dst == "*" else self._by_name(dst).node_id
        frame = src_node.build_frame(dst_id, text.encode("utf-8"), delivery=delivery)
        targets = src_node.originate(frame)
        self._emit(
            {
                "t": self.now_ms,
                "type": "send",
                "src": src_node.node_id,
                "dst": dst_id,
                "frame_id": frame.frame_id.hex(),
                "delivery": int(delivery),
                "bytes": len(frame.encode()),
            }
        )
        for tgt in targets:
            self._schedule_delivery(src_node.node_id, tgt, frame)
        return frame

    # -- event loop ----------------------------------------------------------

    def _schedule_delivery(self, from_id: str, to_id: str, frame: Frame) -> None:
        link = self._find_link(from_id, to_id)
        if link is None:
            return
        if link.profile.sample_loss(self.rng):
            self._emit(
                {
                    "t": self.now_ms,
                    "type": "loss",
                    "from": from_id,
                    "to": to_id,
                    "frame_id": frame.frame_id.hex(),
                    "bearer": link.profile.name,
                }
            )
            return
        latency = link.profile.sample_latency_ms(len(frame.payload), self.rng)
        self._push(
            _Event(
                at_ms=self.now_ms + latency,
                seq=next(self._seq),
                kind="deliver",
                data={"from": from_id, "to": to_id, "frame": frame},
            )
        )

    def _find_link(self, a: str, b: str):
        for lk in self.links:
            if lk.a == a and lk.b == b:
                return lk
            if lk.bidirectional and lk.a == b and lk.b == a:
                return lk
        return None

    def _push(self, ev: _Event) -> None:
        heapq.heappush(self._queue, ev)

    def step(self) -> bool:
        if not self._queue:
            return False
        ev = heapq.heappop(self._queue)
        self.now_ms = ev.at_ms
        if ev.kind == "deliver":
            self._handle_delivery(ev.data["from"], ev.data["to"], ev.data["frame"])
        return True

    def run_for(self, seconds: float) -> None:
        deadline = self.now_ms + seconds * 1000.0
        while self._queue and self._queue[0].at_ms <= deadline:
            self.step()
        self.now_ms = max(self.now_ms, deadline)

    def run_until_idle(self, max_events: int = 10_000) -> None:
        i = 0
        while self._queue and i < max_events:
            self.step()
            i += 1

    # -- delivery ------------------------------------------------------------

    def _handle_delivery(self, from_id: str, to_id: str, frame: Frame) -> None:
        recipient = self.nodes.get(to_id)
        if recipient is None:
            return
        dec = frame.decremented()
        result = recipient.receive(dec, from_neighbour=from_id)
        self._emit(
            {
                "t": self.now_ms,
                "type": "recv",
                "from": from_id,
                "to": to_id,
                "frame_id": dec.frame_id.hex(),
                "accepted": result.accepted,
                "duplicate": result.duplicate,
                "archived": result.archived,
                "dropped_reason": result.dropped_reason,
                "forward_count": len(result.forward_to),
            }
        )
        if result.accepted and result.forward_to:
            for nxt in result.forward_to:
                self._schedule_delivery(to_id, nxt, dec)

    # -- introspection -------------------------------------------------------

    def _emit(self, event: dict) -> None:
        self._trace.append(event)
        self.event_sink(event)

    def trace(self) -> list[dict]:
        return list(self._trace)

    def topology(self) -> dict:
        return {
            "nodes": [
                {"name": name, "node_id": node.node_id}
                for name, node in self.nodes_by_name.items()
            ],
            "links": [
                {"a": lk.a, "b": lk.b, "bearer": lk.profile.name, "bidirectional": lk.bidirectional}
                for lk in self.links
            ],
        }

    def stats(self) -> dict:
        return {
            name: node.stats.as_dict() for name, node in self.nodes_by_name.items()
        }
