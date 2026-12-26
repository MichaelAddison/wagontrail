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
## 500 mph, for development. See Main._dev_input().
const RUSH_SPEED := 223.52
const RUSH_ACCEL := 60.0
const MAX_STEER := 0.5
## Left to themselves, the oxen turn back this far from the road.
const EDGE := 24.0
const OXEN := [Vector3(-0.55, 0, -3.3), Vector3(0.55, 0, -3.3), Vector3(-0.55, 0, -6.0), Vector3(0.55, 0, -6.0)]
const OX_MODELS := [preload("res://assets/models/ox.glb"), preload("res://assets/models/ox_dun.glb")]
## Who sits at Seat1 to Seat4 in the model: the driver and a passenger in
## front, two on the tailgate. The order matches Game.party.
const RIDERS := [preload("res://assets/models/rider_1.glb"), preload("res://assets/models/rider_2.glb"),
	preload("res://assets/models/rider_3.glb"), preload("res://assets/models/rider_4.glb")]
const HANDS := [Vector3(-0.17, 0.28, -0.38), Vector3(0.17, 0.28, -0.38)]
const WHEELS := {"WheelFL": "FrontLeft", "WheelFR": "FrontRight", "WheelRL": "RearLeft", "WheelRR": "RearRight"}

## With someone at the reins the oxen walk on by themselves. Without, they stop.
var driven := true
var world: World
## The driver has called the team to a stop.
var halted := false
## False while the driver is off exploring on foot.
var driver_aboard := true
## While camped, everyone is at the fire.
var camped := false
## In long haul, pull up at this station. Negative for nowhere.
var halt_at := -1.0
var pace := 1
var station := 40.0
var lateral := 0.0
var hauling := false
var haul_speed := 0.0
## Long haul at RUSH_SPEED, whatever the weather. Ends with the long haul.
var rushing := false

var _easing := false  # slowing out of long haul
var _oxen: Array = []
var _limbs: Array = []
var _phase := 0.0
var _wheel_meshes: Array = []
var _team := Node3D.new()
var _heads: Array = []
var _seats: Array = []
var _riders: Array = []
var _reins: Array = []
var _time := 0.0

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
	(model.find_child("Harness", true, false) as Node3D).reparent(_team)
	for i in OXEN.size():
		var ox: Node3D = OX_MODELS[0 if i in [0, 3] else 1].instantiate()
		_team.add_child(ox)
		ox.position = OXEN[i] - _team.position
		_oxen.append(ox)
		_limbs.append(Gait.limbs(ox))
		_heads.append(ox.find_child("Head", true, false))
	for i in RIDERS.size():
		var rider: Node3D = RIDERS[i].instantiate()
		_seats.append(model.find_child("Seat%d" % (i + 1), true, false))
		_seats[i].add_child(rider)
		_riders.append(rider)
	for i in 2:
		var rein := MeshInstance3D.new()
		rein.mesh = BoxMesh.new()
		rein.mesh.size = Vector3(0.018, 0.018, 1.0)
		rein.material_override = StandardMaterial3D.new()
		rein.material_override.albedo_color = Color("4a3325")
		add_child(rein)
		_reins.append(rein)


func reset(s: float) -> void:
	hauling = false
	rushing = false
	halt_at = -1.0
	haul_speed = 0.0
	freeze = false
	station = s
	lateral = 0.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_put(_on_road(s, 0.0, 0.35))


func speed() -> float:
	return haul_speed if hauling else linear_velocity.length()


## Starts long haul, or slows gently out of it. Asking again changes your mind.
func toggle_haul() -> void:
	if hauling:
		_easing = not _easing
	else:
		halted = false
		set_hauling(true)


## Starts long haul at RUSH_SPEED, or slows out of it.
func toggle_rush() -> void:
	if rushing:
		_easing = not _easing
		return
	halted = false
	set_hauling(true)
	_easing = false
	rushing = hauling


## Switches at once. Events and arrivals use this.
func set_hauling(on: bool) -> void:
	if on == hauling or (on and (not driven or Game.broken)):
		return
	_easing = false
	halt_at = -1.0
	if on:
		haul_speed = maxf(linear_velocity.dot(-global_basis.z), 0.0)
		lateral = clampf(lateral, -3.0, 3.0)
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	else:
		if world:
			world.make_ready(station)
		var ahead := -global_basis.z
		_put(_on_road(station, lateral, 0.15))
		freeze = false
		linear_velocity = ahead * minf(haul_speed, 4.0)
		haul_speed = 0.0
		rushing = false
	hauling = on


