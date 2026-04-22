"""AtlasMesh v1 frame format.

A frame is a compact, self-describing unit of delivery on the mesh. Frames
are designed to survive low-bandwidth bearers (LoRa), fit inside a single
LoRa payload when possible (default target: <= 200 bytes after encoding),
and carry enough metadata to be stored and forwarded across disconnected
partitions.

See ``docs/specs/frame-format.md`` for the authoritative specification.

Wire layout (CBOR-lite, length-prefixed, big-endian)::

    +--------+----------+----------------------------------------------+
    | magic  | version  | header_len (u16) | header (cbor) | payload... |
    +--------+----------+----------------------------------------------+

``magic`` is ``b"AM"``; ``version`` is ``0x01``. The header is a CBOR map
with well-known keys defined below. We use CBOR because it is compact,
has canonical deterministic encodings, and has been standardised (RFC 8949).

To keep this foundation self-contained and dependency-light we ship a
minimal CBOR encoder/decoder covering the subset we actually use
(unsigned ints, neg ints, byte strings, text strings, arrays, maps).
Replace with ``cbor2`` later if performance matters.
"""

from __future__ import annotations

import hashlib
import struct
import time
from dataclasses import dataclass, field
from enum import IntEnum

from .identity import Identity

MAGIC = b"AM"
VERSION = 0x01
MAX_FRAME_SIZE = 1024  # soft cap; LoRa target is ~200B
SIGNATURE_LEN = 64  # Ed25519


class DeliveryClass(IntEnum):
    """How hard the network should try to deliver a frame.

    These map onto routing and archive behaviour. The runtime consults
    :mod:`atlasmesh.policy` to decide whether any given bearer/hop is
    allowed to carry a frame of a particular class.
    """

    REALTIME = 1      # voice/telemetry; best-effort, no archive
    BEST_EFFORT = 2   # default; short queues; no archive
    RELIABLE = 3      # store-and-forward on relays; archive if transit fails
    BULK = 4          # large payloads, long TTL, DTN-style
    EMERGENCY = 5     # priority; may preempt BEST_EFFORT on constrained bearers


class FrameKind(IntEnum):
    DATA = 1          # user payload
    ACK = 2           # delivery acknowledgement
    BEACON = 3        # neighbour discovery
    ROUTE = 4         # routing advertisement
    ARCHIVE_SYNC = 5  # DTN bundle exchange
    CONTROL = 6       # admin/policy/maintenance


# --- Minimal CBOR -----------------------------------------------------------
# A tiny subset of RFC 8949 sufficient for our headers. Canonical: sort map
# keys lexicographically on encode.


def _cbor_encode(value) -> bytes:
    if isinstance(value, bool):
        return b"\xf5" if value else b"\xf4"
    if value is None:
        return b"\xf6"
    if isinstance(value, int):
        if value >= 0:
            return _cbor_uint(0, value)
        return _cbor_uint(1, -1 - value)
    if isinstance(value, bytes):
        return _cbor_uint(2, len(value)) + value
    if isinstance(value, str):
        data = value.encode("utf-8")
        return _cbor_uint(3, len(data)) + data
    if isinstance(value, list):
        out = _cbor_uint(4, len(value))
        for item in value:
            out += _cbor_encode(item)
        return out
    if isinstance(value, dict):
        items = sorted(value.items(), key=lambda kv: _cbor_encode(kv[0]))
        out = _cbor_uint(5, len(items))
        for k, v in items:
            out += _cbor_encode(k) + _cbor_encode(v)
        return out
    raise TypeError(f"cannot encode {type(value).__name__}")


def _cbor_uint(major: int, n: int) -> bytes:
    head = major << 5
    if n < 24:
        return bytes([head | n])
    if n < 0x100:
        return bytes([head | 24, n])
    if n < 0x10000:
        return bytes([head | 25]) + struct.pack(">H", n)
    if n < 0x100000000:
        return bytes([head | 26]) + struct.pack(">I", n)
    return bytes([head | 27]) + struct.pack(">Q", n)


