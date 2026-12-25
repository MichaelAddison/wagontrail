extends Node3D
## Animals and bandits. They live in trail coordinates, so they need no
## pathfinding and are untouched when the scene is recentred.

const KINDS := {
	"bison": {"walk": 0.7, "run": 7.0, "size": Vector3(1.0, 1.9, 2.6), "food": 180, "wary": 11.0, "health": 2},
	"pronghorn": {"walk": 0.9, "run": 11.0, "size": Vector3(0.6, 1.4, 1.5), "food": 45, "wary": 22.0, "health": 1},
	"bandit": {"walk": 1.5, "run": 4.6, "size": Vector3(0.7, 1.8, 0.6), "food": 0, "wary": 0.0, "health": 1},
}

var kind := "pronghorn"
var home_s := 0.0
var home_d := 20.0
var world: World
## Set for bandits: the wagon they are after.
var prey: Wagon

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


func _ready() -> void:
	add_to_group("creatures")
	var model: Node3D = load("res://assets/models/%s.glb" % kind).instantiate()
	add_child(model)
	_limbs = Gait.limbs(model)
	_s = home_s
	_d = home_d
	_health = KINDS[kind].health
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.collision_layer = 0b1000
	body.collision_mask = 0
	body.set_meta("creature", self)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = KINDS[kind].size
	shape.position.y = KINDS[kind].size.y * 0.5
	body.add_child(shape)
	add_child(body)
	_timer = randf() * 4.0
	global_position = Trail.place(_s, _d)


func _process(delta: float) -> void:
	if _dead:
		return
	_afraid = maxf(_afraid - delta, 0.0)
	_timer -= delta
	if prey and _afraid == 0.0:
		_raid()
	elif _afraid > 0.0:
		_speed = KINDS[kind].run
	elif _timer <= 0.0:
		_wander()
	var step := _heading * _speed * delta
	_s = clampf(_s + step.x, 0.0, Trail.length)
	_d = clampf(_d + step.y, -52.0, 52.0)
	if prey and _afraid > 0.0 and absf(_d) > 50.0:
		queue_free()  # got away
		return
	global_position = Trail.place(_s, _d)
	if _speed > 0.05:
		rotation.y = lerp_angle(rotation.y, Trail.yaw(_s) - atan2(_heading.y, _heading.x), minf(delta * 5.0, 1.0))
	_phase += _speed * delta * (1.6 if _speed > 3.0 else 3.0)
	Gait.swing(_limbs, _phase, clampf(_speed * 0.3, 0.0, 0.6))


func _wander() -> void:
	_timer = randf_range(3.0, 9.0)
	_speed = 0.0 if randf() < 0.55 else KINDS[kind].walk
	var target := Vector2(home_s + randf_range(-25, 25) - _s, home_d + randf_range(-8, 8) - _d)
	_heading = target.normalized()
	for who: Node3D in get_tree().get_nodes_in_group("people"):
		if who.visible and who.global_position.distance_to(global_position) < KINDS[kind].wary:
			startle(who.global_position)


func _raid() -> void:
	var gap := Vector2(prey.station - _s, prey.lateral - _d)
	_heading = gap.normalized()
	_speed = KINDS[kind].run
	if gap.length() < 2.4:
		Game.robbed()
		_flee(gap)
	elif gap.length() > 140.0:
		queue_free()  # outrun


func startle(from: Vector3) -> void:
	if _dead or from.distance_to(global_position) > 60.0:
		return
	var sd := Trail.locate(from, _s)
	_flee(Vector2(sd[0] - _s, sd[1] - _d))


func _flee(threat: Vector2) -> void:
	_afraid = 9.0
	_heading = Vector2(-signf(threat.x) * 0.5, signf(_d) if absf(_d) > 1.0 else 1.0).normalized()


func hit() -> void:
	if _dead:
		return
	_health -= 1
	if _health > 0:
		return
	if kind == "bandit":
		Game.message.emit("The bandit is hit and runs for the hills.")
		_flee(Vector2.ZERO)
		return
	_dead = true
	create_tween().tween_property(self, "rotation:z", PI / 2, 0.5)
	# One party can only carry so much from a kill, as in the diaries.
	var meat := mini(KINDS[kind].food, 100)
	Game.find("food", meat, "You carry %d lb of %s back to the wagon." % [meat, kind])