func _physics_process(delta: float) -> void:
	var gas := 0.0
	if driven and not Game.broken:
		gas = -1.0 if Input.is_action_pressed("back") else (0.0 if halted else 1.0)
	var steer := Input.get_axis("right", "left") if driven else 0.0
	if gas > 0.0 and not hauling:
		steer = _keep_near_road(steer)
	var before := station
	if hauling:
		_haul(delta, gas, steer)
	else:
		_drive(delta, gas, steer)
		var sd := Trail.locate(global_position, station)
		station = sd[0]
		lateral = sd[1]
	_animate(delta, before)


## Turns the team back towards the road at the edge of the strip, whichever way
## they are headed. The driver can still steer along the edge or back.
func _keep_near_road(steer: float) -> float:
	if absf(lateral) < EDGE:
		return steer
	var home := to_local(Trail.place(station, 0.0))
	var turn := atan2(-home.x, -home.z)  # left is positive, 0 is straight at the road
	return steer if absf(turn) < 1.1 else signf(turn)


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
	var limit: float = RUSH_SPEED if rushing else HAUL_SPEED * Game.WEATHER[Game.weather].speed
	var accel := RUSH_ACCEL if rushing else HAUL_ACCEL
	if gas <= 0.0:
		limit = 0.0
	elif _easing:
		limit = PACES[pace].speed
	if halt_at >= 0.0:
		limit = minf(limit, sqrt(2.0 * HAUL_ACCEL * 1.6 * maxf(halt_at - station, 0.0)) + 0.6)
		if station > halt_at - 1.5:
			halted = true
			set_hauling(false)
			return
	haul_speed = move_toward(haul_speed, limit, (accel if haul_speed < limit else accel * 2.5) * delta)
	station = minf(station + haul_speed * delta, Trail.length)
	lateral = clampf(lateral - steer * delta * 3.0, -3.0, 3.0)
	global_transform = global_transform.interpolate_with(_on_road(station, lateral, 0.0), 1.0 if haul_speed > 8.0 else 0.2)
	if is_equal_approx(haul_speed, limit) and (gas <= 0.0 or _easing):
		set_hauling(false)


## Moves the wagon at once. Without the update, a move made by a key press or a
## click is undone by the physics engine, which still has the old position.
func _put(where: Transform3D) -> void:
	global_transform = where
	force_update_transform()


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
		_heads[i].rotation.x = sin(_phase * 2.0 + i * 1.3) * amount * 0.14
		var ground := Trail.height_under(ox.global_position, station)
		ox.position.y = lerpf(ox.position.y, _team.to_local(Vector3(ox.global_position.x, ground, ox.global_position.z)).y, minf(delta * 12.0, 1.0))
	_animate_riders(delta, clampf(absf(v) / 3.0, 0.0, 1.0))
	if hauling:
		for i in 4:
			_wheel_meshes[i].rotate_x(-(station - before) / (0.52 if i < 2 else 0.64))
	var h := Game.hour()
	lantern.light_energy = move_toward(lantern.light_energy, 2.2 if h < 6.0 or h > 18.8 else 0.0, delta)


## Seated people sway with the road and look about them.
func _animate_riders(delta: float, motion: float) -> void:
	_time += delta
	var seat := 0
	var driver: Node3D = _riders[0]
	for i in _riders.size():
		var rider: Node3D = _riders[i]
		rider.visible = i < Game.party.size() and Game.party[i].health > 0.0 and not camped
		if rider.visible:  # everyone moves up a seat when somebody is lost
			var at: Node = _seats[seat]
			if rider.get_parent() != at:
				rider.reparent(at, false)
			if seat == 0:
				driver = rider
				rider.visible = driver_aboard
			seat += 1
		var beat := _time * 2.4 + i * 1.9
		rider.rotation = Vector3(sin(beat * 0.8) * 0.025, 0.0, sin(beat) * 0.035) * motion
		rider.position.y = absf(sin(beat * 1.6)) * 0.012 * motion
		var head: Node3D = rider.find_child("Head", true, false)
		head.rotation.y = sin(_time * 0.31 + i * 2.1) * sin(_time * 0.13 + i) * 0.7
	for i in 2:
		_reins[i].visible = driver.visible
		var hand := to_local(driver.to_global(HANDS[i]))
		var bit := to_local(_heads[i].to_global(Vector3(0.1 if i == 0 else -0.1, 0.0, -0.3)))
		_reins[i].transform = Transform3D(Basis.looking_at(bit - hand) * Basis.from_scale(Vector3(1, 1, hand.distance_to(bit))), (hand + bit) * 0.5)
