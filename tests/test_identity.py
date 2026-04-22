from pathlib import Path

from atlasmesh.identity import (
    Identity,
    load_identity,
    node_id_from_public_key,
    node_id_is_valid,
    save_identity,
)


def test_generate_identity_has_valid_node_id():
    ident = Identity.generate()
    assert node_id_is_valid(ident.node_id)
    assert ident.node_id == node_id_from_public_key(ident.public_key)
    assert len(ident.public_key) == 32
    assert len(ident.private_key) == 32


def test_sign_verify_roundtrip():
    ident = Identity.generate()
    msg = b"disaster response checkpoint"
    sig = ident.sign(msg)
    assert ident.verify(msg, sig)
    assert not ident.verify(msg + b"!", sig)


def test_seed_is_deterministic():
    seed = b"\x01" * 32
    a = Identity.from_seed(seed)
    b = Identity.from_seed(seed)
    assert a.node_id == b.node_id
    assert a.public_key == b.public_key


def test_keystore_roundtrip(tmp_path: Path):
    ident = Identity.generate()
    path = tmp_path / "node.key.json"
    save_identity(path, ident)
    loaded = load_identity(path)
    assert loaded.node_id == ident.node_id
    assert loaded.public_key == ident.public_key
    assert loaded.private_key == ident.private_key


def test_public_only_identity_cannot_sign():
    ident = Identity.generate()
    pub_only = Identity.public_only(ident.node_id, ident.public_key)
    assert not pub_only.has_private()
    try:
        pub_only.sign(b"x")
    except ValueError:
        pass
    else:
        raise AssertionError("expected ValueError")


def test_invalid_node_id_rejected():
    assert not node_id_is_valid("bogus")
    assert not node_id_is_valid("am1-!")
