# Relay node

A relay node is an outdoor, unattended radio whose job is to extend
the mesh beyond line-of-sight limits. It is almost always mounted on
a rooftop, a tree, or a vehicle.

## Reference build

- **Radio**: Heltec LoRa 32 v3 or LILYGO T-Beam in an IP65 enclosure.
- **Power**: 6 W solar panel + 2× 18650 with MPPT charge controller.
- **Antenna**: 5–6 dBi omni, mounted vertically, with an N-type
  pigtail. Use low-loss coax (LMR-200 or better) if the antenna is
  more than 30 cm from the radio.
- **Mounting**: stainless pipe clamps on a roof, tree, or mast.
- **Lightning protection**: inline gas-discharge tube with a solid
  ground path. **Do not skip this** if the mast is in any exposed
  position.

## Placement rules of thumb

- Height matters more than gain. Ten extra metres of mast is worth
  more than 3 dB of antenna gain.
- Get the antenna above the surrounding roofline.
- Keep the radio and battery *below* the antenna, shaded, ventilated.
- Do not stack relays within 20 m of each other unless you've
  carefully thought about desense; co-located radios will deafen
  each other.

## Configuration

A relay runs the same Python agent as other nodes, with policy tweaks:

```yaml
role: relay
max_relay_ttl: 16
allowed_classes: [BEST_EFFORT, RELIABLE, BULK, EMERGENCY]
rate_limit_per_minute: 120
```

Relays SHOULD NOT originate traffic (other than beacons and health
reports to the gateway).

## Solar sizing

| Panel | Battery | Winter days (lat 50°N) | Summer days (lat 50°N) |
| ----- | ------- | ---------------------- | ---------------------- |
| 6 W   | 2×18650 | 2–3                    | 5+                     |
| 10 W  | 4×18650 | 5–7                    | 10+                    |
| 20 W  | 4× LiFePO4 18Ah | 14+            | permanent              |

If you are at high latitudes or expect long overcast periods,
oversize the battery rather than the panel.
