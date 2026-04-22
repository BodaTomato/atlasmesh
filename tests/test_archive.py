import time

from atlasmesh.archive import Archive, sync
from atlasmesh.frame import DeliveryClass, Frame


def _f(payload=b"x", seq=1):
    f = Frame(
        src="am1-aaaaaaaaaaaaaaaaaaaaaaaaaa",
        dst="am1-bbbbbbbbbbbbbbbbbbbbbbbbbb",
        payload=payload,
        delivery=DeliveryClass.RELIABLE,
        ttl=8,
        seq=seq,
        timestamp=int(time.time()),
    )
    return Frame(**{**f.__dict__, "frame_id": f.compute_id()})


def test_store_and_retrieve():
    a = Archive()
    f = _f()
    assert a.store(f) is True
    assert a.store(f) is False  # duplicate
    assert a.contains(f.frame_id)
    assert len(a) == 1
    back = a.get(f.frame_id)
    assert back is not None
    assert back.payload == f.payload


def test_prune_expired():
    a = Archive()
    f = Frame(
        src="am1-x",
        dst="am1-y",
        payload=b"p",
        delivery=DeliveryClass.RELIABLE,
        ttl=8,
        seq=1,
        timestamp=int(time.time()),
        expiry=int(time.time()) - 1,  # already expired
    )
    f = Frame(**{**f.__dict__, "frame_id": f.compute_id()})
    a.store(f)
    assert len(a) == 1
    pruned = a.prune_expired()
    assert pruned == 1
    assert len(a) == 0


def test_sync_exchanges_missing_frames():
    a = Archive()
    b = Archive()
    f1 = _f(payload=b"one", seq=1)
    f2 = _f(payload=b"two", seq=2)
    f3 = _f(payload=b"three", seq=3)
    a.store(f1)
    a.store(f2)
    b.store(f3)

    pulled, pushed = sync(a, b)
    # a should have gained f3; b should have gained f1 and f2
    assert pulled == 1
    assert pushed == 2
    assert a.contains(f3.frame_id)
    assert b.contains(f1.frame_id)
    assert b.contains(f2.frame_id)

    # running again should be a no-op
    p2, p3 = sync(a, b)
    assert p2 == 0
    assert p3 == 0


def test_summary_structure():
    a = Archive()
    a.store(_f())
    s = a.summary()
    assert s["version"] == 1
    assert s["count"] == 1
    assert len(s["ids"]) == 1
