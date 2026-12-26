class_name Sites
## Where the places worth walking to are. Pure functions of the route, safe on
## worker threads: the same place is always there, for every player.
##
## At most one place stands in each 800 m of trail. Some are "beacons", marked
## by smoke or circling hawks, which the party can spot from a moving wagon.

const GROUP := 800.0
## One group in this many always has a beacon: about 100 seconds of long haul.
const BEACON_EVERY := 15
## pad: radius of level ground. near/far: metres from the road.
const KINDS := {
	"wreck": {"name": "Abandoned wagon", "pad": 5.0, "near": 48.0, "far": 120.0},
	"grave": {"name": "Lone grave", "pad": 3.0, "near": 46.0, "far": 115.0},
	"cabin": {"name": "Trapper's cabin", "pad": 8.0, "near": 65.0, "far": 125.0},
	"camp": {"name": "Emigrant camp", "pad": 8.0, "near": 55.0, "far": 115.0},
	"trapper": {"name": "Trapper's camp", "pad": 7.0, "near": 65.0, "far": 125.0},
	"overlook": {"name": "Lookout", "pad": 3.0, "near": 85.0, "far": 130.0},
	"spring": {"name": "Spring", "pad": 9.0, "near": 58.0, "far": 120.0},
	"skull": {"name": "Message skull", "pad": 2.0, "near": 45.0, "far": 90.0},
	"register_rock": {"name": "Register rock", "pad": 6.0, "near": 52.0, "far": 110.0},
	"bee_tree": {"name": "Bee tree", "pad": 2.0, "near": 48.0, "far": 120.0},
}
const BEACONS := ["camp", "trapper", "cabin", "wreck", "overlook", "spring"]


## The place in 800 m group g, or an empty dictionary.
static func in_group(g: int) -> Dictionary:
	for n in Story.PAGES.size():
		var page: Dictionary = Story.PAGES[n]
		if int(page.station / GROUP) == g:
			var side := 1.0 if n % 2 else -1.0
			return _make(g, page.kind, page.station, side * (KINDS[page.kind].near + 12.0), true, n)
	var from := g * GROUP
	if g < 1 or from > Trail.length - 2.0 * GROUP:
		return {}
	for m: Dictionary in Trail.landmarks:
		if m.id.begins_with("fort_") and absf(m.station - from - GROUP * 0.5) < GROUP:
			return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([g, "site"])
	var beacon := g % BEACON_EVERY == 4
	if not beacon and rng.randf() > 0.72:
		return {}
	var odds: Dictionary = Biomes.at(from).sites
	var total := 0
	for kind: String in odds:
		if not beacon or kind in BEACONS:
			total += odds[kind]
	var roll := rng.randi() % total
	for kind: String in odds:
		if beacon and not kind in BEACONS:
			continue
		roll -= odds[kind]
		if roll < 0:
			var d := rng.randf_range(KINDS[kind].near, KINDS[kind].far) * (1.0 if rng.randf() < 0.5 else -1.0)
			return _make(g, kind, from + rng.randf_range(120.0, GROUP - 120.0), d, beacon, -1)
	return {}


static func _make(g: int, kind: String, s: float, d: float, beacon: bool, page: int) -> Dictionary:
	return {"id": "site%d" % g, "kind": kind, "s": s, "d": d, "pad": KINDS[kind].pad,
		"name": KINDS[kind].name, "beacon": beacon, "page": page}


## Every place between two stations.
static func between(from: float, to: float) -> Array:
	var out := []
	for g in range(maxi(int(from / GROUP), 0), int(maxf(to, 0.0) / GROUP) + 1):
		var site := in_group(g)
		if not site.is_empty() and site.s >= from and site.s < to:
			out.append(site)
	return out


static func in_chunk(i: int) -> Array:
	return between(i * TerrainBuilder.CHUNK, (i + 1) * TerrainBuilder.CHUNK)


## Places close enough to shape the ground of chunk i.
static func near(i: int) -> Array:
	return between(i * TerrainBuilder.CHUNK - 60.0, (i + 1) * TerrainBuilder.CHUNK + 60.0)
