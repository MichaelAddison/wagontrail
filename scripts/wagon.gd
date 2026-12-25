class_name Wagon
extends VehicleBody3D
## The covered wagon. Close up it is a physical vehicle with sprung wheels,
## pulled by the oxen. In long haul it is carried along the road instead, fast
## enough to cross a continent, while the calendar keeps pace.

const PACES := [
	{"name": "Easy", "speed": 1.6}, {"name": "Steady", "speed": 3.2}, {"name": "Brisk", "speed": 6.0}]
## At 120 m/s the 2,170 miles take about 8 hours of driving.
const HAUL_SPEED := 120.0
const HAUL_ACCEL := 14.0
const MAX_STEER := 0.5
const OXEN := [Vector3(-0.55, 0, -2.95), Vector3(0.55, 0, -2.95), Vector3(-0.55, 0, -5.0), Vector3(0.55, 0, -5.0)]
const WHEELS := {"WheelFL": "FrontLeft", "WheelFR": "FrontRight", "WheelRL": "RearLeft", "WheelRR": "RearRight"}

## Someone must hold the reins or the wagon stops.
var driven := true
var pace := 1
var station := 40.0
var lateral := 0.0
var hauling := false
var haul_speed := 0.0

var _oxen: Array = []
var _limbs: Array = []
var _phase := 0.0
var _wheel_meshes: Array = []
var _team := Node3D.new()

@onready var model: Node3D = $Model
@onready var lantern: OmniLight3D = $Lantern


func _ready() -> void:
	for part: String in WHEELS:
		var mesh: Node3D = model.find_child(part, true, false)
		mesh.reparent(get_node(WHEELS[part] as String), false)
		mesh.transform = Transform3D.IDENTITY
		_wheel_meshes.append(mesh)
	_team.position = Vector3(0, 0, -1.15)
	add_child(_team)
	for at: Vector3 in OXEN:
		var ox: Node3D = preload("res://assets/models/ox.glb").instantiate()
		_team.add_child(ox)
		ox.position = at - _team.position
		_oxen.append(ox)
		_limbs.append(Gait.limbs(ox))


func reset(s: float) -> void:
	hauling = false
	haul_speed = 0.0
	freeze = false
	station = s
	lateral = 0.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _on_road(s, 0.0, 0.35)


func speed() -> float:
	return haul_speed if hauling else linear_velocity.length()


## Where the driver sits.
func seat() -> Vector3:
	return to_global(Vector3(0, 1.0, -1.2))


func set_hauling(on: bool) -> void:
	if on == hauling or (on and (not driven or Game.broken)):
		return
	if on:
		haul_speed = maxf(linear_velocity.dot(-global_basis.z), 0.0)
		lateral = clampf(lateral, -3.0, 3.0)
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	else:
		var ahead := -global_basis.z
		global_transform = _on_road(station, lateral, 0.15)
		freeze = false
		linear_velocity = ahead * minf(haul_speed, 4.0)
		haul_speed = 0.0
	hauling = on


func _physics_process(delta: float) -> void:
	var gas := Input.get_axis("back", "forward") if driven and not Game.broken else 0.0
	var steer := Input.get_axis("right", "left") if driven else 0.0
	var before := station
	if hauling:
		_haul(delta, gas, steer)
	else:
		_drive(delta, gas, steer)
		var sd := Trail.locate(global_position, station)
		station = sd[0]
		lateral = sd[1]
	_animate(delta, before)


func _drive(delta: float, gas: float, steer: float) -> void:
	var v := linear_velocity.dot(-global_basis.z)
	var target: float = PACES[pace].speed * Game.WEATHER[Game.weather].speed * (gas if gas > 0.0 else gas * 0.35)
	# Rough ground beyond the ruts is slower.
	target *= lerpf(1.0, 0.55, smoothstep(4.0, 12.0, absf(lateral)))
	# VehicleBody3D pushes towards its +Z, and the model faces -Z.
	engine_force = 0.0 if gas == 0.0 else -clampf((target - v) * 2600.0, -5200.0, 5200.0)
	brake = 45.0 if gas == 0.0 else 0.0
	steering = move_toward(steering, steer * MAX_STEER, delta * 0.7)


func _haul(delta: float, gas: float, steer: float) -> void:
	var limit: float = HAUL_SPEED * Game.WEATHER[Game.weather].speed
	var rate := HAUL_ACCEL if gas > 0.0 else HAUL_ACCEL * 2.5
	haul_speed = move_toward(haul_speed, limit if gas > 0.0 else 0.0, rate * delta)
	station = minf(station + haul_speed * delta, Trail.length)
	lateral = clampf(lateral - steer * delta * 3.0, -3.0, 3.0)
	global_transform = global_transform.interpolate_with(_on_road(station, lateral, 0.0), 1.0 if haul_speed > 8.0 else 0.2)
	if haul_speed == 0.0 and gas <= 0.0:
		set_hauling(false)


## Pose on the road at (s, d), tilted to the slope under the axles.
func _on_road(s: float, d: float, lift: float) -> Transform3D:
	var front := Trail.place(s + 1.2, d)
	var rear := Trail.place(s - 1.2, d)
	var ahead := (front - rear).normalized()
	return Transform3D(Basis.looking_at(ahead), (front + rear) * 0.5 + Vector3(0, lift, 0))


func _animate(delta: float, before: float) -> void:
	var v := haul_speed if hauling else linear_velocity.dot(-global_basis.z)
	# Legs top out at a trot; at haul speed anything faster only flickers.
	_phase = fposmod(_phase + clampf(v, -2.0, 9.0) * delta * 2.1, TAU)
	var amount := clampf(absf(v) * 0.25, 0.0, 0.5)
	_team.rotation.y = lerp_angle(_team.rotation.y, steering * 0.45 if not hauling else 0.0, minf(delta * 4.0, 1.0))
	for i in _oxen.size():
		Gait.swing(_limbs[i], _phase + i * 1.3, amount)
		var ox: Node3D = _oxen[i]
		var ground := Trail.height_under(ox.global_position, station)
		ox.position.y = lerpf(ox.position.y, _team.to_local(Vector3(ox.global_position.x, ground, ox.global_position.z)).y, minf(delta * 12.0, 1.0))
	if hauling:
		for i in 4:
			_wheel_meshes[i].rotate_x(-(station - before) / (0.52 if i < 2 else 0.64))
	var h := Game.hour()
	lantern.light_energy = move_toward(lantern.light_energy, 2.2 if h < 6.0 or h > 18.8 else 0.0, delta)
