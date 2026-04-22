import time

from atlasmesh.frame import DeliveryClass, Frame, FrameKind
from atlasmesh.policy import Policy, PolicyDecision


def _f(**kw):
    defaults = dict(
        src="am1-peer",
        dst="am1-me",
        payload=b"hello",
        kind=FrameKind.DATA,
        delivery=DeliveryClass.BEST_EFFORT,
        ttl=4,
        timestamp=int(time.time()),
        seq=1,
    )
    defaults.update(kw)
    f = Frame(**defaults)
    return Frame(**{**f.__dict__, "frame_id": f.compute_id()})


def test_policy_accepts_default():
    p = Policy()
    assert p.evaluate_inbound(_f()) == PolicyDecision.ACCEPT


def test_policy_drops_blocked_source():
    p = Policy(blocklist_src={"am1-peer"})
    assert p.evaluate_inbound(_f()) == PolicyDecision.DROP


def test_policy_drops_disallowed_class():
    p = Policy(allowed_classes={DeliveryClass.BEST_EFFORT})
    assert p.evaluate_inbound(_f(delivery=DeliveryClass.BULK)) == PolicyDecision.DROP


def test_policy_drops_expired():
    p = Policy()
    expired = _f(expiry=int(time.time()) - 1)
    assert p.evaluate_inbound(expired) == PolicyDecision.DROP


def test_policy_drops_oversized_payload():
    p = Policy()
    oversized = _f(payload=b"A" * 5000, delivery=DeliveryClass.BEST_EFFORT)
    assert p.evaluate_inbound(oversized) == PolicyDecision.DROP


def test_policy_drops_unsigned_emergency_by_default():
    p = Policy()
    em = _f(delivery=DeliveryClass.EMERGENCY)
    assert p.evaluate_inbound(em) == PolicyDecision.DROP


def test_policy_allows_unsigned_emergency_when_opted_in():
    p = Policy(allow_unsigned_emergency=True)
    em = _f(delivery=DeliveryClass.EMERGENCY, payload=b"SOS")
    assert p.evaluate_inbound(em) == PolicyDecision.ACCEPT


def test_policy_archives_ttl_exhausted_reliable():
    p = Policy()
    f = _f(delivery=DeliveryClass.RELIABLE, ttl=0)
    assert p.evaluate_inbound(f) == PolicyDecision.ARCHIVE


def test_should_forward_respects_max_ttl():
    p = Policy(max_relay_ttl=4)
    f = _f(ttl=3)
    assert p.should_forward(f) is True
    f = _f(ttl=5)
    assert p.should_forward(f) is False
