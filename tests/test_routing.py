import time

from atlasmesh.frame import DeliveryClass, Frame, FrameKind
from atlasmesh.routing import Router, SeenCache


def _f(src, dst, payload=b"x", ttl=4, seq=1, kind=FrameKind.DATA, delivery=DeliveryClass.BEST_EFFORT):
    f = Frame(src=src, dst=dst, payload=payload, ttl=ttl, seq=seq, kind=kind, delivery=delivery,
              timestamp=int(time.time()))
    return Frame(**{**f.__dict__, "frame_id": f.compute_id()})


def test_seen_cache_detects_duplicates():
    c = SeenCache()
    assert c.add(b"a") is True
    assert c.add(b"a") is False
    assert b"a" in c


def test_router_drops_duplicates():
    r = Router("am1-me")
    r.observe_beacon("am1-peer")
    f = _f("am1-peer", "am1-me")
    first = r.handle(f, from_neighbour="am1-peer")
    second = r.handle(f, from_neighbour="am1-peer")
    assert first.accepted and not first.duplicate
    assert second.duplicate


def test_router_forwards_to_other_neighbours():
    r = Router("am1-me")
    r.observe_beacon("am1-a")
    r.observe_beacon("am1-b")
    r.observe_beacon("am1-c")
    f = _f("am1-a", "am1-target", ttl=4)
    result = r.handle(f, from_neighbour="am1-a")
    assert result.accepted
    # should forward to b and c, not back to a and not to src
    assert set(result.forward_to) == {"am1-b", "am1-c"}


def test_router_does_not_forward_when_ttl_exhausted():
    r = Router("am1-me")
    r.observe_beacon("am1-a")
    r.observe_beacon("am1-b")
    f = _f("am1-a", "am1-target", ttl=1)  # after decrement this reaches next hop with ttl 0
    result = r.handle(f, from_neighbour="am1-a")
    assert result.accepted
    assert result.forward_to == []


def test_originate_targets_all_neighbours():
    r = Router("am1-me")
    r.observe_beacon("am1-a")
    r.observe_beacon("am1-b")
    f = _f("am1-me", "am1-target")
    targets = r.originate(f)
    assert set(targets) == {"am1-a", "am1-b"}


def test_beacons_are_not_forwarded():
    r = Router("am1-me")
    r.observe_beacon("am1-a")
    r.observe_beacon("am1-b")
    f = _f("am1-a", "*", kind=FrameKind.BEACON)
    result = r.handle(f, from_neighbour="am1-a")
    assert result.forward_to == []
