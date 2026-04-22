"""Routing: epidemic + store-and-forward with loop suppression.

Epidemic flooding is a pragmatic baseline for intermittent mesh networks:
nodes forward frames they have not seen recently to every neighbour they
have a link to. Each node keeps a Bloom-ish seen-set keyed by ``frame_id``
to avoid re-broadcasting the same frame.

Smarter routing (BATMAN-adv style link metrics, DSR-like source routing,
DTN Spray-and-Wait) can be layered on top of :class:`Router` by subclass
or by replacing the selection step. The defaults are chosen to *just work*
for 5-20 nodes in a field team.
"""

from __future__ import annotations

import time
from collections import OrderedDict
from collections.abc import Iterable
from dataclasses import dataclass, field

from .frame import Frame, FrameKind
from .policy import Policy, PolicyDecision


class SeenCache:
    """Bounded LRU set of frame ids with timestamp for expiry."""

    def __init__(self, capacity: int = 4096, ttl_seconds: int = 3600) -> None:
        self.capacity = capacity
        self.ttl = ttl_seconds
        self._items: OrderedDict[bytes, float] = OrderedDict()

    def _evict(self, now: float) -> None:
        cutoff = now - self.ttl
        while self._items and next(iter(self._items.values())) < cutoff:
            self._items.popitem(last=False)
        while len(self._items) > self.capacity:
            self._items.popitem(last=False)

    def add(self, frame_id: bytes) -> bool:
        """Returns True if this id is new, False if already seen."""
        now = time.time()
        self._evict(now)
        if frame_id in self._items:
            self._items.move_to_end(frame_id)
            self._items[frame_id] = now
            return False
        self._items[frame_id] = now
        return True

    def __contains__(self, frame_id: bytes) -> bool:
        return frame_id in self._items

    def __len__(self) -> int:
        return len(self._items)


@dataclass
class NeighbourState:
    node_id: str
    last_seen: float = 0.0
    link_quality: float = 1.0   # 0..1; 1 = perfect
    bearer: str = "unknown"

    def is_stale(self, timeout: float = 120.0, now: float | None = None) -> bool:
        now = time.time() if now is None else now
        return (now - self.last_seen) > timeout


@dataclass
class RoutingResult:
    accepted: bool = False
    duplicate: bool = False
    forward_to: list[str] = field(default_factory=list)
    archived: bool = False
    dropped_reason: str | None = None


class Router:
    """Per-node routing state."""

    def __init__(self, node_id: str, policy: Policy | None = None) -> None:
        from .policy import default_policy

        self.node_id = node_id
        self.policy = policy or default_policy()
        self.seen = SeenCache()
        self.neighbours: dict[str, NeighbourState] = {}

    # -- neighbour discovery -------------------------------------------------

    def observe_beacon(self, src: str, *, bearer: str = "unknown", link_quality: float = 1.0) -> None:
        n = self.neighbours.get(src) or NeighbourState(node_id=src, bearer=bearer)
        n.last_seen = time.time()
        n.bearer = bearer
        n.link_quality = max(0.0, min(1.0, link_quality))
        self.neighbours[src] = n

    def active_neighbours(self) -> list[NeighbourState]:
        return [n for n in self.neighbours.values() if not n.is_stale()]

    # -- frame handling ------------------------------------------------------

    def handle(self, frame: Frame, *, from_neighbour: str | None = None) -> RoutingResult:
        """Process an incoming frame and decide local/forward behaviour."""
        fid = frame.frame_id or frame.compute_id()
        if fid in self.seen:
            return RoutingResult(accepted=False, duplicate=True)

        verdict = self.policy.evaluate_inbound(frame)
        if verdict == PolicyDecision.DROP:
            self.seen.add(fid)
            return RoutingResult(dropped_reason="policy")

        self.seen.add(fid)

        result = RoutingResult(accepted=True)
        if verdict == PolicyDecision.ARCHIVE:
            result.archived = True
            return result

        # Don't forward frames addressed directly to us.
        if frame.dst == self.node_id:
            return result

        # Don't forward control/beacons to avoid feedback loops.
        if frame.kind in (FrameKind.BEACON,):
            return result

        if not self.policy.should_forward(frame):
            return result

        # Target selection: broadcast to every active neighbour except the
        # one we got it from. A fancier router can use the destination id and
        # a link-state map to cut the fan-out.
        targets = [
            n.node_id
            for n in self.active_neighbours()
            if n.node_id != from_neighbour and n.node_id != frame.src
        ]
        result.forward_to = targets
        return result

    # -- origination ---------------------------------------------------------

    def originate(self, frame: Frame) -> list[str]:
        """Call when *we* create a frame. Returns the initial fan-out."""
        fid = frame.frame_id or frame.compute_id()
        self.seen.add(fid)
        return [n.node_id for n in self.active_neighbours() if n.node_id != frame.src]


def describe_neighbours(neighbours: Iterable[NeighbourState]) -> list[dict]:
    return [
        {
            "node_id": n.node_id,
            "bearer": n.bearer,
            "link_quality": round(n.link_quality, 3),
            "last_seen": int(n.last_seen),
            "stale": n.is_stale(),
        }
        for n in neighbours
    ]
