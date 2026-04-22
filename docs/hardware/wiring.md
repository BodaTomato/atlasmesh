# Wiring

Only the most common reference builds are documented here. For every
other board, consult the manufacturer's datasheet and the schematics
in `docs/hardware/schematics/`.

## Pi 5 gateway with RAK2287 (USB)

Simplest possible build; no soldering.

```
+--------------+     USB-C PD    +---------------+
| 5V/3A supply +---------------->+  Raspberry Pi |
+--------------+                 |      5        |
                                 |               |
                                 | USB-A  <------+--- RAK2287
                                 |               |    (SX1302)
                                 | GPIO  --------+--- (optional) button/LED
                                 |               |
                                 | HDMI          |
                                 +-------+-------+
                                         |
                                         v
                                   (first-boot only)
```

RAK2287's antenna connector is u.FL; use a u.FL → N-type pigtail and
keep it short.

## T-Beam personal node

The T-Beam arrives fully assembled. All you need to do:

1. Unscrew the enclosure.
2. Insert a protected 18650 cell, correct polarity.
3. Screw an antenna onto the u.FL → SMA pigtail.
4. Re-close the enclosure.
5. Flash firmware (`docs/hardware/firmware-flashing.md`).

## Solar relay (off-grid)

```
                 +-------+
  +------------->+ Solar |
  |   wire       | panel |
  |              +---+---+
  |                  |
  |                  v
  |         +--------+--------+
  |         |  MPPT charge    |
  |         |  controller     |
  |         +---+---------+---+
  |             |         |
  |             v         v
  |         +---+-----+ +-+-------+
  |         | 18650   | | 5V buck |
  |         | battery | | regulator
  |         +---+-----+ +-+-------+
  |             |         |
  +-------------+         v
                    +-----+-----+
                    |  T-Beam /  |
                    |  Heltec   |
                    +-----+------+
                          |
                          v (u.FL)
                    +-----+-----+
                    |   Antenna  |
                    +-----------+
```

Ground the MPPT chassis, the battery negative, and the antenna mast
to a common point. Use a gas-discharge tube on the coax right before
it enters the enclosure.
