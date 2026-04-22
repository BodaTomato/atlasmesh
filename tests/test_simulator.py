from atlasmesh.bearer import BearerProfile
from atlasmesh.frame import DeliveryClass
from atlasmesh.simulator import Simulator


def _lossless_lora():
    p = BearerProfile.lora_sf7_na()
    return BearerProfile(
        name=p.name,
        max_payload=p.max_payload,
        throughput_bps=p.throughput_bps,
        base_latency_ms=p.base_latency_ms,
        loss_rate=0.0,
        duty_cycle=p.duty_cycle,
    )


def test_two_node_delivery():
    sim = Simulator(seed=1)
    a = sim.add_node("alice")
    b = sim.add_node("bob")
    sim.link("alice", "bob", _lossless_lora())

    sim.send_text("alice", "bob", "hello", delivery=DeliveryClass.BEST_EFFORT)
    sim.run_until_idle()

    assert len(b.inbox) == 1
    assert b.inbox[0].payload.decode() == "hello"
    assert b.stats.delivered == 1
    assert a.stats.originated == 1


def test_three_hop_relay():
    sim = Simulator(seed=2)
    sim.add_node("a")
    sim.add_node("b")
    sim.add_node("c")
    profile = _lossless_lora()
    sim.link("a", "b", profile)
    sim.link("b", "c", profile)

    sim.send_text("a", "c", "relay me", delivery=DeliveryClass.RELIABLE)
    sim.run_until_idle()

    c = sim.nodes_by_name["c"]
    assert len(c.inbox) == 1
    assert c.inbox[0].payload.decode() == "relay me"
    # b should have forwarded (not delivered since dst is c)
    b = sim.nodes_by_name["b"]
    assert b.stats.forwarded >= 1


def test_partition_blocks_delivery():
    sim = Simulator(seed=3)
    sim.add_node("a")
    sim.add_node("b")
    sim.link("a", "b", _lossless_lora())
    sim.partition("a", "b")

    sim.send_text("a", "b", "lost", delivery=DeliveryClass.BEST_EFFORT)
    sim.run_until_idle()

    b = sim.nodes_by_name["b"]
    assert len(b.inbox) == 0


def test_trace_records_events():
    sim = Simulator(seed=4)
    sim.add_node("a")
    sim.add_node("b")
    sim.link("a", "b", _lossless_lora())
    sim.send_text("a", "b", "hi")
    sim.run_until_idle()
    kinds = {ev["type"] for ev in sim.trace()}
    assert "node.add" in kinds
    assert "link.add" in kinds
    assert "send" in kinds
    assert "recv" in kinds
