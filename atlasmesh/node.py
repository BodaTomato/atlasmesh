"""High-level node composition.

A :class:`Node` bundles an identity, a router, a policy, and an archive.
The simulator wires nodes to each other via the bearer layer; a real
deployment would wire a node to hardware drivers using the same
interface. The node itself is deliberately transport-agnostic.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .archive import Archive
from .frame import DeliveryClass, Frame, FrameKind
from .identity import Identity
from .policy import DEFAULT_TTL_BY_CLASS, Policy, default_policy
from .routing import Router, RoutingResult


@dataclass
class NodeStats:
    originated: int = 0
    delivered: int = 0
    forwarded: int = 0
    duplicates: int = 0
    dropped: int = 0
    archived: int = 0

    def as_dict(self) -> dict:
        return dict(self.__dict__)


@dataclass
class Node:
    identity: Identity
    policy: Policy = field(default_factory=default_policy)
    _router: Router = field(init=False)
    archive: Archive = field(default_factory=lambda: Archive())
    inbox: list[Frame] = field(default_factory=list)
    stats: NodeStats = field(default_factory=NodeStats)
    _seq: int = 0

    def __post_init__(self) -> None:
        self._router = Router(self.identity.node_id, policy=self.policy)

    # -- properties ----------------------------------------------------------

    @property
    def node_id(self) -> str:
        return self.identity.node_id

    @property
    def router(self) -> Router:
        return self._router

    # -- origination ---------------------------------------------------------

    def next_seq(self) -> int:
        self._seq += 1
        return self._seq

    def build_frame(
        self,
        dst: str,
        payload: bytes,
        *,
        delivery: DeliveryClass = DeliveryClass.BEST_EFFORT,
        kind: FrameKind = FrameKind.DATA,
        ttl: int | None = None,
        sign: bool = True,
        expiry: int = 0,
    ) -> Frame:
        frame = Frame(
            src=self.node_id,
            dst=dst,
            payload=payload,
            kind=kind,
            delivery=delivery,
            ttl=ttl if ttl is not None else DEFAULT_TTL_BY_CLASS.get(delivery, 8),
            seq=self.next_seq(),
            expiry=expiry,
        )
        frame = Frame(**{**frame.__dict__, "frame_id": frame.compute_id()})
        if sign and self.identity.has_private():
            frame = frame.signed(self.identity)
        return frame

    def originate(self, frame: Frame) -> list[str]:
        self.stats.originated += 1
        if frame.delivery in (DeliveryClass.RELIABLE, DeliveryClass.BULK):
            self.archive.store(frame)
        return self._router.originate(frame)

    # -- reception -----------------------------------------------------------

    def receive(self, frame: Frame, *, from_neighbour: str | None = None) -> RoutingResult:
        result = self._router.handle(frame, from_neighbour=from_neighbour)

        if result.duplicate:
            self.stats.duplicates += 1
            return result
        if result.dropped_reason:
            self.stats.dropped += 1
            return result
        if result.archived:
            self.archive.store(frame)
            self.stats.archived += 1
            return result

        if not result.accepted:
            self.stats.dropped += 1
            return result

        if frame.dst == self.node_id or frame.dst == "*":
            self.inbox.append(frame)
            self.stats.delivered += 1

        if result.forward_to:
            self.stats.forwarded += 1

        return result
