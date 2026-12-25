class_name Player
extends CharacterBody3D
## A settler on foot, free to roam the strip of land beside the trail.

const WALK := 3.4
const RUN := 6.5
const JUMP := 4.6
## The explorable strip, in metres either side of the road.
const LEASH := 30.0

var station := 0.0
var camera: Camera3D
var _phase := 0.0
var _limbs := {}
var _reload := 0.0

@onready var model: Node3D = $Model


func _ready() -> void:
	_limbs = Gait.limbs(model)


func _physics_process(delta: float) -> void:
	var stick := Input.get_vector("left", "right", "forward", "back")
	var view := Basis(Vector3.UP, camera.global_rotation.y)
	var want := view * Vector3(stick.x, 0, stick.y) * (RUN if Input.is_action_pressed("sprint") else WALK)
	velocity.x = move_toward(velocity.x, want.x, delta * 30.0)
	velocity.z = move_toward(velocity.z, want.z, delta * 30.0)
	velocity.y -= 9.8 * delta
	if is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP
	_stay_close(delta)
	move_and_slide()
	var ground := Trail.height_under(global_position, station)
	if global_position.y < ground - 1.5:  # never fall through the world
		global_position.y = ground + 0.5
		velocity.y = 0.0
	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.3:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-flat.x, -flat.y), minf(delta * 10.0, 1.0))
	_phase += flat.length() * delta * 2.4
	Gait.swing(_limbs, _phase, clampf(flat.length() * 0.14, 0.0, 0.7))
	_reload = maxf(_reload - delta, 0.0)


## Turns the player back at the edge of the strip, gently at first.
func _stay_close(delta: float) -> void:
	var sd := Trail.locate(global_position, station)
	station = sd[0]
	var over := absf(sd[1]) - LEASH
	if over > -3.0:
		var t := Trail.direction(station)
		var outward := Vector3(t.y, 0, t.x) * signf(sd[1])
		var push := velocity.dot(outward)
		if push > 0.0:
			velocity -= outward * push * clampf((over + 3.0) / 3.0, 0.0, 1.0)
		if over > 0.0:
			velocity -= outward * over * 12.0 * delta


func shoot() -> void:
	if _reload > 0.0:
		return
	if Game.supplies.ammunition <= 0:
		Game.message.emit("Click. No ammunition.")
		return
	Game.supplies.ammunition -= 1
	_reload = 1.4
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - camera.global_basis.z * 160.0, 0b1001, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	get_tree().call_group("creatures", "startle", global_position)
	if hit and hit.collider.has_meta("creature"):
		hit.collider.get_meta("creature").hit()
