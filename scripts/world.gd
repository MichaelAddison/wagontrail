class_name World
extends Node3D
## Streams the land around the traveller and keeps the scene near the origin.

const AHEAD := 8
const BEHIND := 6
## 32-bit positions start to jitter a few km out, so recentre well before.
const RECENTRE := 1500.0
const TERRAIN := preload("res://assets/shaders/terrain.gdshader")
const MODELS := "res://assets/models/%s.glb"
## [visible distance, casts shadow, collision radius, collision height]
const PROPS := {
	"grass": [110.0, false, 0.0, 0.0], "sagebrush": [420.0, true, 0.0, 0.0],
	"rock": [260.0, true, 0.0, 0.0], "boulder": [900.0, true, 1.5, 2.0],
	"oak": [1600.0, true, 0.32, 4.0], "cottonwood": [1600.0, true, 0.32, 5.0],
	"pine": [1800.0, true, 0.28, 6.0], "fir": [1800.0, true, 0.28, 6.0],
}
const GATHER := ["berry_bush", "log", "yarrow", "wild_onion", "mushroom", "prickly_pear", "firewood"]
## Only land this many chunks away is solid. The rest is scenery.
const SOLID := 2
const Creature := preload("res://scripts/creature.gd")
const Pickup := preload("res://scripts/pickup.gd")

## Emitted when everything is moved by offset to stay near the origin.
signal recentred(offset: Vector3)

## Handed to each Site: see site.gd.
var tell: Callable
var rest: Callable
var survey: Callable

var station := 0.0
var meadow := Meadow.new()
var material := ShaderMaterial.new()
var _chunks := {}   # index -> Node3D, or null while it is being built
var _rings := [null, null, null, null]
var _ring_at := [INF, INF, INF, INF]
var _ring_busy := [false, false, false, false]
var _landmarks := {}
var _tasks: Array[int] = []
var _meshes := {}
var _surfaces := {} # index -> vertices, for finding the ground
var _solids := {}   # index -> what still needs collision shapes
## Work that can wait, index -> [Callable]: things seen from the road, and
## things only met on foot. Spread over frames so that nothing stutters.
var _soon := {}
var _on_foot := {}
static var _scenes := {}  # kept loaded, since the land uses them again and again
var age := 0       # raised by reset() so late results are dropped


func _ready() -> void:
	material.shader = TERRAIN
	meadow.world = self
	add_child(meadow)


func _exit_tree() -> void:
	for t in _tasks:
		WorkerThreadPool.wait_for_task_completion(t)


## Drops everything and rebuilds around s, waiting until it is solid.
func reset(s: float) -> void:
	age += 1
	meadow.clear()
	for child in get_children():
		if child != meadow:
			child.queue_free()
	_chunks.clear()
	_surfaces.clear()
	_solids.clear()
	_soon.clear()
	_on_foot.clear()
	_landmarks.clear()
	_rings = [null, null, null, null]
	_ring_at = [INF, INF, INF, INF]
	_ring_busy = [false, false, false, false]
	Trail.set_origin(s)
	station = s
	var here := int(s / TerrainBuilder.CHUNK)
	for i in range(maxi(here - 1, 0), here + 2):
		_chunks[i] = null
		_add_chunk(TerrainBuilder.chunk(i), age)
		_make_solid(i)
		for job: Callable in _soon[i] + _on_foot[i]:
			job.call()
		_soon.erase(i)
		_on_foot.erase(i)
	update(s)


## Makes the ground at s solid now, building it here if the threads are behind.
## Anything about to be handed to the physics engine needs this first.
func make_ready(s: float) -> void:
	for at: float in [s - 30.0, s + 30.0]:
		var i := int(clampf(at, 0.0, Trail.length) / TerrainBuilder.CHUNK)
		if not _surfaces.has(i):
			_add_chunk(TerrainBuilder.chunk(i), age)
		_make_solid(i)


func is_ready() -> bool:
	return not _ring_busy.has(true) and not _chunks.values().has(null)


