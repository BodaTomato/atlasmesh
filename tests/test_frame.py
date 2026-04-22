import pytest

from atlasmesh.frame import (
    FLAG_SIGNED,
    MAX_FRAME_SIZE,
    DeliveryClass,
    Frame,
    FrameKind,
)
from atlasmesh.identity import Identity


def _mkframe(**kw):
    defaults = dict(
        src="am1-aaaaaaaaaaaaaaaaaaaaaaaaaa",
        dst="am1-bbbbbbbbbbbbbbbbbbbbbbbbbb",
        payload=b"hello",
        seq=1,
        timestamp=1700000000,
    )
    defaults.update(kw)
    f = Frame(**defaults)
    return Frame(**{**f.__dict__, "frame_id": f.compute_id()})


def test_encode_decode_roundtrip():
    f = _mkframe()
    enc = f.encode()
    assert len(enc) < MAX_FRAME_SIZE
    g = Frame.decode(enc)
    assert g.src == f.src
    assert g.dst == f.dst
    assert g.payload == f.payload
    assert g.frame_id == f.frame_id
    assert g.delivery == DeliveryClass.BEST_EFFORT
    assert g.kind == FrameKind.DATA


def test_decode_rejects_bad_magic():
    with pytest.raises(ValueError):
        Frame.decode(b"XX\x01\x00\x00")


def test_frame_id_is_deterministic():
    a = _mkframe(timestamp=1700000000, seq=42, payload=b"payload")
    b = _mkframe(timestamp=1700000000, seq=42, payload=b"payload")
    assert a.compute_id() == b.compute_id()


def test_decremented_copies_everything_but_ttl():
    f = _mkframe(ttl=5)
    g = f.decremented()
    assert g.ttl == 4
    assert g.src == f.src
    assert g.payload == f.payload
    assert g.frame_id == f.frame_id


def test_signed_frame_roundtrip_and_verification():
    ident = Identity.generate()
    f = _mkframe(src=ident.node_id)
    signed = f.signed(ident)
    assert signed.flags & FLAG_SIGNED
    assert len(signed.signature) == 64
    enc = signed.encode()
    decoded = Frame.decode(enc)
    assert decoded.verify_signature(ident)

    # tamper with payload -> verification must fail
    tampered = Frame(**{**decoded.__dict__, "payload": decoded.payload + b"!"})
    assert not tampered.verify_signature(ident)


def test_cannot_sign_with_wrong_identity():
    a = Identity.generate()
    b = Identity.generate()
    f = _mkframe(src=a.node_id)
    with pytest.raises(ValueError):
        f.signed(b)


def test_large_payload_is_rejected():
    big = b"A" * (MAX_FRAME_SIZE + 100)
    f = _mkframe(payload=big)
    with pytest.raises(ValueError):
        f.encode()
