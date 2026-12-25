class_name Player
extends CharacterBody3D
## A settler on foot, free to roam the land beside the trail.

const WALK := 3.4
const RUN := 6.8
const SNEAK := 1.5
const JUMP := 4.6
## The explorable strip, in metres either side of the road.
const LEASH := 150.0
## How far along the road you may go from the wagon.
const TETHER := 600.0
const MODELS := ["settler", "walker_2", "walker_3", "walker_4"]

var station := 0.0
var lateral := 0.0
var tether := 0.0  # the wagon's station
var camera: CameraRig
var world: World
var sneaking := false
var aiming := false

var _phase := 0.0
var _limbs := {}
var _reload := 0.0
var _person := -1
var _warned := 0.0
var _rifle: Node3D
var _lantern := OmniLight3D.new()
var _flash := OmniLight3D.new()

@onready var model: Node3D = $Model


func _ready() -> void:
	add_to_group("explorer")
	_rifle = load("res://assets/models/rifle.glb").instantiate()
	add_child(_rifle)
	_lantern.light_color = Color(1.0, 0.74, 0.42)
	_lantern.omni_range = 17.0
	_lantern.light_energy = 2.4
	_lantern.shadow_enabled = true
	_lantern.position = Vector3(-0.5, 1.2, -0.5)
	_lantern.hide()
	add_child(_lantern)
	_flash.light_color = Color(1.0, 0.8, 0.5)
	_flash.omni_range = 14.0
	_flash.light_energy = 0.0
	add_child(_flash)
	become(0)
	_rifle.position.y = 1.1


## Whoever leads the party is the one who gets down to explore.
func become(person: int) -> void:
	if person == _person:
		return
	_person = person
	var turn := model.rotation.y
	model.free()
	model = load("res://assets/models/%s.glb" % MODELS[person]).instantiate()
	add_child(model)
	model.rotation.y = turn
	_limbs = Gait.limbs(model)


## How noticeable you are to animals, as a share of their usual wariness.
func stealth() -> float:
	var pace := Vector2(velocity.x, velocity.z).length()
	return (0.32 if sneaking else 1.0) * (0.7 if pace < 0.3 else 1.25 if pace > 5.0 else 1.0)


func toggle_lantern() -> void:
	_lantern.visible = not _lantern.visible


func _physics_process(delta: float) -> void:
	var stick := Input.get_vector("left", "right", "forward", "back")
	var view := Basis(Vector3.UP, camera.global_rotation.y)
	aiming = Input.is_action_pressed("aim")
	if Input.is_action_pressed("sprint") and stick.length() > 0.1 and not aiming:
		sneaking = false
	var pace := SNEAK if sneaking or aiming else RUN if Input.is_action_pressed("sprint") else WALK
	var want := view * Vector3(stick.x, 0, stick.y) * pace
	velocity.x = move_toward(velocity.x, want.x, delta * 30.0)
	velocity.z = move_toward(velocity.z, want.z, delta * 30.0)
	velocity.y -= 9.8 * delta
	if is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP
		sneaking = false
	_stay_close(delta)
	move_and_slide()
	var ground := world.spot(station, lateral).y
	if global_position.y < ground - 1.5:  # never fall through the world
		global_position.y = ground + 0.5
		velocity.y = 0.0
	_pose(delta)


func _pose(delta: float) -> void:
	var flat := Vector2(velocity.x, velocity.z)
	if aiming:
		model.rotation.y = lerp_angle(model.rotation.y, camera.global_rotation.y, minf(delta * 16.0, 1.0))
	elif flat.length() > 0.3:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-flat.x, -flat.y), minf(delta * 10.0, 1.0))
	_phase += flat.length() * delta * (3.4 if sneaking else 2.4)
	Gait.swing(_limbs, _phase, clampf(flat.length() * (0.2 if sneaking else 0.14), 0.0, 0.7))
	model.scale.y = move_toward(model.scale.y, 0.76 if sneaking else 1.0, delta * 1.6)
	var turn := Basis(Vector3.UP, model.rotation.y)
	if aiming:
		_limbs.ArmL.rotation.x = 1.45
		_limbs.ArmR.rotation.x = 1.25
		_rifle.transform = Transform3D(turn * Basis(Vector3.RIGHT, camera.pitch), turn * Vector3(0.14, 1.42 * model.scale.y, -0.32))
	else:  # slung across the back
		_rifle.transform = Transform3D(turn * Basis(Vector3.BACK, 0.6) * Basis(Vector3.RIGHT, PI / 2), turn * Vector3(0.05, 1.12 * model.scale.y, 0.2))
	_flash.position = turn * Vector3(0.14, 1.45, -1.4)
	_flash.light_energy = move_toward(_flash.light_energy, 0.0, delta * 50.0)
	_reload = maxf(_reload - delta, 0.0)
	_warned = maxf(_warned - delta, 0.0)


## Turns the player back at the edge of the land, gently at first.
func _stay_close(delta: float) -> void:
	var sd := Trail.locate(global_position, station)
	station = sd[0]
	lateral = sd[1]
	var t := Trail.direction(station)
	_hold(absf(lateral) - LEASH, Vector3(t.y, 0, t.x) * signf(lateral), delta)
	var strayed := station - tether
	_hold(absf(strayed) - TETHER, Vector3(t.x, 0, -t.y) * signf(strayed), delta)


func _hold(over: float, outward: Vector3, delta: float) -> void:
	if over < -5.0:
		return
	var push := velocity.dot(outward)
	if push > 0.0:
		velocity -= outward * push * clampf((over + 5.0) / 5.0, 0.0, 1.0)
		if over > -1.0 and _warned == 0.0:
			_warned = 20.0
			Game.message.emit("Any further and you would lose sight of the others.")
	if over > 0.0:
		velocity -= outward * over * 12.0 * delta


func shoot() -> void:
	if _reload > 0.0:
		return
	if Game.supplies.ammunition <= 0:
		Game.message.emit("Click. No ammunition.")
		return
	Game.supplies.ammunition -= 1
	_reload = 1.2
	_flash.light_energy = 6.0
	var from := camera.global_position
	var aim := -camera.global_basis.z
	if not aiming:  # from the hip
		aim = (aim + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.02).normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + aim * 180.0, 0b1001, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	camera.pitch += 0.035
	get_tree().call_group("creatures", "startle", global_position)
	if hit and hit.collider.has_meta("creature"):
		hit.collider.get_meta("creature").hit()