## Call every frame with the traveller's station. When hurried, in long haul,
## things only met on foot are left for later.
func update(s: float, hurried := false) -> void:
	station = s
	_tasks = _tasks.filter(func(t: int) -> bool:
		if not WorkerThreadPool.is_task_completed(t):
			return true
		WorkerThreadPool.wait_for_task_completion(t)  # releases the task
		return false)
	var here := int(s / TerrainBuilder.CHUNK)
	var last := int(Trail.length / TerrainBuilder.CHUNK)
	for i in range(maxi(here - BEHIND, 0), mini(here + AHEAD, last) + 1):
		if not _chunks.has(i):
			_chunks[i] = null
			run(_build_chunk.bind(i, age))
	for i: int in _chunks.keys():
		if _chunks[i] and (i < here - BEHIND - 1 or i > here + AHEAD + 1):
			_chunks[i].queue_free()
			_chunks.erase(i)
			_surfaces.erase(i)
			_solids.erase(i)
			_soon.erase(i)
			_on_foot.erase(i)
	_catch_up(here, hurried)
	for level in 4:
		if not _ring_busy[level] and absf(s - _ring_at[level]) > TerrainBuilder.RING_CELLS[level] * 5.0:
			_ring_busy[level] = true
			# Aim ahead: at long-haul speed the land moves while we build it.
			var c := Trail.at(s)
			var cell := TerrainBuilder.RING_CELLS[level]
			run(_build_ring.bind(level, snappedf(c[0], cell), snappedf(c[1], cell), s, age))
	material.set_shader_parameter("rock", Biomes.color(s, "rock").linear_to_srgb())
	_update_landmarks(s)


## Moves the scene back to the origin if the traveller has gone too far.
func recentre_if_needed(pos: Vector3) -> void:
	if Vector2(pos.x, pos.z).length() < RECENTRE:
		return
	var x := Trail.origin_x
	var y := Trail.origin_y
	Trail.set_origin(station)
	var offset := Vector3(x - Trail.origin_x, 0.0, Trail.origin_y - y)
	for child: Node3D in get_children():
		child.position += offset
	recentred.emit(offset)


func _catch_up(here: int, hurried: bool) -> void:
	var until := Time.get_ticks_usec() + 1500
	if not hurried:
		for i in [int((station - 30.0) / TerrainBuilder.CHUNK), int((station + 30.0) / TerrainBuilder.CHUNK)]:
			_make_solid(i)
		for i: int in [here + 1, here - 1, here + 2, here - 2]:
			if _solids.has(i):
				_make_solid(i)
				return
	for pile: Dictionary in [_soon] if hurried else [_soon, _on_foot]:
		while not pile.is_empty():
			var nearest: int = pile.keys().reduce(func(a: int, b: int) -> int: return a if absi(a - here) <= absi(b - here) else b)
			while not pile[nearest].is_empty():
				pile[nearest].pop_back().call()
				if Time.get_ticks_usec() > until:
					return
			pile.erase(nearest)


func run(job: Callable) -> void:
	_tasks.append(WorkerThreadPool.add_task(job))


func _build_chunk(i: int, at_age: int) -> void:
	_add_chunk.call_deferred(TerrainBuilder.chunk(i), at_age)


func _build_ring(level: int, x: float, y: float, s: float, at_age: int) -> void:
	_add_ring.call_deferred(TerrainBuilder.ring(level, x, y, s), at_age)


# --- the ground -------------------------------------------------------------

func has_ground(i: int) -> bool:
	return _surfaces.has(i)


func surface(i: int) -> PackedVector3Array:
	return _surfaces[i]


func chunk_origin(i: int) -> Vector3:
	return _chunks[i].global_position


## Scene position on the ground at (s, d), exactly on the visible surface.
func spot(s: float, d: float) -> Vector3:
	var i := int(s / TerrainBuilder.CHUNK)
	if not _surfaces.has(i):
		return Trail.place(s, d)
	return _chunks[i].global_position + TerrainBuilder.point(_surfaces[i], i, s, d)


## Ground height under a scene position.
func height_under(pos: Vector3, near_s: float) -> float:
	var sd := Trail.locate(pos, near_s)
	return spot(sd[0], sd[1]).y


# --- turning data into nodes ------------------------------------------------

func _surface(data: Dictionary) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.verts
	arrays[Mesh.ARRAY_COLOR] = data.colors
	arrays[Mesh.ARRAY_INDEX] = data.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node