def _cbor_decode(buf: bytes, pos: int = 0):
    first = buf[pos]
    pos += 1
    major = first >> 5
    info = first & 0x1F
    if info < 24:
        n = info
    elif info == 24:
        n = buf[pos]
        pos += 1
    elif info == 25:
        n = struct.unpack(">H", buf[pos : pos + 2])[0]
        pos += 2
    elif info == 26:
        n = struct.unpack(">I", buf[pos : pos + 4])[0]
        pos += 4
    elif info == 27:
        n = struct.unpack(">Q", buf[pos : pos + 8])[0]
        pos += 8
    else:
        raise ValueError("indefinite-length CBOR not supported")

    if major == 0:
        return n, pos
    if major == 1:
        return -1 - n, pos
    if major == 2:
        return buf[pos : pos + n], pos + n
    if major == 3:
        return buf[pos : pos + n].decode("utf-8"), pos + n
    if major == 4:
        out = []
        for _ in range(n):
            v, pos = _cbor_decode(buf, pos)
            out.append(v)
        return out, pos
    if major == 5:
        out = {}
        for _ in range(n):
            k, pos = _cbor_decode(buf, pos)
            v, pos = _cbor_decode(buf, pos)
            out[k] = v
        return out, pos
    if major == 7:
        if info == 20:
            return False, pos
        if info == 21:
            return True, pos
        if info == 22:
            return None, pos
    raise ValueError(f"unsupported cbor major/info {major}/{info}")


# --- Frame model ------------------------------------------------------------


# Short header keys keep the wire compact. Kept as constants so that tests and
# the spec doc can reference the exact string.
H_ID = "i"         # frame id (bytes, 16)
H_SRC = "s"        # source node id (string, human form)
H_DST = "d"        # destination node id or group address; "*" for broadcast
H_KIND = "k"       # FrameKind
H_CLS = "c"        # DeliveryClass
H_TTL = "t"        # hop count remaining
H_TS = "ts"        # originator unix ts (seconds)
H_EXP = "ex"       # expiry unix ts (seconds)
H_SEQ = "q"        # per-source monotonic sequence
H_FLAGS = "f"      # bitfield (encrypted, signed, compressed, ...)

FLAG_ENCRYPTED = 0x01
FLAG_SIGNED = 0x02
FLAG_COMPRESSED = 0x04
FLAG_MULTIPART = 0x08


