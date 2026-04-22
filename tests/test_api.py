import json
import threading
import urllib.request

from atlasmesh import api as api_module


def _get_free_port() -> int:
    import socket

    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def _req(method: str, url: str, body: dict | None = None) -> tuple[int, dict]:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={"Content-Type": "application/json"} if data else {},
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.status, json.loads(resp.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode())


def test_http_api_flow():
    api_module.reset_state()
    port = _get_free_port()
    server = api_module.make_server(host="127.0.0.1", port=port)
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    try:
        base = f"http://127.0.0.1:{port}"
        status, body = _req("GET", base + "/healthz")
        assert status == 200 and body == {"ok": True}

        status, body = _req("POST", base + "/nodes", {"name": "alice"})
        assert status == 201 and body["name"] == "alice"
        status, body = _req("POST", base + "/nodes", {"name": "bob"})
        assert status == 201

        status, _ = _req("POST", base + "/links", {"a": "alice", "b": "bob", "bearer": "wifi"})
        assert status == 201

        status, body = _req(
            "POST",
            base + "/messages",
            {"from": "alice", "to": "bob", "text": "hi", "delivery": "BEST_EFFORT"},
        )
        assert status == 201
        assert "frame_id" in body

        status, body = _req("GET", base + "/stats")
        assert status == 200
        assert body["bob"]["delivered"] >= 1
    finally:
        server.shutdown()
        server.server_close()
