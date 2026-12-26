class_name Meadow
extends Node3D
## Grass and flowers on the open land, grown in patches around whoever is
## looking. In long haul nobody can see them, so none are grown.

const SIZE := 40.0
const RANGE := 95.0

var world: World
var _patches := {}  # "s,d" in patches -> Node3D, or null while it grows
var _wait := 0.0


func clear() -> void:
	for node: Variant in _patches.values():
		if node:
			node.queue_free()
	_patches.clear()


func update(delta: float, s: float, d: float, hurrying: bool) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 0.25
	var wanted := {}
	if not hurrying:
		for i in range(floori((s - RANGE) / SIZE), floori((s + RANGE) / SIZE) + 1):
			for j in range(floori((d - RANGE) / SIZE), floori((d + RANGE) / SIZE) + 1):
				if Vector2((i + 0.5) * SIZE - s, (j + 0.5) * SIZE - d).length() < RANGE + SIZE * 0.5:
					wanted[Vector2i(i, j)] = true
	for key: Vector2i in _patches.keys():
		if not wanted.has(key) and _patches[key]:
			_patches[key].queue_free()
			_patches.erase(key)
	for key: Vector2i in wanted:
		var index := int(key.x * SIZE / TerrainBuilder.CHUNK)
		if not _patches.has(key) and key.x >= 0 and world.has_ground(index):
			_patches[key] = null
			world.run(_grow.bind(key, index, world.surface(index), world.age))


func _grow(key: Vector2i, index: int, verts: PackedVector3Array, age: int) -> void:
	_plant.call_deferred(key, index, TerrainBuilder.patch(verts, index, key.x * SIZE, key.y * SIZE, SIZE), age)


func _plant(key: Vector2i, index: int, plants: Dictionary, age: int) -> void:
	if age != world.age or not _patches.has(key):
		return
	if not world.has_ground(index):
		_patches.erase(key)
		return
	var root := Node3D.new()
	for kind: String in plants:
		var node := world.crowd(kind, plants[kind].buffer, plants[kind].count)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
	add_child(root)
	root.global_position = world.chunk_origin(index)
	_patches[key] = root
