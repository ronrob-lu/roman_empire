# Roman Empire — Luanti / Minetest Mod

**Author:** ronrob-lu  
**Version:** 1.0  
**Year:** 2026  
**Licence:** MIT (see `licence.md`)

---

## Description

`roman_empire` procedurally generates Roman-style buildings and ancient ruins
during world generation. It works similarly to `basic_houses` but places
grand Roman architecture using exclusively blocks from the **ephesus** mod.

No new nodes are introduced.

---

## Features

- **Roman Temples** — Rectangular buildings with full colonnaded porticos
  (`ephesus:marble_column` + `ephesus:hat_column`) on the facade.
- **Roman Villas** — Multi-room structures with marble floors, decorated
  doorways and courtyard columns.
- **Roman Porticos** — Long open colonnaded halls with a marble roof.
- **Standalone Column Groups** — Single or grouped columns topped with capitals (`ephesus:hat_column` / `ephesus:medium_column_top`) standing alone or on pedestals.
- **Ruins Mode (default: ON)** — Randomly erodes the upper height of generated structures to look like ancient Roman ruins. Includes strict gravity/support checks so no floating or hanging blocks remain suspended in mid-air. Can be easily turned off to spawn full, intact buildings.
- **Configurable Logging (default: ON)** — Log mapgen generation and spawning to `debug.txt` and server console. Can be toggled on/off via setting or chat command.

---

## Dependencies

| Mod | Status |
|-----|--------|
| `ephesus` | **Required** |
| `default` | Optional (for sounds / stone defaults fallback) |
| `doors` | Optional (adds wooden doors to villa entrances) |

---

## Blocks used from ephesus

### Full blocks
- `ephesus:marble`
- `ephesus:polished_marble`
- `ephesus:grey_marble`
- `ephesus:tiles`
- `ephesus:blue_mosaic`
- `ephesus:red_mosaic`
- `ephesus:cypress_planks`

### Architectural elements
- `ephesus:marble_column`   — tall load-bearing column
- `ephesus:hat_column`      — column capital / top for large column
- `ephesus:hat_medium`      — medium-height column
- `ephesus:medium_column_top` — capital for medium column
- `ephesus:hat_angle`       — corner entablature piece
- `ephesus:hat`             — straight entablature piece
- `ephesus:pedestal`        — decorative base / statue pedestal
- `ephesus:braces`          — decorative brace panel

---

## In-Game Chat Commands

- `/roman_spawn [temple|villa|portico|column]` — Spawn a structure in front of you.
- `/roman_column` — Quickly spawn a standalone column cluster.
- `/roman_ruins [on|off]` — Toggle ruins mode (eroded vs intact buildings).
- `/roman_logging [on|off]` — Toggle debug logging in console / debug.txt.
- `/roman_status` — Show generation statistics and current mod settings.

---

## Configuration (`minetest.conf` / `settingtypes.txt`)

```ini
# Enable ruins mode (default: true). Set to false for intact buildings.
roman_empire_enable_ruins = true

# Enable logging in debug.txt and console (default: true).
roman_empire_enable_logging = true

# Average structures wanted per mapchunk (default: 1.0)
roman_empire_buildings_wanted_per_mapchunk = 1.0

# Max Roman structures generated per mapchunk (default: 10)
roman_empire_max_per_mapchunk = 10

# Extra spawning chance in percent (default: 5)
roman_empire_additional_chance = 5

# 1 in N chance that a structure is a standalone column group (default: 3)
roman_empire_standalone_column_chance = 3
```

---

## Installation

1. Copy the `roman_empire` folder into your Minetest/Luanti `mods/` directory.
2. Make sure `ephesus` is also installed and enabled.
3. Enable the mod in the game's mod settings.
4. Explore new areas in your world or use `/roman_spawn`!

---

## Credits

Inspired by **basic_houses** by Sokomine.  
All architectural blocks provided by the **ephesus** mod by Clemstriangular.
