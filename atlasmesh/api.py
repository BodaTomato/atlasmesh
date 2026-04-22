"""Local control-plane HTTP API.

Implemented on top of the Python stdlib ``http.server`` so that the core
package has no additional runtime dependencies. For a richer experience
(OpenAPI, auth, streaming) install the ``[api]`` extras and use the
FastAPI variant under ``atlasmesh.api_fastapi`` (not included in this
foundation — see the roadmap).

The API is intentionally minimal and local-only. It is designed to be
exposed to a dashboard running on the same Pi, not to the public
internet. Deployments that need remote access should put a properly
authenticated reverse proxy in front of it.

Endpoints::

    GET  /healthz                 -> {"ok": true}
    GET  /version                 -> {"version": "..."}
    GET  /nodes                   -> list of simulated nodes
    POST /nodes                   -> {"name": "..."} creates a simulated node
    POST /messages                -> {"from": "...", "to": "...", "text": "..."}
    GET  /trace                   -> list of recent simulator events
    GET  /stats                   -> per-node stats

This instance is backed by a shared in-process :class:`Simulator` that
starts empty; it is useful for local experimentation and integration
tests.
"""

from __future__ import annotations

import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import __version__
from .bearer import BearerProfile
from .frame import DeliveryClass
from .simulator import Simulator

_lock = threading.Lock()
_sim = Simulator(seed=0)


def _json_response(handler: BaseHTTPRequestHandler, status: int, body: dict | list) -> None:
    payload = json.dumps(body).encode("utf-8")
    handler.send_response(status)
    handler.send_header("Content-Type", "application/json")
    handler.send_header("Content-Length", str(len(payload)))
    handler.end_headers()
    handler.wfile.write(payload)


class _Handler(BaseHTTPRequestHandler):
    server_version = f"atlasmesh/{__version__}"

    def log_message(self, fmt: str, *args) -> None:  # silence default stderr spam
        return

    # -- GET --------------------------------------------------------------
    def do_GET(self) -> None:  # noqa: N802 (stdlib name)
        if self.path == "/healthz":
            return _json_response(self, 200, {"ok": True})
        if self.path == "/version":
            return _json_response(self, 200, {"version": __version__})
        if self.path == "/nodes":
            with _lock:
                body = [
                    {"name": name, "node_id": node.node_id, "inbox": len(node.inbox)}
                    for name, node in _sim.nodes_by_name.items()
                ]
            return _json_response(self, 200, body)
        if self.path == "/trace":
            with _lock:
                body = _sim.trace()[-500:]
            return _json_response(self, 200, body)
        if self.path == "/stats":
            with _lock:
                body = _sim.stats()
            return _json_response(self, 200, body)
        if self.path == "/topology":
            with _lock:
                body = _sim.topology()
            return _json_response(self, 200, body)
        _json_response(self, 404, {"error": "not found", "path": self.path})

    # -- POST -------------------------------------------------------------
    def do_POST(self) -> None:  # noqa: N802 (stdlib name)
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length else b""
        try:
            payload = json.loads(raw.decode("utf-8")) if raw else {}
        except json.JSONDecodeError:
            return _json_response(self, 400, {"error": "invalid json"})

        if self.path == "/nodes":
            name = payload.get("name")
            if not name:
                return _json_response(self, 400, {"error": "name required"})
            with _lock:
                if name in _sim.nodes_by_name:
                    return _json_response(self, 409, {"error": "node exists"})
                node = _sim.add_node(name)
            return _json_response(self, 201, {"name": name, "node_id": node.node_id})

        if self.path == "/links":
            a = payload.get("a")
            b = payload.get("b")
            bearer_name = payload.get("bearer", "lora-eu")
            if not (a and b):
                return _json_response(self, 400, {"error": "a,b required"})
            presets = {
                "lora-eu": BearerProfile.lora_sf9_eu,
                "lora-us": BearerProfile.lora_sf7_na,
                "wifi": BearerProfile.wifi_adhoc,
                "sneakernet": BearerProfile.sneakernet,
            }
            if bearer_name not in presets:
                return _json_response(self, 400, {"error": f"unknown bearer {bearer_name}"})
            with _lock:
                _sim.link(a, b, presets[bearer_name]())
            return _json_response(self, 201, {"ok": True})

        if self.path == "/messages":
            src = payload.get("from")
            dst = payload.get("to")
            text = payload.get("text", "")
            delivery = payload.get("delivery", "BEST_EFFORT")
            if not (src and dst):
                return _json_response(self, 400, {"error": "from,to required"})
            try:
                dc = DeliveryClass[delivery]
            except KeyError:
                return _json_response(self, 400, {"error": f"unknown delivery class {delivery}"})
            with _lock:
                frame = _sim.send_text(src, dst, text, delivery=dc)
                _sim.run_until_idle()
            return _json_response(
                self,
                201,
                {
                    "frame_id": frame.frame_id.hex(),
                    "sim_time_ms": _sim.now_ms,
                },
            )

        _json_response(self, 404, {"error": "not found", "path": self.path})


def make_server(host: str = "127.0.0.1", port: int = 8765) -> ThreadingHTTPServer:
    return ThreadingHTTPServer((host, port), _Handler)


def serve(host: str = "127.0.0.1", port: int = 8765) -> None:
    server = make_server(host=host, port=port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


def reset_state() -> None:
    """Used by tests to reset the shared simulator between test cases."""
    global _sim
    with _lock:
        _sim = Simulator(seed=0)
