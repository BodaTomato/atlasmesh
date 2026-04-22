# Troubleshooting

## `atlasmesh: command not found`

The entry point wasn't installed. Either:

- Re-activate your virtualenv: `source .venv/bin/activate`.
- Run the CLI as a module: `python -m atlasmesh.cli --help`.
- Re-install: `pip install -e ".[dev]"`.

## `ModuleNotFoundError: cryptography`

```bash
pip install cryptography
```

The frame layer, identity module, and CLI all depend on it.

## `pytest` fails with an `sqlite3` import error

On very minimal Linux distros the stdlib `sqlite3` may not be
present. Install the system package:

```bash
sudo apt-get install python3-sqlite   # Debian/Ubuntu
sudo dnf install python3-sqlite       # Fedora
```

## "Simulator shows 0 delivered messages"

Check the event trace:

```bash
atlasmesh sim demo --nodes 4 --messages 1 --json-events | grep loss
```

With the default `lora-eu` preset and a small seed, the loss model
will drop some frames by design. For lossless debugging:

```bash
atlasmesh sim demo --bearer wifi
```

## "Port 8765 already in use"

```bash
atlasmesh serve --port 0     # pick any free port
```

## "Node ids look random and I can't remember them"

That's expected. Use short names in the CLI / API (`alice`,
`relay-roof`); the node-id is for authentication, not for humans to
memorise. Pin your friends with a local alias file (roadmap).

## "Signatures always fail"

Make sure the frame you are verifying was produced by the node whose
public key you are checking. Identity rotation changes the node id,
so a frame signed by the old key will not verify against the new
id. This is intentional — see
[`specs/identity.md`](specs/identity.md).
