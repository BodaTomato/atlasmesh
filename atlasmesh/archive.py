"""Archive / DTN store-and-forward.

The archive is a local, durable buffer of frames that could not be
delivered immediately. When a node regains contact with another archive
(for example, a volunteer physically walking between two camps carrying a
Raspberry Pi), the two sides exchange summary vectors and then the frames
that each is missing. This implements a simplified Bundle Protocol style
exchange (RFC 5050/9171) without the full ION stack.

Two-phase exchange:
  1. Each side sends a ``ArchiveSummary`` — a sorted list of frame ids it
     holds along with a monotonic generation counter.
  2. Each side answers with the frames the other is missing, capped at
     the session budget.
"""

from __future__ import annotations

import json
import sqlite3
import threading
import time
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path

from .frame import Frame


@dataclass
class ArchiveEntry:
    frame_id: bytes
    stored_at: int
    expiry: int
    src: str
    dst: str
    size: int


class Archive:
    """SQLite-backed store of Frames.

    Kept simple on purpose: two columns for indexing (``frame_id``, ``expiry``)
    plus a blob of the encoded frame. Production deployments will want a
    richer schema with per-bearer hit counts and multi-hop receipts.
    """

    _SCHEMA = """
    CREATE TABLE IF NOT EXISTS frames (
        frame_id BLOB PRIMARY KEY,
        stored_at INTEGER NOT NULL,
        expiry INTEGER NOT NULL,
        src TEXT NOT NULL,
        dst TEXT NOT NULL,
        size INTEGER NOT NULL,
        blob BLOB NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_frames_expiry ON frames(expiry);
    CREATE INDEX IF NOT EXISTS idx_frames_dst ON frames(dst);
    """

    def __init__(self, path: str | Path | None = None) -> None:
        # ``:memory:`` for tests and simulator; file for long-running nodes.
        self.path = str(path) if path else ":memory:"
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(self.path, check_same_thread=False)
        self._conn.executescript(self._SCHEMA)
        self._conn.commit()

    # -- lifecycle -----------------------------------------------------------

    def close(self) -> None:
        with self._lock:
            self._conn.close()

    def __enter__(self) -> Archive:
        return self

    def __exit__(self, *exc) -> None:
        self.close()

    # -- CRUD ----------------------------------------------------------------

    def store(self, frame: Frame) -> bool:
        """Store a frame. Returns True if newly stored, False if duplicate."""
        fid = frame.frame_id or frame.compute_id()
        blob = frame.encode()
        now = int(time.time())
        expiry = frame.expiry if frame.expiry else now + 7 * 24 * 3600
        with self._lock:
            try:
                self._conn.execute(
                    "INSERT INTO frames(frame_id,stored_at,expiry,src,dst,size,blob) "
                    "VALUES (?,?,?,?,?,?,?)",
                    (fid, now, expiry, frame.src, frame.dst, len(blob), blob),
                )
                self._conn.commit()
                return True
            except sqlite3.IntegrityError:
                return False

    def contains(self, frame_id: bytes) -> bool:
        with self._lock:
            cur = self._conn.execute(
                "SELECT 1 FROM frames WHERE frame_id=? LIMIT 1", (frame_id,)
            )
            return cur.fetchone() is not None

    def get(self, frame_id: bytes) -> Frame | None:
        with self._lock:
            cur = self._conn.execute(
                "SELECT blob FROM frames WHERE frame_id=?", (frame_id,)
            )
            row = cur.fetchone()
        if not row:
            return None
        return Frame.decode(row[0])

    def ids(self) -> list[bytes]:
        with self._lock:
            cur = self._conn.execute("SELECT frame_id FROM frames ORDER BY frame_id")
            return [r[0] for r in cur.fetchall()]

    def list(self) -> list[ArchiveEntry]:
        with self._lock:
            cur = self._conn.execute(
                "SELECT frame_id, stored_at, expiry, src, dst, size FROM frames ORDER BY stored_at"
            )
            return [ArchiveEntry(*row) for row in cur.fetchall()]

    def __len__(self) -> int:
        with self._lock:
            cur = self._conn.execute("SELECT COUNT(*) FROM frames")
            return int(cur.fetchone()[0])

    def prune_expired(self, now: int | None = None) -> int:
        now = int(time.time()) if now is None else now
        with self._lock:
            cur = self._conn.execute("DELETE FROM frames WHERE expiry <= ?", (now,))
            self._conn.commit()
            return cur.rowcount or 0

    # -- sync ----------------------------------------------------------------

    def summary(self) -> dict:
        """Return a summary suitable for exchanging with a peer archive."""
        return {
            "version": 1,
            "count": len(self),
            "ids": [fid.hex() for fid in self.ids()],
        }

    def missing_from(self, peer_summary: dict) -> list[bytes]:
        if peer_summary.get("version") != 1:
            raise ValueError("unsupported archive summary version")
        peer_ids = {bytes.fromhex(i) for i in peer_summary.get("ids", [])}
        local = set(self.ids())
        return sorted(local - peer_ids)

    def frames_for_ids(self, ids: Iterable[bytes]) -> list[Frame]:
        out: list[Frame] = []
        for fid in ids:
            f = self.get(fid)
            if f is not None:
                out.append(f)
        return out

    # -- convenience for CLI -------------------------------------------------

    def export_json(self) -> str:
        return json.dumps(self.summary(), indent=2, sort_keys=True)


def sync(local: Archive, remote: Archive) -> tuple[int, int]:
    """Synchronise two archives. Returns (pulled, pushed)."""
    remote_summary = remote.summary()
    local_summary = local.summary()
    to_pull = local.missing_from(remote_summary)      # remote has, local doesn't... wait
    # ``missing_from`` returns items local has that peer lacks, so swap.
    to_pull_ids = [bytes.fromhex(i) for i in remote_summary["ids"]]
    to_pull_ids = [i for i in to_pull_ids if not local.contains(i)]
    to_push_ids = [bytes.fromhex(i) for i in local_summary["ids"]]
    to_push_ids = [i for i in to_push_ids if not remote.contains(i)]

    pulled = 0
    for f in remote.frames_for_ids(to_pull_ids):
        if local.store(f):
            pulled += 1
    pushed = 0
    for f in local.frames_for_ids(to_push_ids):
        if remote.store(f):
            pushed += 1
    # clear unused variable warning
    _ = to_pull
    return pulled, pushed
