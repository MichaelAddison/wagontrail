class_name Main
extends Node3D
## Ties the journey together: who is being played, and what each key does.

const Creature := preload("res://scripts/creature.gd")
## One real second is one game minute when not in long haul.
const DAYS_PER_SECOND := 1.0 / 1440.0

var on_foot := false
var playing := false
var _fort := {}
var _saved_at := "independence"

@onready var world: World = $World
@onready var wagon: Wagon = $Wagon
@onready var player: Player = $Player
@onready var camera: CameraRig = $Camera
@onready var daylight: Daylight = $Daylight
@onready var hud: Hud = $Hud


func _ready() -> void:
	player.camera = camera
	wagon.add_to_group("people")
	player.add_to_group("people")
	world.recentred.connect(_on_recentred)
	Game.halted.connect(_on_halted)
	Game.bandits_spotted.connect(_spawn_bandits)
	Game.journey_ended.connect(_on_ended)
	hud.begin.connect(_on_begin)
	hud.store_closed.connect(resume)
	go_to(Game.station)
	hud.show_title()


## Puts the wagon on the road at station s. Also used by tests and tools.
func go_to(s: float) -> void:
	Game.station = s
	world.reset(s)
	wagon.reset(s)
	_board()
	camera.snap()
	daylight.snap()


func resume() -> void:
	playing = true
	hud.crosshair.visible = on_foot
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_begin(load_saved: bool) -> void:
	if load_saved and Game.load_save():
		go_to(Game.station)
		resume()
		return
	Game.reset()
	go_to(Game.station)
	hud.show_store("Independence Outfitters", 1.0)


func _process(delta: float) -> void:
	Game.station = wagon.station
	world.recentre_if_needed(wagon.global_position)
	world.update(wagon.station)
	camera.station = wagon.station
	camera.update(delta)
	daylight.update(delta, camera)
	hud.refresh(wagon)
	hud.prompt.text = _prompt() if playing else ""


func _physics_process(delta: float) -> void:
	wagon.driven = playing and not on_foot
	player.set_physics_process(playing and on_foot)
	if not playing:
		return
	# In long haul the calendar follows the odometer, otherwise the clock.
	Game.pass_time(maxf(DAYS_PER_SECOND * delta, wagon.haul_speed * delta / Game.METRES_PER_DAY))
	_check_places()
	if wagon.station >= Trail.length - 60.0:
		Game.arrive()


func _check_places() -> void:
	_fort = {}
	for m: Dictionary in Trail.landmarks:
		var gap := absf(m.station - wagon.station)
		if m.id.begins_with("fort_") and gap < 90.0:
			_fort = m
		if gap < 200.0 and _saved_at != m.id:
			_saved_at = m.id
			Game.message.emit("You have reached %s." % m.name)
			Game.save()
			if m.id.begins_with("fort_"):
				wagon.set_hauling(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not playing:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed("mount"):
		if on_foot:
			if player.global_position.distance_to(wagon.global_position) < 5.0:
				_board()
		elif wagon.speed() < 2.0:
			_step_down()
		else:
			Game.message.emit("Stop the wagon before climbing down.")
	elif event.is_action_pressed("long_haul"):
		wagon.set_hauling(not wagon.hauling)
	elif event.is_action_pressed("sprint") and not on_foot:
		wagon.pace = (wagon.pace + 1) % Wagon.PACES.size()
		Game.message.emit("Pace: %s" % Wagon.PACES[wagon.pace].name)
	elif event.is_action_pressed("repair"):
		Game.repair()
	elif event.is_action_pressed("treat"):
		Game.treat()
	elif event.is_action_pressed("save_game"):
		Game.save()
		Game.message.emit("Journey saved.")
	elif event.is_action_pressed("trade") and not _fort.is_empty():
		playing = false
		hud.show_store(_fort.name, 1.0 + 1.2 * wagon.station / Trail.length)
	elif event.is_action_pressed("shoot") and on_foot:
		player.shoot()
	elif event.is_action_pressed("interact") and on_foot:
		var item := _nearest_pickup()
		if item:
			item.take()


func _board() -> void:
	on_foot = false
	player.hide()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	camera.target = wagon
	camera.follow_yaw = true
	camera.height = 2.2
	camera.distance = 11.0
	camera.yaw = 0.0
	hud.crosshair.hide()


func _step_down() -> void:
	wagon.set_hauling(false)
	on_foot = true
	player.station = wagon.station
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.global_position = wagon.to_global(Vector3(-2.2, 0, -0.8))
	player.global_position.y = Trail.height_under(player.global_position, wagon.station) + 0.4
	player.velocity = Vector3.ZERO
	player.show()
	camera.yaw += wagon.global_rotation.y
	camera.target = player
	camera.follow_yaw = false
	camera.height = 1.5
	camera.distance = 4.2
	hud.crosshair.show()


func _nearest_pickup() -> Node3D:
	var best: Node3D = null
	var reach := 2.8
	for item: Node3D in get_tree().get_nodes_in_group("pickups"):
		var gap := item.global_position.distance_to(player.global_position)
		if gap < reach:
			reach = gap
			best = item
	return best


func _prompt() -> String:
	if Game.broken:
		return "R  repair the broken wheel"
	if on_foot:
		var item := _nearest_pickup()
		if item:
			return "F  %s" % item.prompt()
		return "E  climb aboard" if player.global_position.distance_to(wagon.global_position) < 5.0 else ""
	if not _fort.is_empty():
		return "B  trade at %s" % _fort.name
	if wagon.hauling:
		return "Long haul  %.0f mph   hold W to keep going" % (wagon.haul_speed * 2.237)
	return "T  long haul" if wagon.speed() > 1.0 else ""


func _spawn_bandits() -> void:
	for i in 3:
		var bandit := Creature.new()
		bandit.kind = "bandit"
		bandit.home_s = minf(wagon.station + 45.0 + i * 5.0, Trail.length)
		bandit.home_d = 30.0 if i % 2 else -30.0
		bandit.prey = wagon
		bandit.world = world
		world.add_child(bandit)


func _on_halted(_reason: String) -> void:
	wagon.set_hauling(false)


func _on_recentred(offset: Vector3) -> void:
	wagon.global_position += offset
	player.global_position += offset
	camera.shift(offset)


func _on_ended(won: bool) -> void:
	playing = false
	wagon.set_hauling(false)
	hud.show_ending(won)
