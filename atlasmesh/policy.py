"""Delivery policy.

The policy module decides whether a frame should be accepted, forwarded,
or dropped by a given node. NGOs deploying AtlasMesh frequently need to
tune behaviour per-bearer (e.g. no large attachments over LoRa, no
emergency preemption on civilian ISM bands in some countries) so policy
is first-class and easy to override from YAML or code.

Policy decisions are intentionally deterministic so that two nodes with
the same policy set make the same call without coordination.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .frame import DeliveryClass, Frame, FrameKind

# Maximum frame size hints by delivery class (bytes). Used for admission
# control when the application constructs a frame. Individual bearers may
# enforce tighter caps.
MAX_SIZE_BY_CLASS = {
    DeliveryClass.REALTIME: 64,
    DeliveryClass.BEST_EFFORT: 200,
    DeliveryClass.RELIABLE: 800,
    DeliveryClass.BULK: 4096,  # may be fragmented by application layer
    DeliveryClass.EMERGENCY: 512,
}

# Default TTLs (hop counts).
DEFAULT_TTL_BY_CLASS = {
    DeliveryClass.REALTIME: 4,
    DeliveryClass.BEST_EFFORT: 8,
    DeliveryClass.RELIABLE: 12,
    DeliveryClass.BULK: 16,
    DeliveryClass.EMERGENCY: 12,
}


class PolicyDecision:
    ACCEPT = "accept"
    DROP = "drop"
    ARCHIVE = "archive"  # accept locally but do not forward


@dataclass
class Policy:
    """Per-node policy. Override in YAML for deployments.

    Attributes:
        allowed_classes: The delivery classes this node is willing to carry.
        max_relay_ttl: Upper bound on the TTL a relay is willing to honor.
        allow_unsigned_emergency: Whether EMERGENCY frames may be accepted
            without a signature. Defaults to ``False`` — emergency frames
            should be authenticated to prevent abuse, but some deployments
            (e.g. one-shot panic beacons from sealed hardware) may need it.
        blocklist_src: Set of source node ids to always drop.
        rate_limit_per_minute: Soft cap per source per minute (0 = unlimited).
    """

    allowed_classes: set[DeliveryClass] = field(default_factory=lambda: set(DeliveryClass))
    max_relay_ttl: int = 16
    allow_unsigned_emergency: bool = False
    blocklist_src: set[str] = field(default_factory=set)
    rate_limit_per_minute: int = 0

    def evaluate_inbound(self, frame: Frame, *, now: int | None = None) -> str:
        """Decide what to do with a frame we just received."""
        if frame.src in self.blocklist_src:
            return PolicyDecision.DROP
        if frame.delivery not in self.allowed_classes:
            return PolicyDecision.DROP
        if frame.is_expired(now=now):
            return PolicyDecision.DROP
        if frame.kind == FrameKind.DATA and len(frame.payload) > MAX_SIZE_BY_CLASS.get(
            frame.delivery, 200
        ):
            return PolicyDecision.DROP
        if (
            frame.delivery == DeliveryClass.EMERGENCY
            and not frame.signature
            and not self.allow_unsigned_emergency
        ):
            return PolicyDecision.DROP
        if frame.ttl <= 0:
            # TTL exhausted: keep locally if reliable/bulk (the archive may
            # still deliver it) otherwise drop.
            if frame.delivery in (DeliveryClass.RELIABLE, DeliveryClass.BULK):
                return PolicyDecision.ARCHIVE
            return PolicyDecision.DROP
        return PolicyDecision.ACCEPT

    def should_forward(self, frame: Frame) -> bool:
        """Decide if a node that just accepted a frame should also relay it."""
        if frame.ttl <= 1:
            return False
        if frame.ttl > self.max_relay_ttl:
            return False
        return frame.kind not in (FrameKind.ACK, FrameKind.BEACON)


def default_policy() -> Policy:
    return Policy()
