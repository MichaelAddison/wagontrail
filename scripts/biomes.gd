class_name Biomes
## Look and contents of each stretch of trail.
##
## scatter: things per 200 m of road, within 53 m of it, and thinner beyond.
## woods:   chance of a tree in each 25 m square of the land further out.
## animals: chance of meeting each kind, per 200 m.
## forage:  plants and firewood to gather, per 200 m, across the whole strip.
## flowers: how many bloom in a 40 m patch that has them.
## sites:   how likely each kind of place is (see sites.gd).

const ALL := {
	"tallgrass_prairie": {
		"name": "Tallgrass Prairie", "a": "a8a04a", "b": "c9a851", "rock": "9a7b5c",
		"scatter": {"grass": 1500, "oak": 4, "sagebrush": 0, "rock": 2, "berry_bush": 3, "log": 2},
		"woods": {"oak": 0.05, "cottonwood": 0.02}, "animals": {"deer": 0.5, "pronghorn": 0.3, "bison": 0.15, "rabbit": 0.7, "grouse": 0.8},
		"forage": {"yarrow": 3, "wild_onion": 3, "firewood": 4}, "flowers": {"flower_red": 34, "flower_gold": 46, "flower_blue": 26},
		"sites": {"wreck": 3, "grave": 3, "camp": 3, "cabin": 2, "spring": 3, "skull": 1, "overlook": 2, "bee_tree": 3, "trapper": 1}},
	"platte_valley": {
		"name": "Platte River Valley", "a": "b8a758", "b": "d2b868", "rock": "a98a66",
		"scatter": {"grass": 1200, "cottonwood": 2, "sagebrush": 6, "rock": 2, "berry_bush": 2, "log": 1},
		"woods": {"cottonwood": 0.02}, "animals": {"bison": 0.8, "pronghorn": 0.4, "rabbit": 0.6, "grouse": 0.6},
		"forage": {"yarrow": 2, "wild_onion": 3, "firewood": 3}, "flowers": {"flower_gold": 50, "flower_blue": 30, "flower_white": 20},
		"sites": {"wreck": 3, "grave": 3, "camp": 3, "spring": 2, "skull": 3, "overlook": 2, "bee_tree": 1, "trapper": 1}},
	"high_plains": {
		"name": "High Plains", "a": "c4a55e", "b": "d9b877", "rock": "c08a5e",
		"scatter": {"grass": 850, "sagebrush": 24, "rock": 8, "boulder": 1, "berry_bush": 1, "log": 1},
		"woods": {"pine": 0.006}, "animals": {"bison": 0.6, "pronghorn": 0.6, "rabbit": 0.7, "grouse": 0.4},
		"forage": {"yarrow": 2, "wild_onion": 1, "prickly_pear": 3, "firewood": 2}, "flowers": {"flower_gold": 30, "flower_red": 18},
		"sites": {"wreck": 3, "grave": 3, "camp": 2, "spring": 1, "skull": 3, "overlook": 3, "register_rock": 3, "trapper": 1}},
	"sagebrush_steppe": {
		"name": "Sagebrush Steppe", "a": "b59a68", "b": "a3a077", "rock": "a5705a",
		"scatter": {"grass": 420, "sagebrush": 80, "rock": 12, "boulder": 3, "berry_bush": 1, "log": 1},
		"woods": {"pine": 0.012, "sagebrush": 0.25}, "animals": {"pronghorn": 0.8, "bison": 0.25, "rabbit": 0.8, "grouse": 0.6, "elk": 0.2},
		"forage": {"yarrow": 2, "prickly_pear": 3, "firewood": 2}, "flowers": {"flower_gold": 16, "flower_white": 14},
		"sites": {"wreck": 3, "grave": 3, "camp": 2, "spring": 1, "skull": 3, "overlook": 3, "register_rock": 3, "cabin": 1, "trapper": 2}},
	"snake_river_plain": {
		"name": "Snake River Plain", "a": "b08d62", "b": "98906a", "rock": "6b4f4d",
		"scatter": {"grass": 320, "sagebrush": 70, "rock": 22, "boulder": 5, "berry_bush": 1, "log": 1},
		"woods": {"sagebrush": 0.3}, "animals": {"pronghorn": 0.6, "rabbit": 0.8, "grouse": 0.5, "deer": 0.2},
		"forage": {"yarrow": 2, "prickly_pear": 3, "firewood": 2}, "flowers": {"flower_white": 16, "flower_red": 12},
		"sites": {"wreck": 4, "grave": 3, "camp": 2, "spring": 2, "skull": 2, "overlook": 2, "register_rock": 2, "trapper": 2}},
	"blue_mountains": {
		"name": "Blue Mountains", "a": "7f8a4c", "b": "a39a58", "rock": "7d6660",
		"scatter": {"grass": 700, "pine": 12, "fir": 4, "rock": 8, "boulder": 2, "berry_bush": 4, "log": 4},
		"woods": {"pine": 0.38, "fir": 0.16}, "animals": {"elk": 0.6, "deer": 0.6, "bear": 0.3, "rabbit": 0.4, "grouse": 0.6},
		"forage": {"yarrow": 2, "mushroom": 5, "firewood": 7}, "flowers": {"flower_blue": 40, "flower_red": 22},
		"sites": {"wreck": 2, "grave": 2, "camp": 2, "cabin": 3, "spring": 3, "overlook": 3, "bee_tree": 2, "trapper": 3}},
	"columbia_plateau": {
		"name": "Columbia Plateau", "a": "c9aa62", "b": "b39a5c", "rock": "6f5550",
		"scatter": {"grass": 900, "sagebrush": 30, "rock": 14, "boulder": 3, "berry_bush": 1, "log": 1},
		"woods": {"sagebrush": 0.12}, "animals": {"pronghorn": 0.4, "deer": 0.4, "rabbit": 0.7, "grouse": 0.7},
		"forage": {"yarrow": 3, "wild_onion": 2, "prickly_pear": 1, "firewood": 2}, "flowers": {"flower_gold": 40, "flower_blue": 24},
		"sites": {"wreck": 3, "grave": 3, "camp": 3, "spring": 2, "skull": 2, "overlook": 3, "register_rock": 1, "cabin": 1, "trapper": 1}},
	"cascade_forest": {
		"name": "Cascade Forest", "a": "55703f", "b": "7a8a48", "rock": "6c625f",
		"scatter": {"grass": 600, "fir": 18, "pine": 4, "rock": 8, "boulder": 3, "berry_bush": 6, "log": 6},
		"woods": {"fir": 0.6, "pine": 0.12}, "animals": {"deer": 0.6, "elk": 0.4, "bear": 0.35, "rabbit": 0.4, "grouse": 0.5},
		"forage": {"yarrow": 2, "mushroom": 8, "firewood": 8}, "flowers": {"flower_white": 34, "flower_blue": 24},
		"sites": {"wreck": 3, "grave": 2, "camp": 3, "cabin": 3, "spring": 3, "overlook": 2, "bee_tree": 3, "trapper": 2}},
}


## A biome colour at station s, linear, blended across borders.
static func color(s: float, key: String) -> Color:
	var mix := Trail.biome_blend(s)
	return Color(ALL[mix[0]][key]).lerp(Color(ALL[mix[1]][key]), mix[2]).srgb_to_linear()


static func at(s: float) -> Dictionary:
	return ALL[Trail.biome_id(s)]
