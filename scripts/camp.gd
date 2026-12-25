class_name Camp
extends Node3D
## The party's own fire. Everyone alive sits round it, with the dog.

const SEATS := [Vector3(-2.0, 0, 0.5), Vector3(-0.7, 0, 2.0), Vector3(1.5, 0, 1.6), Vector3(2.1, 0, -0.5)]

var world: World
var s := 0.0
var d := 0.0
var cooked := false
var _riders: Array = []
var _flame: Node3D
var _light := OmniLight3D.new()
var _dog: Node3D
var _time := 0.0
var _smoke: Node3D


func _ready() -> void:
	add_to_group("fires")
	var fire := _put("campfire", Vector3.ZERO, 0.0)
	_flame = fire.find_child("Flame", true, false)
	_light.light_color = Color(1.0, 0.6, 0.28)
	_light.omni_range = 16.0
	_light.shadow_enabled = true
	add_child(_light)
	_light.position.y = 1.1
	for i in SEATS.size():
		var turn := atan2(SEATS[i].x, SEATS[i].z)
		_put("log_seat", SEATS[i], turn)
		var rider: Node3D = Wagon.RIDERS[i].instantiate()
		add_child(rider)
		rider.position = _on_ground(SEATS[i]) + Vector3(0, 0.45, 0)
		rider.rotation.y = turn
		_riders.append(rider)
	_dog = _put("dog", Vector3(-1.7, 0, -1.6), -2.4)
	_smoke = Site.Smoke.new()
	add_child(_smoke)
	_smoke.position.y = 0.8


func _put(model: String, at: Vector3, turn: float) -> Node3D:
	var node: Node3D = World.model(model).instantiate()
	add_child(node)
	node.position = _on_ground(at)
	node.rotation.y = turn
	return node


func _on_ground(at: Vector3) -> Vector3:
	var sd := Trail.locate(global_position + at, s)
	return Vector3(at.x, world.spot(sd[0], sd[1]).y - global_position.y, at.z)


## Everyone gets up. The embers stay until you are well away.
func leave() -> void:
	for rider: Node3D in _riders:
		rider.hide()
	_dog.hide()


func _process(delta: float) -> void:
	_time += delta
	Site.flicker(_flame, _light, _time)
	for i in _riders.size():
		if _riders[i].visible and Game.party[i].health <= 0.0:
			_riders[i].hide()
		(_riders[i].find_child("Head", true, false) as Node3D).rotation.y = sin(_time * 0.35 + i * 2.2) * 0.45
	if not Game.dog:
		_dog.hide()
