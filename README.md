# Fjord

A story-driven journey down the Oregon Trail, built in Godot 4.8. Leave Independence, Missouri in April 1850 with an ox-drawn wagon, and try to reach Oregon City, 2,170 real miles away.

*Fjord is a code name.*

## Play

Download the latest build from **Actions → the newest CI run on `main` → Artifacts**, or open the project in Godot 4.8 and press F5. The Web build has to be served, for example with `python -m http.server`.

| | |
| --- | --- |
| W / S, A / D | Drive and steer, or walk |
| Shift | Change pace (wagon), run (on foot) |
| T | Long haul: cover ground fast while the days go by |
| E | Climb down from or board the wagon |
| F | Gather berries, timber or abandoned supplies |
| Left click | Fire rifle (on foot) |
| R / H / B | Repair the wagon / treat the sick / trade at a fort |
| F5 | Save (landmarks also save) |

## Status

Early prototype, single player. Working: the full trail at 1:1 scale on real terrain, wagon physics, day, night and weather, eight biomes, trading, hunting, gathering, sickness, breakdowns and bandits.

Not started: multiplayer, story, river crossings, sound. See [docs/DESIGN.md](docs/DESIGN.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Route: National Park Service, Oregon National Historic Trail designated alignment. Elevation: U.S. Geological Survey, 3D Elevation Program. Both are in the public domain.
