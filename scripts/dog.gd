class_name Dog
extends Node3D
## Button. Walks with you, trots by the wagon, and has a good nose.

const Smells := 42.0

var world: World
var player: Player
var wagon: Wagon
var on_foot := false

var _limbs := {}
var _head: Node3D
var _tail_time := 0.0
var _phase := 0.0
var _station := 0.0
var _quarry: Node3D
var _told := {}
var _sniff := 3.0


func _ready() -> void:
	var model: Node3D = load("res://assets/models/dog.glb").instantiate()
	add_child(model)
	_limbs = Gait.limbs(model)
	_head = model.find_child("Head", true, false)


func come(to: Vector3, s: float) -> void:
	_station = s
	global_position = to


func _process(delta: float) -> void:
	visible = Game.dog and not wagon.hauling
	if not visible:
		return
	_tail_time += delta
	var master: Node3D = player if on_foot else wagon
	var goal := master.global_position + master.global_basis * (Vector3(1.6, 0, 1.2) if on_foot else Vector3(2.6, 0, -1.0))
	if on_foot:
		_follow_nose(delta)
		if is_instance_valid(_quarry):
			goal = _quarry.global_position
	else:
		_quarry = null
	var gap := goal - global_position
	gap.y = 0.0
	if gap.length() > 70.0:
		come(goal, master.station)  # catches up out of sight
	var speed := 0.0
	var stop := 1.4 if is_instance_valid(_quarry) else 1.0
	if gap.length() > stop:
		speed = clampf(gap.length() * 1.3, 1.2, 8.5)
		global_position += gap.normalized() * minf(speed * delta, gap.length())
		rotation.y = lerp_angle(rotation.y, atan2(-gap.x, -gap.z), minf(delta * 8.0, 1.0))
	elif is_instance_valid(_quarry):
		var back := player.global_position - global_position
		_head.rotation.y = lerp_angle(_head.rotation.y, clampf(angle_difference(rotation.y, atan2(-back.x, -back.z)), -1.1, 1.1), delta * 4.0)
	if speed > 0.0:
		_head.rotation.y = lerp_angle(_head.rotation.y, 0.0, delta * 5.0)
	var sd := Trail.locate(global_position, _station)
	_station = sd[0]
	global_position.y = lerpf(global_position.y, world.spot(sd[0], sd[1]).y, minf(delta * 14.0, 1.0))
	_phase += speed * delta * 3.0
	Gait.swing(_limbs, _phase, clampf(speed * 0.22, 0.0, 0.7))
	_head.rotation.x = -0.35 * absf(sin(_tail_time * 3.0)) if is_instance_valid(_quarry) and speed == 0.0 else 0.0


## Leads the way to the nearest thing you have not noticed.
func _follow_nose(delta: float) -> void:
	if is_instance_valid(_quarry) and _quarry.is_in_group("pickups"):
		if player.global_position.distance_to(_quarry.global_position) < 4.0 or player.global_position.distance_to(_quarry.global_position) > 70.0:
			_quarry = null
			_sniff = 6.0
		return
	_quarry = null
	_sniff -= delta
	if _sniff > 0.0:
		return
	_sniff = 2.0
	var best := Smells
	for item: Node3D in get_tree().get_nodes_in_group("pickups"):
		var gap := item.global_position.distance_to(player.global_position)
		if gap > 9.0 and gap < best and not _told.has(item.get_instance_id()):
			best = gap
			_quarry = item
	if _quarry:
		_told[_quarry.get_instance_id()] = true
		Game.message.emit("Button has found something.")
