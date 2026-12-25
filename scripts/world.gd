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
const GATHER := ["berry_bush", "log"]
const Creature := preload("res://scripts/creature.gd")
const Pickup := preload("res://scripts/pickup.gd")

## Emitted when everything is moved by offset to stay near the origin.
signal recentred(offset: Vector3)

var station := 0.0
var material := ShaderMaterial.new()
var _chunks := {}   # index -> Node3D, or null while it is being built
var _rings := [null, null, null, null]
var _ring_at := [INF, INF, INF, INF]
var _ring_busy := [false, false, false, false]
var _landmarks := {}
var _tasks: Array[int] = []
var _meshes := {}
var _taken := {}    # gathered items, so they do not grow back
var _age := 0       # raised by reset() so late results are dropped


func _ready() -> void:
	material.shader = TERRAIN


func _exit_tree() -> void:
	for t in _tasks:
		WorkerThreadPool.wait_for_task_completion(t)


## Drops everything and rebuilds around s, waiting until it is solid.
func reset(s: float) -> void:
	_age += 1
	for child in get_children():
		child.queue_free()
	_chunks.clear()
	_landmarks.clear()
	_rings = [null, null, null, null]
	_ring_at = [INF, INF, INF, INF]
	_ring_busy = [false, false, false, false]
	Trail.set_origin(s)
	station = s
	var here := int(s / TerrainBuilder.CHUNK)
	for i in range(maxi(here - 1, 0), here + 2):
		_chunks[i] = null
		_add_chunk(TerrainBuilder.chunk(i), _age)
	update(s)


func is_ready() -> bool:
	return not _ring_busy.has(true) and not _chunks.values().has(null)


## Call every frame with the traveller's station.
func update(s: float) -> void:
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
			_run(_build_chunk.bind(i, _age))
	for i: int in _chunks.keys():
		if _chunks[i] and (i < here - BEHIND - 1 or i > here + AHEAD + 1):
			_chunks[i].queue_free()
			_chunks.erase(i)
	for level in 4:
		if not _ring_busy[level] and absf(s - _ring_at[level]) > TerrainBuilder.RING_CELLS[level] * 5.0:
			_ring_busy[level] = true
			# Aim ahead: at long-haul speed the land moves while we build it.
			var c := Trail.at(s)
			var cell := TerrainBuilder.RING_CELLS[level]
			_run(_build_ring.bind(level, snappedf(c[0], cell), snappedf(c[1], cell), s, _age))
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


func _run(job: Callable) -> void:
	_tasks.append(WorkerThreadPool.add_task(job))


func _build_chunk(i: int, age: int) -> void:
	_add_chunk.call_deferred(TerrainBuilder.chunk(i), age)


func _build_ring(level: int, x: float, y: float, s: float, age: int) -> void:
	_add_ring.call_deferred(TerrainBuilder.ring(level, x, y, s), age)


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


func _add_chunk(data: Dictionary, age: int) -> void:
	if age != _age:
		return
	var i: int = data.index
	var root := Node3D.new()
	root.name = "Chunk%d" % i
	add_child(root)
	root.position = Trail.to_local(data.x, data.y, 0.0)
	root.add_child(_surface(data))
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = ConcavePolygonShape3D.new()
	shape.shape.backface_collision = true
	shape.shape.set_faces(data.faces)
	body.add_child(shape)
	root.add_child(body)
	_add_props(root, data.scatter, body)
	_add_finds(root, i, data.scatter)
	_add_animals(root, i)
	_add_settlements(root, i)
	_chunks[i] = root


func _add_ring(data: Dictionary, age: int) -> void:
	if age != _age:
		return
	var level: int = data.level
	var node := _surface(data)
	node.name = "Ring%d" % level
	node.position = Trail.to_local(data.x, data.y, 0.0)
	if level > 0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_add_props(node, data.scatter, null)
	if _rings[level]:
		_rings[level].queue_free()
	_rings[level] = node
	_ring_at[level] = data.s
	_ring_busy[level] = false


func _add_props(root: Node3D, scatter: Dictionary, body: StaticBody3D) -> void:
	for kind: String in scatter:
		if not PROPS.has(kind) or scatter[kind].is_empty():
			continue
		var list: Array = scatter[kind]
		var prop: Array = PROPS[kind]
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = _mesh(kind)
		many.instance_count = list.size()
		for n in list.size():
			many.set_instance_transform(n, list[n])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		node.visibility_range_end = prop[0] + (0.0 if body else 1200.0)
		if not prop[1]:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
		if body and prop[2] > 0.0:
			var trunk := CylinderShape3D.new()
			trunk.radius = prop[2]
			trunk.height = prop[3]
			for xf: Transform3D in list:
				var solid := CollisionShape3D.new()
				solid.shape = trunk
				solid.position = xf.origin + Vector3(0, prop[3] * 0.4, 0)
				body.add_child(solid)


func _mesh(kind: String) -> Mesh:
	if not _meshes.has(kind):
		var scene: Node = load(MODELS % kind).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		_meshes[kind] = (scene if scene is MeshInstance3D else found[0]).mesh
		scene.free()
	return _meshes[kind]


func _add_finds(root: Node3D, i: int, scatter: Dictionary) -> void:
	for kind: String in GATHER:
		for n in scatter.get(kind, []).size():
			_add_find(root, kind, "%d/%s/%d" % [i, kind, n], scatter[kind][n])
	# Now and then, something a wagon ahead of you left behind.
	if hash([i, "crate"]) % 9 == 0:
		var pos: Vector3 = Trail.place((i + 0.4) * TerrainBuilder.CHUNK, 9.0 if i % 2 else -9.0) - root.position
		_add_find(root, "crate", "%d/crate" % i, Transform3D(Basis(Vector3.UP, i), pos))


func _add_find(root: Node3D, kind: String, id: String, xf: Transform3D) -> void:
	if _taken.has(id):
		return
	var item := Pickup.new()
	item.kind = kind
	item.transform = xf
	item.taken.connect(func() -> void: _taken[id] = true)
	root.add_child(item)


func _add_animals(root: Node3D, i: int) -> void:
	if i < 3:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([i, "animals"])
	var animals: Dictionary = Biomes.at(i * TerrainBuilder.CHUNK).animals
	for kind: String in animals:
		if rng.randf() > animals[kind] * 0.4:
			continue
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		for n in rng.randi_range(1, 4):
			var animal := Creature.new()
			animal.kind = kind
			animal.home_s = (i + rng.randf()) * TerrainBuilder.CHUNK
			animal.home_d = side * rng.randf_range(16.0, 40.0)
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
	var node: Node3D = load(MODELS % kind).instantiate()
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
		var model: String = {"chimney_rock": "chimney_rock", "independence_rock": "dome_rock"}.get(m.id, "")
		if model == "":
			continue
		var close := absf(m.station - s) < 30_000.0
		if close and not _landmarks.has(m.id):
			var node: Node3D = load(MODELS % model).instantiate()
			add_child(node)
			node.position = Trail.to_local(m.x, m.y, Trail.dem(m.x, m.y) - 6.0)
			_landmarks[m.id] = node
		elif not close and _landmarks.has(m.id):
			_landmarks[m.id].queue_free()
			_landmarks.erase(m.id)