@dataclass
class Frame:
    """Represents a single AtlasMesh frame.

    Immutable for routing purposes; TTL decrement produces a copy via
    :meth:`decremented`.
    """

    src: str
    dst: str
    payload: bytes = b""
    kind: FrameKind = FrameKind.DATA
    delivery: DeliveryClass = DeliveryClass.BEST_EFFORT
    ttl: int = 8
    timestamp: int = field(default_factory=lambda: int(time.time()))
    expiry: int = 0  # 0 means no explicit expiry (policy applies default)
    seq: int = 0
    flags: int = 0
    frame_id: bytes = b""  # 16 bytes; computed if empty
    signature: bytes = b""  # optional Ed25519 signature over header+payload

    # ---- helpers ------------------------------------------------------

    def compute_id(self) -> bytes:
        """Deterministic 128-bit id from (src, seq, payload, timestamp)."""
        h = hashlib.sha256()
        h.update(self.src.encode())
        h.update(self.dst.encode())
        h.update(struct.pack(">QQ", self.seq, self.timestamp))
        h.update(self.payload)
        return h.digest()[:16]

    def decremented(self) -> Frame:
        return Frame(
            src=self.src,
            dst=self.dst,
            payload=self.payload,
            kind=self.kind,
            delivery=self.delivery,
            ttl=max(0, self.ttl - 1),
            timestamp=self.timestamp,
            expiry=self.expiry,
            seq=self.seq,
            flags=self.flags,
            frame_id=self.frame_id,
            signature=self.signature,
        )

    def is_expired(self, now: int | None = None) -> bool:
        if self.expiry == 0:
            return False
        now = int(time.time()) if now is None else now
        return now >= self.expiry

    # ---- encoding -----------------------------------------------------

    def _header_dict(self) -> dict:
        fid = self.frame_id or self.compute_id()
        return {
            H_ID: fid,
            H_SRC: self.src,
            H_DST: self.dst,
            H_KIND: int(self.kind),
            H_CLS: int(self.delivery),
            H_TTL: self.ttl,
            H_TS: self.timestamp,
            H_EXP: self.expiry,
            H_SEQ: self.seq,
            H_FLAGS: self.flags,
        }

    def signing_bytes(self) -> bytes:
        header = _cbor_encode(self._header_dict())
        return MAGIC + bytes([VERSION]) + struct.pack(">H", len(header)) + header + self.payload

    def signed(self, ident: Identity) -> Frame:
        """Return a copy with :attr:`signature` filled in and FLAG_SIGNED set."""
        if ident.node_id != self.src:
            raise ValueError("cannot sign a frame from a different identity")
        unsigned = Frame(**{**self.__dict__, "flags": self.flags | FLAG_SIGNED, "signature": b""})
        sig = ident.sign(unsigned.signing_bytes())
        return Frame(**{**unsigned.__dict__, "signature": sig})

    def verify_signature(self, ident: Identity) -> bool:
        if not (self.flags & FLAG_SIGNED) or not self.signature:
            return False
        if ident.node_id != self.src:
            return False
        unsigned = Frame(**{**self.__dict__, "signature": b""})
        return ident.verify(unsigned.signing_bytes(), self.signature)

    def encode(self) -> bytes:
        header = _cbor_encode(self._header_dict())
        if len(header) > 0xFFFF:
            raise ValueError("header too large")
        buf = MAGIC + bytes([VERSION]) + struct.pack(">H", len(header)) + header + self.payload
        if self.flags & FLAG_SIGNED:
            if len(self.signature) != SIGNATURE_LEN:
                raise ValueError("signed frame missing 64-byte signature")
            buf += self.signature
        if len(buf) > MAX_FRAME_SIZE:
            raise ValueError(f"frame exceeds MAX_FRAME_SIZE ({len(buf)} > {MAX_FRAME_SIZE})")
        return buf

    @classmethod
    def decode(cls, buf: bytes) -> Frame:
        if len(buf) < 5 or buf[:2] != MAGIC:
            raise ValueError("not an AtlasMesh frame")
        version = buf[2]
        if version != VERSION:
            raise ValueError(f"unsupported frame version {version}")
        hlen = struct.unpack(">H", buf[3:5])[0]
        header_bytes = buf[5 : 5 + hlen]
        header, _ = _cbor_decode(header_bytes)
        rest = buf[5 + hlen :]
        flags = int(header.get(H_FLAGS, 0))
        if flags & FLAG_SIGNED:
            if len(rest) < SIGNATURE_LEN:
                raise ValueError("signed frame missing signature")
            payload = rest[: len(rest) - SIGNATURE_LEN]
            signature = rest[len(rest) - SIGNATURE_LEN :]
        else:
            payload = rest
            signature = b""
        return cls(
            src=header[H_SRC],
            dst=header[H_DST],
            payload=payload,
            kind=FrameKind(int(header[H_KIND])),
            delivery=DeliveryClass(int(header[H_CLS])),
            ttl=int(header[H_TTL]),
            timestamp=int(header[H_TS]),
            expiry=int(header.get(H_EXP, 0)),
            seq=int(header.get(H_SEQ, 0)),
            flags=flags,
            frame_id=bytes(header[H_ID]),
            signature=signature,
        )
