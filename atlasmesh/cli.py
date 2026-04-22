"""AtlasMesh command-line interface.

Implemented with ``click`` so that we stay on a well-known dependency.
The CLI is the primary onboarding path for new contributors and NGO
field staff: everything you can do should also be visible here.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import click
import yaml

from . import __version__
from .bearer import BearerProfile
from .frame import DeliveryClass, Frame
from .identity import Identity, load_identity, save_identity
from .simulator import Simulator

_BEARER_PRESETS = {
    "lora-eu": BearerProfile.lora_sf9_eu,
    "lora-us": BearerProfile.lora_sf7_na,
    "wifi": BearerProfile.wifi_adhoc,
    "sneakernet": BearerProfile.sneakernet,
}


@click.group(help="AtlasMesh: off-grid-first, multi-bearer communications fabric.")
@click.version_option(__version__, prog_name="atlasmesh")
def cli() -> None:
    pass


# --- identity ---------------------------------------------------------------


@cli.group(help="Manage node identities.")
def identity() -> None:
    pass


@identity.command("new")
@click.option("--out", "out_path", type=click.Path(dir_okay=False, path_type=Path), required=True)
def identity_new(out_path: Path) -> None:
    """Generate a new identity and write it to OUT."""
    ident = Identity.generate()
    save_identity(out_path, ident)
    click.echo(ident.node_id)


@identity.command("show")
@click.argument("path", type=click.Path(exists=True, dir_okay=False, path_type=Path))
def identity_show(path: Path) -> None:
    """Print node id and public key of the identity at PATH."""
    ident = load_identity(path)
    click.echo(
        json.dumps(
            {
                "node_id": ident.node_id,
                "public_key_hex": ident.public_key.hex(),
                "has_private": ident.has_private(),
            },
            indent=2,
        )
    )


# --- simulator --------------------------------------------------------------


@cli.group(help="Run virtual AtlasMesh networks without hardware.")
def sim() -> None:
    pass


@sim.command("demo")
@click.option("--nodes", "num_nodes", default=4, show_default=True, type=int)
@click.option("--bearer", "bearer_name", default="lora-eu", type=click.Choice(list(_BEARER_PRESETS)))
@click.option("--messages", default=3, show_default=True, type=int)
@click.option("--seed", default=0, show_default=True, type=int)
@click.option("--json-events", is_flag=True, help="Emit each event as JSONL on stdout.")
def sim_demo(num_nodes: int, bearer_name: str, messages: int, seed: int, json_events: bool) -> None:
    """Run a built-in demo: create a line of nodes, send a few messages, report."""
    sink = (lambda ev: click.echo(json.dumps(ev))) if json_events else (lambda ev: None)
    sim = Simulator(seed=seed, event_sink=sink)
    profile_factory = _BEARER_PRESETS[bearer_name]
    profile = profile_factory()

    names = [f"node{i}" for i in range(num_nodes)]
    for name in names:
        sim.add_node(name)
    for a, b in zip(names, names[1:], strict=False):
        sim.link(a, b, profile)

    src_name = names[0]
    dst_name = names[-1]
    for i in range(messages):
        sim.send_text(src_name, dst_name, f"hello #{i}", delivery=DeliveryClass.RELIABLE)
    sim.run_until_idle()

    if not json_events:
        click.echo(f"nodes:     {num_nodes}")
        click.echo(f"bearer:    {profile.name}")
        click.echo(f"messages:  {messages} sent from {src_name} -> {dst_name}")
        click.echo(f"sim time:  {sim.now_ms / 1000:.2f}s")
        stats = sim.stats()
        for name, s in stats.items():
            click.echo(f"  {name}: {s}")
        dst_node = sim.nodes_by_name[dst_name]
        click.echo(f"delivered to {dst_name}: {len(dst_node.inbox)}")
        for f in dst_node.inbox:
            click.echo(f"  {f.src} -> {f.dst}: {f.payload.decode('utf-8', 'replace')}")


@sim.command("run")
@click.argument("config", type=click.Path(exists=True, dir_okay=False, path_type=Path))
@click.option("--seconds", default=30, type=float, show_default=True)
@click.option("--json-events", is_flag=True)
def sim_run(config: Path, seconds: float, json_events: bool) -> None:
    """Run a simulation from a YAML scenario file."""
    scenario = yaml.safe_load(config.read_text())
    sink = (lambda ev: click.echo(json.dumps(ev))) if json_events else (lambda ev: None)
    sim = Simulator(seed=int(scenario.get("seed", 0)), event_sink=sink)

    for n in scenario.get("nodes", []):
        sim.add_node(n["name"])

    for lk in scenario.get("links", []):
        bearer_name = lk.get("bearer", "lora-eu")
        profile = _BEARER_PRESETS[bearer_name]()
        sim.link(lk["a"], lk["b"], profile, bidirectional=lk.get("bidirectional", True))

    for msg in scenario.get("messages", []):
        sim.send_text(
            msg["from"],
            msg["to"],
            msg.get("text", ""),
            delivery=DeliveryClass[msg.get("delivery", "BEST_EFFORT")],
        )

    sim.run_for(seconds=seconds)

    if not json_events:
        click.echo(json.dumps({"topology": sim.topology(), "stats": sim.stats()}, indent=2))


@sim.command("topology")
@click.argument("config", type=click.Path(exists=True, dir_okay=False, path_type=Path))
def sim_topology(config: Path) -> None:
    """Render the topology from a scenario file as ASCII."""
    scenario = yaml.safe_load(config.read_text())
    nodes = [n["name"] for n in scenario.get("nodes", [])]
    links = scenario.get("links", [])
    click.echo("nodes: " + ", ".join(nodes))
    for lk in links:
        click.echo(f"  {lk['a']} <--[{lk.get('bearer','lora-eu')}]--> {lk['b']}")


# --- frame debug ------------------------------------------------------------


@cli.group(help="Frame inspection utilities.")
def frame() -> None:
    pass


@frame.command("roundtrip")
@click.option("--text", default="hello", show_default=True)
def frame_roundtrip(text: str) -> None:
    """Build a frame from TEXT, encode, decode, and print a summary."""
    ident = Identity.generate()
    from .node import Node

    n = Node(identity=ident)
    f = n.build_frame("am1-fakebroadcastfakefakefake", text.encode(), sign=True)
    enc = f.encode()
    dec = Frame.decode(enc)
    click.echo(
        json.dumps(
            {
                "size": len(enc),
                "id": dec.frame_id.hex(),
                "src": dec.src,
                "dst": dec.dst,
                "delivery": int(dec.delivery),
                "ttl": dec.ttl,
                "payload": dec.payload.decode("utf-8", errors="replace"),
                "signature_valid": dec.verify_signature(ident),
            },
            indent=2,
        )
    )


# --- api --------------------------------------------------------------------


@cli.command("serve", help="Run the local control-plane HTTP API on PORT.")
@click.option("--host", default="127.0.0.1", show_default=True)
@click.option("--port", default=8765, show_default=True, type=int)
def serve(host: str, port: int) -> None:
    from .api import serve as serve_api

    click.echo(f"AtlasMesh control plane on http://{host}:{port}")
    serve_api(host=host, port=port)


def main(argv: list[str] | None = None) -> int:
    try:
        cli.main(args=argv, standalone_mode=False)
        return 0
    except click.ClickException as exc:
        exc.show()
        return exc.exit_code
    except click.exceptions.Abort:
        click.echo("aborted", err=True)
        return 130


if __name__ == "__main__":
    sys.exit(main())
