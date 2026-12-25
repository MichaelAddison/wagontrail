# How the world works

## The problem with 2,170 miles

The trail is 3,492 km long at one Godot unit per metre. Three things follow from that.

**It takes too long to drive.** At a real ox team's 2 mph it is over 1,000 hours. So there are two ways to travel:

| | Speed | Whole trail | For |
| --- | --- | --- | --- |
| Driving | 1.6 to 6 m/s, physical | 160 to 600 hours | Towns, forts, hunting, bandits, anything close up |
| Long haul | up to 120 m/s, carried along the road | about 8 hours | The miles in between |

The map is never shortened. In long haul the calendar follows the odometer at 24 km a day, so a full crossing takes about 145 days, as it did in 1850, and days and nights pass as you ride. Events drop you back to normal driving. The driver must keep holding W: nobody at the reins, no progress. To change the length of the game, change `HAUL_SPEED` in `wagon.gd`.

**It does not fit in memory.** The road is streamed in 200 m chunks, eight ahead and six behind, built on worker threads. Beyond them, four square grids of increasing size (25, 75, 250 and 800 m cells) draw real USGS terrain out to 38 km. That is the skyline.

**It does not fit in a 32-bit float.** Vertices jitter visibly a few kilometres from the origin. So positions are kept as 64-bit trail coordinates, and the scene is moved back to the origin every 1.5 km.

## Rules that keep it working

- A lasting position is `(s, d)`: metres along the trail, metres right of it. Never store a `Vector3` across frames; `World.recentred` will make it wrong.
- World `x, y` values reach millions. Keep them in `float`, which is 64-bit in GDScript. `Vector2` and `Vector3` are 32-bit.
- Everything on the ground gets its height from `Trail.ground()`, so nothing floats.
- Scattering is seeded by chunk number. The same place always looks the same, which multiplayer will rely on.
- `TerrainBuilder` runs on worker threads. It must not touch nodes.

## Where the map comes from

`tools/trail/build_trail.py` takes the National Park Service route, chooses the overland branch by Fort Bridger and the Barlow Road, and samples USGS elevation along it.

Two things are not literal:

- The NPS line measures 2,004 miles, because map digitising straightens small bends. Bends of up to 270 m are added to restore the 2,170 miles travelled.
- The road is cut and filled so no grade is over 8%. It eases back into the true terrain between 22 and 260 m to each side.

The walkable strip is 30 m either side.

## The look

Firewatch is the reference: flat colours, strong silhouettes, layers of haze. Models have no textures. The haze takes the colour of the sky at the horizon, so each ridge fades further into it. Colours for each sun height are in `KEYS` in `daylight.gd`; each biome's are in `biomes.gd`. The sun follows its real path for the date at 42° N.

Desktop uses Forward+ with volumetric fog and ambient occlusion. Web uses the Compatibility renderer, without either.

## Not built yet

- **Multiplayer, up to 4.** `game.gd` holds all journey state behind functions with no scene references, and the land is deterministic, so a host can own `Game` and the wagon while clients send input. Players must be synced as `(s, d)`, since each peer has its own scene origin.
- **Story.** `Game.halted` and the landmark check in `main.gd` are the places to hook scenes in.
- **Rivers and crossings.** The terrain has the valleys but no water.
- **Sound and music.**
- **Balance.** The numbers in `game.gd` are first guesses.
