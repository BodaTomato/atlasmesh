# Enclosures

## Personal node

The T-Beam ships with a serviceable plastic case. For humid or
dusty environments, swap to a 3D-printed PETG case with:

- An opening for the SMA connector (with a rubber gasket).
- A clear window for the OLED screen.
- A press-to-talk / panic button on the side.

STL files are in `docs/hardware/stl/personal/`.

## Relay (outdoor)

Use a commercial IP65 or IP67 polycarbonate junction box. Do not
DIY an outdoor enclosure unless you are prepared to re-do it every
rainy season. Recommended brands: Hammond, Gewiss, Palazzoli.

Drill two holes with rubber grommets for:

- The antenna pigtail (SMA through-bulkhead).
- The solar panel and battery cables.

Add a few grams of silica gel inside. Tape the vents. Check
annually.

## Gateway

A fanless ABS case with large passive heatsinks is ideal for a Pi
gateway. Active fans accumulate dust and fail. For high-dust
environments (desert, post-disaster) use an IP54 case with a small
convection vent protected by a filter.
