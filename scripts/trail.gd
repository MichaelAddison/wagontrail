extends Node
## Autoload "Trail": the real Oregon Trail, in metres.
##
## A place is described two ways:
##  * world (x, y): EPSG:5070 metres, x east and y north. These reach millions,
##    so they are always 64-bit floats, never a Vector2/Vector3.
##  * trail (s, d): metres driven from Independence, and metres right of the road.
##
## Scene positions are 32-bit, so the scene is kept near a movable origin
## (see World). to_local() and to_world() convert between the two.

const DIR := "res://resources/trail/"
const ROUTE_STRIDE := 12
const MILE := 1609.344
## Land beside the road is levelled out to FLAT, then eases into the true
## terrain by NATURAL.
const FLAT := 22.0
const NATURAL := 260.0

var length := 0.0
var landmarks: Array = []
var origin_x := 0.0
var origin_y := 0.0

var _step := 100.0
var _count := 0
var _route := PackedByteArray()
var _biomes: Array = []
var _grid := {}
var _heights := PackedByteArray()
var _tile_start := PackedInt32Array()
var _noise := FastNoiseLite.new()


func _ready() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "trail.json"))
	length = meta.length
	landmarks = meta.landmarks
	_step = meta.step
	_biomes = meta.biomes
	_grid = meta.terrain
	_route = FileAccess.get_file_as_bytes(DIR + "route.bin")
	_count = _route.size() / ROUTE_STRIDE
	_load_terrain()
	_noise.seed = 1850
	_noise.frequency = 0.012
	_noise.fractal_octaves = 3
	set_origin(0.0)


## Unpacks the whole height grid (about 10 MB). It is read-only afterwards, so
## worker threads can use it without locks.
func _load_terrain() -> void:
	var packed := FileAccess.get_file_as_bytes(DIR + "terrain.bin")
	var tiles := int(_grid.tiles_x) * int(_grid.tiles_y)
	var tile_bytes := int(_grid.tile) * int(_grid.tile) * 2
	_tile_start.resize(tiles)
	for i in tiles:
		var size := packed.decode_u32(i * 8 + 4)
		if size == 0:
			_tile_start[i] = -1
			continue
		var from := tiles * 8 + packed.decode_u32(i * 8)
		_tile_start[i] = _heights.size()
		_heights.append_array(packed.slice(from, from + size).decompress(tile_bytes, FileAccess.COMPRESSION_DEFLATE))


# --- the road ---------------------------------------------------------------

## Road centre at station s, as [x, y, elevation].
func at(s: float) -> PackedFloat64Array:
	var f := clampf(s / _step, 0.0, _count - 1.001)
	var i := int(f)
	var t := f - i
	var a := maxi(i - 1, 0) * ROUTE_STRIDE
	var b := i * ROUTE_STRIDE
	var c := (i + 1) * ROUTE_STRIDE
	var d := mini(i + 2, _count - 1) * ROUTE_STRIDE
	return PackedFloat64Array([
		_curve(_route.decode_s32(a), _route.decode_s32(b), _route.decode_s32(c), _route.decode_s32(d), t) * 0.01,
		_curve(_route.decode_s32(a + 4), _route.decode_s32(b + 4), _route.decode_s32(c + 4), _route.decode_s32(d + 4), t) * 0.01,
		_curve(_route.decode_float(a + 8), _route.decode_float(b + 8), _route.decode_float(c + 8), _route.decode_float(d + 8), t),
	])


func _curve(a: float, b: float, c: float, d: float, t: float) -> float:
	return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))


## Unit direction of travel at s, in world axes (east, north).
func direction(s: float) -> Vector2:
	var a := at(s - 3.0)
	var b := at(s + 3.0)
	return Vector2(b[0] - a[0], b[1] - a[1]).normalized()


## Yaw that points a node's -Z along the road.
func yaw(s: float) -> float:
	var t := direction(s)
	return atan2(-t.x, t.y)


## Finds [s, d] for a world point, searching outward from a nearby station.
func project(x: float, y: float, near_s: float) -> PackedFloat64Array:
	var s := clampf(near_s, 0.0, length)
	var d := 0.0
	for i in 8:
		var c := at(s)
		var t := direction(s)
		var along := (x - c[0]) * t.x + (y - c[1]) * t.y
		d = (x - c[0]) * t.y - (y - c[1]) * t.x
		s = clampf(s + clampf(along, -60.0, 60.0), 0.0, length)
		if absf(along) < 0.05:
			break
	return PackedFloat64Array([s, d])