func _add_chunk(data: Dictionary, at_age: int) -> void:
	if at_age != age or _surfaces.has(data.index):
		return
	var i: int = data.index
	var root := Node3D.new()
	root.name = "Chunk%d" % i
	add_child(root)
	root.position = Trail.to_local(data.x, data.y, 0.0)
	root.add_child(_surface(data))
	_chunks[i] = root
	_surfaces[i] = data.verts
	_solids[i] = data
	_soon[i] = []
	_on_foot[i] = []
	_add_props(root, data.packed, 0.0)
	_add_finds(root, i, data.scatter)
	_add_animals(root, i)
	_add_settlements(root, i)
	for info: Dictionary in data.sites:
		_soon[i].append(_add_site.bind(root, info))


## Gives a chunk its collision shapes, when someone is near enough to need them.
func _make_solid(i: int) -> void:
	if not _solids.has(i):
		return
	var data: Dictionary = _solids[i]
	_solids.erase(i)
	var body := StaticBody3D.new()
	var ground := CollisionShape3D.new()
	ground.shape = ConcavePolygonShape3D.new()
	ground.shape.backface_collision = true
	ground.shape.set_faces(data.faces)
	body.add_child(ground)
	for kind: String in data.scatter:
		if not PROPS.has(kind) or PROPS[kind][2] == 0.0:
			continue
		var trunk := CylinderShape3D.new()
		trunk.radius = PROPS[kind][2]
		trunk.height = PROPS[kind][3]
		for xf: Transform3D in data.scatter[kind]:
			var at := body.create_shape_owner(body)
			body.shape_owner_add_shape(at, trunk)
			body.shape_owner_set_transform(at, Transform3D(Basis.IDENTITY, xf.origin + Vector3(0, trunk.height * 0.4, 0)))
	_chunks[i].add_child(body)


func _add_site(root: Node3D, info: Dictionary) -> void:
	var site := Site.new()
	site.info = info
	site.tell = tell
	site.rest = rest
	site.survey = survey
	site.position = spot(info.s, info.d) - root.global_position
	# Face the road, so that a door or a marker is seen on the way in.
	site.rotation.y = Trail.yaw(info.s) + (PI / 2 if info.d > 0 else -PI / 2)
	root.add_child(site)


func _add_ring(data: Dictionary, at_age: int) -> void:
	if at_age != age:
		return
	var level: int = data.level
	var node := _surface(data)
	node.name = "Ring%d" % level
	node.position = Trail.to_local(data.x, data.y, 0.0)
	if level > 0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_add_props(node, data.packed, 1200.0)
	if _rings[level]:
		_rings[level].queue_free()
	_rings[level] = node
	_ring_at[level] = data.s
	_ring_busy[level] = false


func _add_props(root: Node3D, packed: Dictionary, extra_range: float) -> void:
	for kind: String in packed:
		if not PROPS.has(kind) or packed[kind].is_empty():
			continue
		var node := crowd(kind, packed[kind], packed[kind].size() / 12)
		node.visibility_range_end = PROPS[kind][0] + extra_range
		if not PROPS[kind][1]:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)


## Many copies of one model in a single draw, from TerrainBuilder.pack().
func crowd(kind: String, buffer: PackedFloat32Array, count: int) -> MultiMeshInstance3D:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = _mesh(kind)
	many.instance_count = count
	many.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	return node


## A model, loaded once.
static func model(kind: String) -> PackedScene:
	if not _scenes.has(kind):
		_scenes[kind] = load(MODELS % kind)
	return _scenes[kind]


func _mesh(kind: String) -> Mesh:
	if not _meshes.has(kind):
		var scene: Node = model(kind).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		_meshes[kind] = (scene if scene is MeshInstance3D else found[0]).mesh
		if kind in ["oak", "cottonwood", "pine", "fir"]:
			# Branches between you and the camera melt away.
			for n in _meshes[kind].get_surface_count():
				var leaves: BaseMaterial3D = _meshes[kind].surface_get_material(n).duplicate()
				leaves.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
				leaves.distance_fade_min_distance = 2.5
				leaves.distance_fade_max_distance = 7.0
				_meshes[kind].surface_set_material(n, leaves)
		scene.free()
	return _meshes[kind]


