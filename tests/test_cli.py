import json
from pathlib import Path

from click.testing import CliRunner

from atlasmesh.cli import cli


def test_cli_version():
    runner = CliRunner()
    result = runner.invoke(cli, ["--version"])
    assert result.exit_code == 0
    assert "atlasmesh" in result.output


def test_cli_identity_new_and_show(tmp_path: Path):
    runner = CliRunner()
    path = tmp_path / "id.json"
    result = runner.invoke(cli, ["identity", "new", "--out", str(path)])
    assert result.exit_code == 0
    nid = result.output.strip()
    assert nid.startswith("am1-")

    result = runner.invoke(cli, ["identity", "show", str(path)])
    assert result.exit_code == 0
    info = json.loads(result.output)
    assert info["node_id"] == nid
    assert info["has_private"] is True


def test_cli_sim_demo_runs():
    runner = CliRunner()
    result = runner.invoke(cli, ["sim", "demo", "--nodes", "3", "--messages", "2", "--seed", "1"])
    assert result.exit_code == 0, result.output
    assert "sim time" in result.output


def test_cli_frame_roundtrip():
    runner = CliRunner()
    result = runner.invoke(cli, ["frame", "roundtrip", "--text", "hola"])
    assert result.exit_code == 0
    info = json.loads(result.output)
    assert info["payload"] == "hola"
    assert info["signature_valid"] is True


def test_cli_sim_run_with_scenario(tmp_path: Path):
    scenario = tmp_path / "scenario.yaml"
    scenario.write_text(
        """
seed: 1
nodes:
  - {name: a}
  - {name: b}
  - {name: c}
links:
  - {a: a, b: b, bearer: wifi}
  - {a: b, b: c, bearer: wifi}
messages:
  - {from: a, to: c, text: "from scenario", delivery: RELIABLE}
        """
    )
    runner = CliRunner()
    result = runner.invoke(cli, ["sim", "run", str(scenario), "--seconds", "2"])
    assert result.exit_code == 0, result.output
    payload = json.loads(result.output)
    assert "topology" in payload
    assert "stats" in payload
