class_name Biomes
## Look and contents of each stretch of trail.
##
## scatter: things per 200 m of road, inside the walkable strip.
## woods:   chance of a tree in each 25 m square of the land beyond it.

const ALL := {
	"tallgrass_prairie": {
		"name": "Tallgrass Prairie", "a": "a8a04a", "b": "c9a851", "rock": "9a7b5c",
		"scatter": {"grass": 1500, "oak": 4, "sagebrush": 0, "rock": 2, "berry_bush": 3, "log": 2},
		"woods": {"oak": 0.05, "cottonwood": 0.02}, "animals": {"pronghorn": 0.5, "bison": 0.1}},
	"platte_valley": {
		"name": "Platte River Valley", "a": "b8a758", "b": "d2b868", "rock": "a98a66",
		"scatter": {"grass": 1200, "cottonwood": 2, "sagebrush": 6, "rock": 2, "berry_bush": 2, "log": 1},
		"woods": {"cottonwood": 0.02}, "animals": {"bison": 0.8, "pronghorn": 0.4}},
	"high_plains": {
		"name": "High Plains", "a": "c4a55e", "b": "d9b877", "rock": "c08a5e",
		"scatter": {"grass": 850, "sagebrush": 24, "rock": 8, "boulder": 1, "berry_bush": 1, "log": 1},
		"woods": {"pine": 0.006}, "animals": {"bison": 0.6, "pronghorn": 0.6}},
	"sagebrush_steppe": {
		"name": "Sagebrush Steppe", "a": "b59a68", "b": "a3a077", "rock": "a5705a",
		"scatter": {"grass": 420, "sagebrush": 80, "rock": 12, "boulder": 3, "berry_bush": 1, "log": 1},
		"woods": {"pine": 0.012, "sagebrush": 0.25}, "animals": {"pronghorn": 0.8, "bison": 0.25}},
	"snake_river_plain": {
		"name": "Snake River Plain", "a": "b08d62", "b": "98906a", "rock": "6b4f4d",
		"scatter": {"grass": 320, "sagebrush": 70, "rock": 22, "boulder": 5, "berry_bush": 1, "log": 1},
		"woods": {"sagebrush": 0.3}, "animals": {"pronghorn": 0.6}},
	"blue_mountains": {
		"name": "Blue Mountains", "a": "7f8a4c", "b": "a39a58", "rock": "7d6660",
		"scatter": {"grass": 700, "pine": 12, "fir": 4, "rock": 8, "boulder": 2, "berry_bush": 4, "log": 4},
		"woods": {"pine": 0.38, "fir": 0.16}, "animals": {"pronghorn": 0.5}},
	"columbia_plateau": {
		"name": "Columbia Plateau", "a": "c9aa62", "b": "b39a5c", "rock": "6f5550",
		"scatter": {"grass": 900, "sagebrush": 30, "rock": 14, "boulder": 3, "berry_bush": 1, "log": 1},
		"woods": {"sagebrush": 0.12}, "animals": {"pronghorn": 0.5}},
	"cascade_forest": {
		"name": "Cascade Forest", "a": "55703f", "b": "7a8a48", "rock": "6c625f",
		"scatter": {"grass": 600, "fir": 18, "pine": 4, "rock": 8, "boulder": 3, "berry_bush": 6, "log": 6},
		"woods": {"fir": 0.6, "pine": 0.12}, "animals": {"pronghorn": 0.4}},
}


## A biome colour at station s, linear, blended across borders.
static func color(s: float, key: String) -> Color:
	var mix := Trail.biome_blend(s)
	return Color(ALL[mix[0]][key]).lerp(Color(ALL[mix[1]][key]), mix[2]).srgb_to_linear()


static func at(s: float) -> Dictionary:
	return ALL[Trail.biome_id(s)]
