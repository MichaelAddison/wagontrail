extends Node3D
## Animals and bandits. They live in trail coordinates, so they need no
## pathfinding and are untouched when the scene is recentred.

const Pickup := preload("res://scripts/pickup.gd")
## wary: metres at which it notices you walking upright. bite: health lost.
const KINDS := {
	"bison": {"name": "bison", "walk": 0.7, "run": 8.0, "size": Vector3(1.0, 1.9, 2.6), "food": 100, "hides": 3, "wary": 16.0, "health": 3},
	"pronghorn": {"name": "pronghorn", "walk": 0.9, "run": 13.0, "size": Vector3(0.6, 1.5, 1.5), "food": 45, "hides": 1, "wary": 42.0, "health": 1},
	"deer": {"name": "deer", "walk": 0.9, "run": 10.0, "size": Vector3(0.6, 1.6, 1.6), "food": 55, "hides": 1, "wary": 34.0, "health": 1},
	"elk": {"name": "elk", "walk": 0.9, "run": 10.0, "size": Vector3(0.8, 2.2, 2.2), "food": 90, "hides": 2, "wary": 38.0, "health": 2},
	"rabbit": {"name": "rabbit", "walk": 1.0, "run": 8.0, "size": Vector3(0.4, 0.5, 0.6), "food": 3, "hides": 0, "wary": 13.0, "health": 1},
	"grouse": {"name": "grouse", "walk": 0.4, "run": 11.0, "size": Vector3(0.45, 0.5, 0.6), "food": 4, "hides": 0, "wary": 7.0, "health": 1, "flies": true},
	"wolf": {"name": "wolf", "walk": 1.4, "run": 7.4, "size": Vector3(0.5, 1.0, 1.4), "food": 0, "hides": 1, "wary": 0.0, "health": 1, "bite": 9.0},
	"bear": {"name": "bear", "walk": 0.6, "run": 7.0, "size": Vector3(1.0, 1.3, 2.0), "food": 90, "hides": 3, "wary": 0.0, "health": 4, "bite": 24.0},
	"bandit": {"name": "bandit", "walk": 1.5, "run": 4.6, "size": Vector3(0.7, 1.8, 0.6), "food": 0, "hides": 0, "wary": 0.0, "health": 1},
}

var kind := "pronghorn"
var home_s := 0.0
var home_d := 20.0
var world: World
## Whoever it is after: the wagon for bandits, a person for wolves and bears.
var prey: Node3D

var _s := 0.0
var _d := 0.0
var _heading := Vector2.ZERO  # along the trail, across it
var _speed := 0.0
var _timer := 0.0
var _afraid := 0.0
var _health := 1
var _phase := 0.0
var _limbs := {}
var _dead := false
var _height := 0.0
var _circling := 0.0
var _body: AnimatableBody3D


func _ready() -> void:
	add_to_group("creatures")
	var model: Node3D = World.model(kind).instantiate()
	add_child(model)
	_limbs = Gait.limbs(model)
	_s = home_s
	_d = home_d
	_health = KINDS[kind].health
	_circling = randf_range(4.0, 8.0)
	_body = AnimatableBody3D.new()
	_body.sync_to_physics = false
	_body.collision_layer = 0b1000
	_body.collision_mask = 0
	_body.set_meta("creature", self)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = KINDS[kind].size
	shape.position.y = KINDS[kind].size.y * 0.5
	_body.add_child(shape)
	add_child(_body)
	_timer = randf() * 4.0
	global_position = world.spot(_s, _d)


func _process(delta: float) -> void:
	if _dead or (not prey and absf(_s - world.station) > 330.0):
		return
	_afraid = maxf(_afraid - delta, 0.0)
	_timer -= delta
	if _afraid > 0.0:
		_speed = KINDS[kind].run
	elif is_instance_valid(prey):
		if kind == "bandit":
			_raid()
		else:
			_hunt(delta)
	elif _timer <= 0.0:
		_wander()
	var step := _heading * _speed * delta
	_s = clampf(_s + step.x, 0.0, Trail.length)
	_d = clampf(_d + step.y, -TerrainBuilder.STRIP, TerrainBuilder.STRIP)
	if kind in ["bandit", "wolf"] and _afraid > 0.0 and (absf(_d) > 90.0 or _afraid < 1.0):
		queue_free()  # got away
		return
	if KINDS[kind].has("flies"):
		_height = move_toward(_height, 7.0 if _afraid > 0.0 else 0.0, delta * 4.0)
	global_position = world.spot(_s, _d) + Vector3(0, _height, 0)
	if _speed > 0.05:
		rotation.y = lerp_angle(rotation.y, Trail.yaw(_s) - atan2(_heading.y, _heading.x), minf(delta * 6.0, 1.0))
	var small: bool = KINDS[kind].size.y < 0.7
	_phase += _speed * delta * ((3.2 if small else 1.6) if _speed > 3.0 else 3.0)
	if _height > 0.1:  # wings
		for wing: String in ["ArmL", "ArmR"]:
			_limbs[wing].rotation.z = (-1.0 if wing == "ArmL" else 1.0) * (1.1 + sin(_phase * 2.4) * 0.8)
	else:
		Gait.swing(_limbs, _phase, clampf(_speed * 0.3, 0.0, 0.6))