# --- the land ---------------------------------------------------------------

## USGS ground elevation at a world point.
func dem(x: float, y: float) -> float:
	var fx: float = (x - _grid.x0) / _grid.cell
	var fy: float = (y - _grid.y0) / _grid.cell
	var ix := floori(fx)
	var iy := floori(fy)
	var tx := fx - ix
	var ty := fy - iy
	return lerpf(
		lerpf(_cell(ix, iy), _cell(ix + 1, iy), tx),
		lerpf(_cell(ix, iy + 1), _cell(ix + 1, iy + 1), tx), ty)


func _cell(ix: int, iy: int) -> float:
	var i := (iy >> 6) * int(_grid.tiles_x) + (ix >> 6)
	if ix < 0 or iy < 0 or i >= _tile_start.size() or _tile_start[i] < 0:
		return 0.0
	return _heights.decode_u16(_tile_start[i] + ((iy & 63) * 64 + (ix & 63)) * 2) * 0.1 - 100.0


## Final ground height. The road and the terrain use the same rule, so anything
## placed with it sits on the ground.
func ground(x: float, y: float, road: float, d: float) -> float:
	var a := absf(d)
	var wild := smoothstep(FLAT, NATURAL, a)
	var h := road if wild == 0.0 else lerpf(road, dem(x, y), wild)
	return h + _noise.get_noise_2d(x, y) * (2.2 * smoothstep(4.0, 32.0, a) + 7.0 * wild)


## Patchiness from 0 to 1, for tinting and scattering.
func patch(x: float, y: float) -> float:
	return clampf(_noise.get_noise_2d(x * 0.55 + 9000.0, y * 0.55) * 0.9 + 0.5, 0.0, 1.0)


# --- the scene --------------------------------------------------------------

func set_origin(s: float) -> void:
	var c := at(s)
	origin_x = roundf(c[0])
	origin_y = roundf(c[1])


func to_local(x: float, y: float, h: float) -> Vector3:
	return Vector3(x - origin_x, h, origin_y - y)


## Scene position of a point on the ground at (s, d).
func place(s: float, d: float) -> Vector3:
	var c := at(s)
	var t := direction(s)
	var x := c[0] + t.y * d
	var y := c[1] - t.x * d
	return to_local(x, y, ground(x, y, c[2], d))


## Ground elevation at (s, d), before any place levels it.
func ground_at(s: float, d: float) -> float:
	var c := at(s)
	var t := direction(s)
	return ground(c[0] + t.y * d, c[1] - t.x * d, c[2], d)


## [s, d] for a scene position.
func locate(pos: Vector3, near_s: float) -> PackedFloat64Array:
	return project(pos.x + origin_x, origin_y - pos.z, near_s)


## Ground height under a scene position near the road.
func height_under(pos: Vector3, near_s: float) -> float:
	var x := pos.x + origin_x
	var y := origin_y - pos.z
	var sd := project(x, y, near_s)
	return ground(x, y, at(sd[0])[2], sd[1])


# --- where are we -----------------------------------------------------------

## Biomes at s as [from, to, blend]. They cross-fade over about 16 km.
func biome_blend(s: float) -> Array:
	var i := _biomes.size() - 1
	while i > 0 and s < _biomes[i].from:
		i -= 1
	const FADE := 8000.0
	if i + 1 < _biomes.size() and _biomes[i + 1].from - s < FADE:
		return [_biomes[i].id, _biomes[i + 1].id, 0.5 - (_biomes[i + 1].from - s) / FADE * 0.5]
	if i > 0 and s - _biomes[i].from < FADE:
		return [_biomes[i - 1].id, _biomes[i].id, 0.5 + (s - _biomes[i].from) / FADE * 0.5]
	return [_biomes[i].id, _biomes[i].id, 0.0]


func biome_id(s: float) -> String:
	var b := biome_blend(s)
	return b[1] if b[2] > 0.5 else b[0]


func next_landmark(s: float) -> Dictionary:
	for m: Dictionary in landmarks:
		if m.station > s:
			return m
	return landmarks[-1]
