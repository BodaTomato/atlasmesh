# Bearer abstraction

A **bearer** is anything that can move an AtlasMesh frame from one
node to another. AtlasMesh is bearer-agnostic on purpose: the same
frame can be delivered by a LoRa radio, a Wi-Fi link, a BLE
connection, or a USB stick carried by a volunteer.

## Interface

```python
class BearerProfile:
    name: str
    max_payload: int
    throughput_bps: float
    base_latency_ms: float
    loss_rate: float        # 0..1
    duty_cycle: float       # 0..1
```

A bearer driver implements two operations:

- `deliver(frame, neighbour) -> bool` — try to transmit, report
  whether it made it onto the wire.
- `receive() -> Iterator[Frame]` — yield frames as they arrive.

Only the driver knows how to speak to its hardware; everything above
sees the same typed stream.

## Built-in profiles

| Profile        | Typical use                                  |
| -------------- | -------------------------------------------- |
| `lora-sf9-eu868` | EU LoRa, 1 % duty cycle, ≤ 200 B payloads |
| `lora-sf7-us915` | US LoRa, no duty cycle limit, faster      |
| `wifi-adhoc`   | Wi-Fi IBSS / ad-hoc on the same SSID         |
| `sneakernet`   | Human carrying a Pi/USB stick                |

Each profile is a sensible baseline, not a lock-in; pass a custom
`BearerProfile(...)` when you need different numbers.

## Duty cycle

In many regions (notably EU868) regulation caps the fraction of time a
transmitter may occupy the channel. The bearer profile carries a
`duty_cycle` (0..1) that the scheduler honours: if a node has spent
more than its budget in the current rolling window, it queues the
frame rather than transmit it. In the simulator this is approximated;
on real hardware it is enforced strictly.

## Loss model

Loss is modelled as an independent Bernoulli event per hop. This is
coarse (real radios have bursty losses correlated with distance and
orientation) but tractable and surprisingly predictive. The simulator
is a teaching tool, not a packet-level radio planner.