func _wander() -> void:
	_timer = randf_range(1.2, 3.0) if KINDS[kind].wary > 20.0 else randf_range(2.0, 6.0)
	for who: Node3D in get_tree().get_nodes_in_group("people"):
		if not who.visible:
			continue
		var gap := who.global_position.distance_to(global_position)
		if KINDS[kind].has("bite"):
			if gap < 13.0 and who is Player:
				prey = who
				Game.message.emit("The bear stands up. It has seen you.")
				return
		elif gap < KINDS[kind].wary * (who.stealth() if who is Player else 0.45):
			startle(who.global_position)
			return
	if randf() < 0.55:
		_speed = 0.0
		return
	_speed = KINDS[kind].walk
	_heading = Vector2(home_s + randf_range(-25, 25) - _s, home_d + randf_range(-14, 14) - _d).normalized()


func _raid() -> void:
	var gap := Vector2(prey.station - _s, prey.lateral - _d)
	_heading = gap.normalized()
	_speed = KINDS[kind].run
	if gap.length() < 2.4:
		Game.robbed()
		_flee(gap)
	elif gap.length() > 140.0:
		queue_free()  # outrun


## Wolves circle before they close in. Fire keeps both wolves and bears off.
func _hunt(delta: float) -> void:
	var gap := Vector2(prey.station - _s, prey.lateral - _d)
	if not prey.visible or gap.length() > 95.0 or _near_fire(prey.global_position):
		prey = null
		_afraid = 5.0 if kind == "wolf" else 0.0
		_heading = -gap.normalized()
		return
	_heading = gap.normalized()
	_speed = KINDS[kind].run
	if kind == "wolf":
		_circling -= delta
		if gap.length() < 15.0 and _circling > 0.0:
			_heading = (_heading.rotated(PI / 2) + _heading * (gap.length() - 13.0) * 0.2).normalized()
			_speed = 3.0
	elif gap.length() > 34.0:
		prey = null  # a bear only wants you gone
		_timer = 0.0
		return
	if gap.length() < 1.7:
		Game.hurt(KINDS[kind].bite, "The " + KINDS[kind].name)
		_circling = randf_range(4.0, 7.0)
		if kind == "bear":
			prey = null
			_flee(gap)
		else:
			_s -= _heading.x * 3.0
			_d -= _heading.y * 3.0


func _near_fire(at: Vector3) -> bool:
	for fire: Node3D in get_tree().get_nodes_in_group("fires"):
		if fire.global_position.distance_to(at) < 15.0:
			return true
	return false


func startle(from: Vector3) -> void:
	if _dead or from.distance_to(global_position) > 75.0:
		return
	if kind == "bear" and _health > 1:
		return
	var sd := Trail.locate(from, _s)
	_flee(Vector2(sd[0] - _s, sd[1] - _d))


func _flee(threat: Vector2) -> void:
	_afraid = randf_range(5.0, 9.0)
	var away := -threat.normalized() if threat.length() > 0.1 else Vector2(0, signf(_d))
	_heading = (away + Vector2(randf_range(-0.5, 0.5), 0.35 * signf(_d))).normalized()


func hit() -> void:
	if _dead:
		return
	_health -= 1
	if kind == "bandit":
		Game.message.emit("The bandit is hit and runs for the hills.")
		_flee(Vector2.ZERO)
		return
	if _health > 0:
		if kind == "bear":
			prey = get_tree().get_first_node_in_group("explorer")
		return
	_dead = true
	_body.queue_free()
	Game.count(kind)
	var name_: String = KINDS[kind].name
	create_tween().tween_property(self, "rotation:z", PI / 2, 0.5)
	create_tween().tween_property(self, "global_position", world.spot(_s, _d) + Vector3(0, KINDS[kind].size.x * 0.3, 0), 0.4 if _height < 1.0 else 1.0)
	if KINDS[kind].food == 0 and KINDS[kind].hides == 0:
		return
	Game.message.emit("The %s is down. Walk over to it." % name_)
	var spot := Pickup.new()
	spot.text = "dress the %s" % name_ if KINDS[kind].hides > 0 else "pick up the %s" % name_
	spot.reach = 3.4
	spot.action = func() -> void:
		var got := {}
		for id: String in ["food", "hides"]:
			if KINDS[kind][id] > 0:
				got[id] = KINDS[kind][id]
		Game.message.emit("You carry off %s." % Game.gain(got))
		create_tween().tween_property(self, "scale", Vector3.ONE * 0.01, 0.6).finished.connect(queue_free)
	add_child(spot)
