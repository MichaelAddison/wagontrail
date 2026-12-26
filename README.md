# Fjord

A story-driven journey down the Oregon Trail, built in Godot 4.8. Leave Independence, Missouri in April 1850 with an ox-drawn wagon, and try to reach Oregon City, 2,170 real miles away.

*Fjord is a code name.*

## Play

Download the latest build from **Actions → the newest CI run on `main` → Artifacts**, or open the project in Godot 4.8 and press F5. The Web build has to be served, for example with `python -m http.server`.

| | |
| --- | --- |
| A / D or Left / Right | Guide the oxen. They walk on by themselves |
| Shift | Change pace (wagon), run (on foot) |
| Space | Stop or go (wagon), jump (on foot) |
| S | Back the wagon up |
| T | Long haul: cover ground fast while the days go by. T again to slow down |
| E | Climb down from or board the wagon |
| W / A / S / D | Walk (on foot) |
| F | Gather, search, read, talk, trade, fish |
| C | Crouch. Animals notice you much later |
| Right click / Left click | Aim / fire rifle (on foot) |
| G | Make camp. Needs 2 armfuls of firewood |
| Q | Lantern (on foot) |
| J | Journal |
| R / H / B | Repair the wagon / treat the sick / trade at a fort |
| F5 | Save (landmarks also save) |

When run from Godot, two more keys help with testing. They do nothing in exported builds.

| Key | Action |
| --- | --- |
| F2 | Jump 50 miles ahead. No time passes |
| F3 | Drive at 500 mph. F3 again to slow down. Days pass and things still happen, as in long haul |

## Status

Early prototype, single player. Working: the full trail at 1:1 scale on real terrain, wagon physics, day, night and weather, eight biomes, trading, sickness, breakdowns and bandits. On foot: about 3,250 places to find across ten kinds, foraging, hunting, fishing, camping and crafting, wolves and bears, a dog, and a twelve-page diary to follow west.

Not started: multiplayer, the main story, river crossings, sound. See [docs/DESIGN.md](docs/DESIGN.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Route: National Park Service, Oregon National Historic Trail designated alignment. Elevation: U.S. Geological Survey, 3D Elevation Program. Both are in the public domain.