func _add_finds(root: Node3D, i: int, scatter: Dictionary) -> void:
	for kind: String in GATHER:
		for n in scatter.get(kind, []).size():
			_on_foot[i].append(_add_find.bind(root, kind, "%d/%s/%d" % [i, kind, n], scatter[kind][n]))
	# Now and then, something a wagon ahead of you left behind.
	if hash([i, "crate"]) % 9 == 0:
		var pos: Vector3 = spot((i + 0.4) * TerrainBuilder.CHUNK, 9.0 if i % 2 else -9.0) - root.global_position
		_add_find(root, "crate", "%d/crate" % i, Transform3D(Basis(Vector3.UP, i), pos))


func _add_find(root: Node3D, kind: String, id: String, xf: Transform3D) -> void:
	if Game.taken.has(id):
		return
	var item := Pickup.new()
	item.kind = kind
	item.transform = xf
	item.taken.connect(func() -> void: Game.taken[id] = true)
	root.add_child(item)


func _add_animals(root: Node3D, i: int) -> void:
	if i < 3:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([i, "animals"])
	var animals: Dictionary = Biomes.at(i * TerrainBuilder.CHUNK).animals
	for kind: String in animals:
		if rng.randf() > animals[kind] * 0.5:
			continue
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var small := kind in ["rabbit", "grouse", "bear"]
		var far := rng.randf_range(16.0, 140.0) if not small else rng.randf_range(12.0, 110.0)
		for n in rng.randi_range(1, 2 if small and kind != "bear" else 1 if small else 5):
			_soon[i].append(_add_animal.bind(root, kind, (i + 0.5) * TerrainBuilder.CHUNK + rng.randf_range(-35.0, 35.0),
				side * clampf(far + rng.randf_range(-12.0, 12.0), 12.0, 150.0)))


func _add_animal(root: Node3D, kind: String, s: float, d: float) -> void:
	var animal := Creature.new()
	animal.kind = kind
	animal.home_s = s
	animal.home_d = d
	animal.world = self
	root.add_child(animal)


# --- places -----------------------------------------------------------------

## Towns at each end, and a fort beside the road at each trading post.
func _add_settlements(root: Node3D, i: int) -> void:
	var from := i * TerrainBuilder.CHUNK
	var ends := from < 400.0 or from > Trail.length - 400.0
	if ends:
		for n in 6:
			var s := from + 24.0 + n * 30.0
			if s > Trail.length:
				break
			for side: float in [-1.0, 1.0]:
				_add_building(root, "store" if (n + int(side)) % 3 == 0 else "house", s, side * 19.0)
	for m: Dictionary in Trail.landmarks:
		if int(m.station / TerrainBuilder.CHUNK) == i:
			if m.id.begins_with("fort_"):
				_add_building(root, "fort", m.station, 34.0)
			_add_building(root, "milepost", m.station - 20.0, 5.5)


func _add_building(root: Node3D, kind: String, s: float, d: float) -> void:
	var node: Node3D = model(kind).instantiate()
	root.add_child(node)
	node.position = Trail.place(s, d) - root.position
	if kind == "milepost":
		node.rotation.y = Trail.yaw(s) + PI
		return
	node.position.y = minf(node.position.y, Trail.at(s)[2] + 0.5)
	node.rotation.y = Trail.yaw(s) + (PI / 2 if d > 0 else -PI / 2)  # face the road
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		mesh.create_trimesh_collision()


## Landmarks stand at their true position and can be seen from far away.
func _update_landmarks(s: float) -> void:
	for m: Dictionary in Trail.landmarks:
		var shape: String = {"chimney_rock": "chimney_rock", "independence_rock": "dome_rock"}.get(m.id, "")
		if shape == "":
			continue
		var close := absf(m.station - s) < 30_000.0
		if close and not _landmarks.has(m.id):
			var node: Node3D = load(MODELS % shape).instantiate()
			add_child(node)
			node.position = Trail.to_local(m.x, m.y, Trail.dem(m.x, m.y) - 6.0)
			_landmarks[m.id] = node
		elif not close and _landmarks.has(m.id):
			_landmarks[m.id].queue_free()
			_landmarks.erase(m.id)
