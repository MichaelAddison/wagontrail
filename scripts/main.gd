class_name Main
extends Node3D
## Ties the journey together: who is being played, and what each key does.

const Creature := preload("res://scripts/creature.gd")
## One real second is one game minute when not in long haul.
const DAYS_PER_SECOND := 1.0 / 1440.0
## In long haul, how far ahead the party calls out a place worth stopping for.
const CALL_OUT := 1500.0
const LAST_CALL := 420.0
const CAMP_WOOD := 2
const DEV_JUMP := 50.0 * Trail.MILE

var on_foot := false
var playing := false
var camp: Camp
var camping := false
var dog := Dog.new()

var _fort := {}
var _climbing_down := false  # as soon as the wagon has stopped
var _saved_at := "independence"
var _offered := {}           # the place just called out, in long haul
var _look := 0.0             # seconds until the next look around
var _called := {}            # places already called out this session
var _wolves := 60.0          # seconds alone in the dark before they come
var _sleep := 0.0            # days of sleep still to pass at the fire
var _said := 0

@onready var world: World = $World
@onready var wagon: Wagon = $Wagon
@onready var player: Player = $Player
@onready var camera: CameraRig = $Camera
@onready var daylight: Daylight = $Daylight
@onready var hud: Hud = $Hud


func _ready() -> void:
	world.tell = tell
	world.rest = rest
	world.survey = survey
	player.camera = camera
	player.world = world
	camera.world = world
	wagon.world = world
	dog.world = world
	dog.player = player
	dog.wagon = wagon
	add_child(dog)
	wagon.add_to_group("people")
	player.add_to_group("people")
	world.recentred.connect(_on_recentred)
	Game.halted.connect(_on_halted)
	Game.bandits_spotted.connect(_spawn_bandits)
	Game.journey_ended.connect(_on_ended)
	Game.fainted.connect(_on_fainted)
	Game.hurt_by.connect(func(_cause: String) -> void: hud.flash())
	hud.begin.connect(_on_begin)
	hud.store_closed.connect(resume)
	go_to(Game.station)
	hud.show_title()


## Puts the wagon on the road at station s. Also used by tests and tools.
func go_to(s: float) -> void:
	Game.station = s
	camping = false
	_sleep = 0.0
	_offered = {}
	wagon.camped = false
	world.reset(s)
	wagon.reset(s)
	_board()
	dog.come(wagon.to_global(Vector3(2.6, 0, -1)), s)
	camera.snap()
	daylight.snap()


func resume() -> void:
	if Game.over:
		return
	playing = true
	hud.crosshair.visible = on_foot
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_begin(load_saved: bool) -> void:
	_called = {}
	if load_saved and Game.load_save():
		go_to(Game.station)
		resume()
		return
	Game.reset()
	go_to(Game.station)
	hud.show_store("Independence Outfitters", 1.0)


## Where the land has to be ready, and in most detail.
func focus() -> Node3D:
	return player if on_foot else wagon


func _process(delta: float) -> void:
	Game.station = wagon.station
	var who := focus()
	world.recentre_if_needed(who.global_position)
	world.update(who.station, wagon.hauling)
	world.meadow.update(delta, who.station, who.lateral, wagon.hauling)
	if camping:
		camera.yaw += delta * 0.05
		_sleep_on(delta)
	elif is_instance_valid(camp) and absf(camp.s - wagon.station) > 400.0:
		camp.queue_free()
	dog.on_foot = on_foot
	if camping:
		dog.hide()
	dog.set_process(not camping)
	camera.station = who.station
	camera.aiming = playing and on_foot and player.aiming
	camera.update(delta)
	daylight.update(delta, camera)
	hud.refresh(wagon)
	hud.prompt.text = _prompt() if playing else ""
	hud.compass.visible = playing and on_foot
	if hud.compass.visible:
		hud.compass.show_marks(player.global_position, camera.global_rotation.y, _marks())


func _physics_process(delta: float) -> void:
	wagon.driven = playing and not on_foot
	player.set_physics_process(playing and on_foot)
	if not playing:
		return
	if _climbing_down:
		_climbing_down = wagon.halted
		if _climbing_down and wagon.speed() < 0.5:
			_step_down()
	# In long haul the calendar follows the odometer, otherwise the clock.
	Game.pass_time(maxf(DAYS_PER_SECOND * delta, wagon.haul_speed * delta / Game.METRES_PER_DAY))
	_check_places()
	_look -= delta
	if _look <= 0.0:
		_look = 0.4
		_look_around()
	if on_foot:
		_listen_for_wolves(delta)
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


# --- places off the road ----------------------------------------------------

func _look_around() -> void:
	if on_foot:
		for site: Dictionary in Sites.between(player.station - 140.0, player.station + 140.0):
			var gap := Vector2(site.s - player.station, site.d - player.lateral).length()
			if gap < 130.0:
				Game.spotted[site.id] = true
			if gap < site.pad + 7.0 and not Game.visited.has(site.id):
				Game.visited[site.id] = site.kind
				Game.message.emit("You have found a place: %s." % site.name.to_lower())
		return
	var s := wagon.station
	if not wagon.hauling:
		_offered = {}
		for site: Dictionary in Sites.between(s - 20.0, s + 150.0):
			if not Game.spotted.has(site.id):
				Game.spotted[site.id] = true
				_call_out(site, "E to climb down.")
		return
	if not _offered.is_empty() and _offered.s - s < LAST_CALL and wagon.halt_at < 0.0:
		_offered = {}
	for site: Dictionary in Sites.between(s + LAST_CALL + 300.0, s + CALL_OUT):
		if site.beacon and not Game.visited.has(site.id) and not _called.has(site.id):
			_called[site.id] = true
			_offered = site
			Game.spotted[site.id] = true
			_call_out(site, "Space to stop there.")


func _call_out(site: Dictionary, how: String) -> void:
	var others := Game.alive().slice(1)
	var line := "%s, off to the %s." % [Story.SIGHTS[site.kind], "right" if site.d > 0.0 else "left"]
	if others.is_empty():
		Game.message.emit("You notice %s %s" % [line, how])
	else:
		Game.message.emit("%s: \"I can see %s\"  %s" % [others[randi() % others.size()].name, line, how])


## What the compass shows: the wagon, noticed places, and the way west.
func _marks() -> Array:
	var out := [[wagon.global_position, "Wagon", Color("ffb066")]]
	for site: Dictionary in Sites.between(player.station - 700.0, player.station + 700.0):
		if Game.spotted.has(site.id):
			out.append([world.spot(site.s, site.d), site.name, Color("d8ecc8") if Game.visited.has(site.id) else Color("fff0a8")])
	var next := Trail.next_landmark(player.station)
	out.append([Trail.to_local(next.x, next.y, 0.0), next.name, Color("e6cfae")])
	return out


func tell(title: String, text: String, options: Array) -> void:
	playing = false
	if options.is_empty():
		options = [["Go on", Callable()]]
	var wrapped := []
	for option: Array in options:
		wrapped.append([option[0], func() -> void:
			hud.close_panel()
			if option[1].is_valid():
				option[1].call()
			if not hud.panel_open() and not camping:
				resume()])
	hud.ask(title, text, wrapped)


## Lets hours pass behind a dark screen, then does what follows.
func rest(hours: float, action: Callable) -> void:
	playing = false
	await hud.fade(1.0, 0.7)
	Game.pass_time(hours / 24.0)
	if not Game.over:
		action.call()
		daylight.snap()
	await hud.fade(0.0, 1.0)
	if not hud.panel_open():
		resume()


## A long look round from high ground, noting every place within a few miles.
func survey(site: Dictionary) -> void:
	playing = false
	var seen := 0
	for other: Dictionary in Sites.between(site.s - 1500.0, site.s + 5000.0):
		if not Game.spotted.has(other.id):
			seen += 1
			Game.spotted[other.id] = true
	hud.crosshair.hide()
	var was := [camera.yaw, camera.pitch, camera.distance, camera.height]
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(camera, "distance", 11.0, 2.0)
	t.parallel().tween_property(camera, "height", 3.0, 2.0)
	t.parallel().tween_property(camera, "pitch", -0.06, 2.0)
	t.parallel().tween_property(camera, "yaw", was[0] + TAU, 11.0)
	t.tween_property(camera, "distance", was[2], 1.0)
	t.parallel().tween_property(camera, "height", was[3], 1.0)
	t.parallel().tween_property(camera, "pitch", was[1], 1.0)
	await t.finished
	camera.yaw = was[0]
	Game.comfort(2.0)
	Game.message.emit("You can see for miles. %s" % ("Nothing you had not noticed." if seen == 0 else "You pick out %d more place%s to look at along the road." % [seen, "" if seen == 1 else "s"]))
	resume()


# --- dangers ----------------------------------------------------------------

func _listen_for_wolves(delta: float) -> void:
	var h := Game.hour()
	if (h > 5.0 and h < 21.0) or player.global_position.distance_to(wagon.global_position) < 22.0:
		_wolves = maxf(_wolves, 35.0)
		return
	for fire: Node3D in get_tree().get_nodes_in_group("fires"):
		if fire.global_position.distance_to(player.global_position) < 20.0:
			return
	_wolves -= delta
	if _wolves > 0.0:
		return
	_wolves = randf_range(150.0, 260.0)
	Game.message.emit("Howling, and close. Get to the wagon, or a fire.")
	var side := 1.0 if player.lateral > 0.0 else -1.0
	for i in 2 if player.station < 600_000.0 else 3:
		_spawn("wolf", player.station + randf_range(-30, 30), player.lateral + side * (50.0 + i * 4.0), player)


func _spawn_bandits() -> void:
	for i in 3:
		_spawn("bandit", minf(wagon.station + 45.0 + i * 5.0, Trail.length), 30.0 if i % 2 else -30.0, wagon)


func _spawn(kind: String, s: float, d: float, prey: Node3D) -> Node3D:
	var creature := Creature.new()
	creature.kind = kind
	creature.home_s = s
	creature.home_d = clampf(d, -TerrainBuilder.STRIP, TerrainBuilder.STRIP)
	creature.prey = prey
	creature.world = world
	world.add_child(creature)
	return creature


func _on_fainted(cause: String) -> void:
	if not on_foot:
		return
	get_tree().call_group("creatures", "startle", player.global_position)
	var others := Game.alive().slice(1)
	await rest(9.0, func() -> void:
		if Game.alive().is_empty():
			return
		Game.alive()[0].health = maxf(Game.alive()[0].health, 25.0)
		_stand_by_wagon()
		Game.message.emit("%s got the better of you. %s" % [cause, "%s found you and carried you back." % others[0].name if not others.is_empty() else "You wake by the wagon, and do not remember the walk."]))


# --- camp -------------------------------------------------------------------

func make_camp() -> void:
	if Game.supplies.firewood < CAMP_WOOD:
		Game.message.emit("You need %s to make camp. Look under trees and by fallen logs." % Game.amount("firewood", CAMP_WOOD))
		return
	var at: Variant = _camp_ground()
	if at == null:
		Game.message.emit("There is no room for a camp here.")
		return
	Game.supplies.firewood -= CAMP_WOOD
	if is_instance_valid(camp):
		camp.queue_free()
	var sd := Trail.locate(at, player.station)
	camp = Camp.new()
	camp.world = world
	camp.s = sd[0]
	camp.d = sd[1]
	camp.position = world.spot(sd[0], sd[1]) - world.global_position
	world.add_child(camp)
	camping = true
	playing = false
	wagon.camped = true
	player.hide()
	camera.target = camp
	camera.height = 0.9
	camera.distance = 7.5
	camera.side = 0.0
	camera.pitch = -0.2
	camera.snap()
	_said = randi()
	_by_the_fire(_talk())


## Level, open ground beside the player, clear of the wagon and of places.
func _camp_ground() -> Variant:
	var space := get_world_3d().direct_space_state
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = SphereShape3D.new()
	room.shape.radius = 1.6
	room.collision_mask = 0b11
	for i in 24:
		var at := player.global_position + Vector3.FORWARD.rotated(Vector3.UP, camera.yaw + i * 0.9) * (4.0 + i * 0.35)
		var sd := Trail.locate(at, player.station)
		at = world.spot(sd[0], sd[1])
		if at.distance_to(wagon.global_position) < 9.0 or absf(sd[1]) > Player.LEASH:
			continue
		if Sites.between(sd[0] - 40.0, sd[0] + 40.0).any(func(site: Dictionary) -> bool: return Vector2(site.s - sd[0], site.d - sd[1]).length() < site.pad + 5.0):
			continue
		var steep := 0.0
		for side: Vector2 in [Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
			steep = maxf(steep, absf(world.spot(sd[0] + side.x, sd[1] + side.y).y - at.y))
		room.transform.origin = at + Vector3(0, 3.0, 0)
		if steep < 1.1 and space.intersect_shape(room, 1).is_empty():
			return at
	return null


func _talk() -> String:
	for i in Story.TALK.size():
		var line: Array = Story.TALK[(_said + i) % Story.TALK.size()]
		if Game.party[line[0]].health > 0.0:
			_said += i + 1
			return "%s: \"%s\"" % [Game.party[line[0]].name, line[1]]
	return "The fire settles. You are used to the quiet by now."


func _by_the_fire(text: String) -> void:
	var craft := func(what: Callable) -> Callable:
		return func() -> void: _by_the_fire(what.call())
	var options := [
		["Sleep till morning", func() -> void: _start_sleep(fposmod(6.2 / 24.0 - fposmod(Game.days, 1.0), 1.0))],
		["Rest for three hours", func() -> void: _start_sleep(3.0 / 24.0)],
	]
	if not camp.cooked:
		options.append(["Cook a hot supper  (%d lb of food)" % (Game.alive().size() * 2), func() -> void:
			var before: int = Game.supplies.food
			var said := Game.stew()
			camp.cooked = Game.supplies.food < before
			_by_the_fire(said)])
	options.append(["Brew medicine  (3 yarrow, you have %d)" % Game.supplies.herbs, craft.call(Game.brew)])
	options.append(["Sew a warm coat  (3 hides, you have %d)" % Game.supplies.hides, craft.call(Game.sew)])
	options.append(["Carve a wagon part  (4 firewood, you have %d)" % Game.supplies.firewood, craft.call(Game.carve)])
	options.append(["Talk a while", craft.call(_talk)])
	options.append(["Break camp", _break_camp])
	hud.ask("By the fire", text, options, true)


func _start_sleep(days: float) -> void:
	hud.close_panel()
	_sleep = days


func _sleep_on(delta: float) -> void:
	if _sleep <= 0.0 or Game.over:
		return
	var step := minf(delta * 0.085, _sleep)
	_sleep -= step
	Game.pass_time(step)
	Game.comfort(step * 26.0)
	if _sleep <= 0.0 and not Game.over:
		_by_the_fire("Morning light, and coffee. " + _talk() if Game.hour() < 9.0 else _talk())


func _break_camp() -> void:
	hud.close_panel()
	camping = false
	wagon.camped = false
	camp.leave()
	player.become(Game.party.find(Game.alive()[0]))
	player.show()
	_follow_player()
	camera.snap()
	resume()


# --- controls ---------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not playing:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo:
		_dev_input(event.physical_keycode)
	if event.is_action_pressed("mount"):
		if on_foot:
			if player.global_position.distance_to(wagon.global_position) < 5.0:
				_board()
		else:
			wagon.halted = true
			_climbing_down = true
	elif event.is_action_pressed("long_haul"):
		if not on_foot:
			wagon.toggle_haul()
	elif event.is_action_pressed("jump") and not on_foot:
		if wagon.hauling and not _offered.is_empty():
			wagon.halt_at = _offered.s
		else:
			wagon.halted = not wagon.halted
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
	elif event.is_action_pressed("journal"):
		playing = false
		hud.show_journal(resume)
	elif event.is_action_pressed("trade") and not _fort.is_empty():
		playing = false
		hud.show_store(_fort.name, 1.0 + 1.2 * wagon.station / Trail.length)
	elif on_foot:
		_on_foot_input(event)


## Shortcuts for trying things out. Exported builds are release builds, where
## these do nothing.
func _dev_input(key: Key) -> void:
	if key == KEY_F2:
		# Stop short of Oregon City, so that the arrival can still be played.
		var s := minf(wagon.station + DEV_JUMP, Trail.length - 500.0)
		if s <= wagon.station:
			Game.message.emit("Dev: Oregon City is just ahead.")
			return
		var miles := (s - wagon.station) / Trail.MILE
		go_to(s)
		Game.message.emit("Dev: jumped %.0f miles, to mile %.0f." % [miles, s / Trail.MILE])
	elif key == KEY_F3:
		if on_foot:
			Game.message.emit("Dev: climb aboard first.")
			return
		wagon.toggle_rush()


func _on_foot_input(event: InputEvent) -> void:
	if event.is_action_pressed("shoot"):
		player.shoot()
	elif event.is_action_pressed("crouch"):
		player.sneaking = not player.sneaking
	elif event.is_action_pressed("lantern"):
		player.toggle_lantern()
	elif event.is_action_pressed("camp"):
		make_camp()
	elif event.is_action_pressed("interact"):
		var item := _nearest_pickup()
		if item:
			item.take()


func _board() -> void:
	on_foot = false
	_climbing_down = false
	wagon.halted = false
	wagon.driver_aboard = true
	player.hide()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	camera.target = wagon
	camera.follow_yaw = true
	camera.height = 2.2
	camera.distance = 11.0
	camera.side = 0.0
	camera.yaw = 0.0
	hud.crosshair.hide()


func _step_down() -> void:
	wagon.set_hauling(false)
	on_foot = true
	_climbing_down = false
	_offered = {}
	wagon.driver_aboard = false
	if not Game.alive().is_empty():
		player.become(Game.party.find(Game.alive()[0]))
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.show()
	camera.yaw += wagon.global_rotation.y
	_stand_by_wagon()
	_follow_player()
	hud.crosshair.show()


func _stand_by_wagon() -> void:
	player.station = wagon.station
	player.tether = wagon.station
	player.global_position = wagon.to_global(Vector3(-2.2, 0, -0.8))
	player.global_position.y = world.height_under(player.global_position, wagon.station) + 0.4
	player.velocity = Vector3.ZERO
	player.lateral = wagon.lateral


func _follow_player() -> void:
	camera.target = player
	camera.follow_yaw = false
	camera.height = 1.5
	camera.distance = 4.2
	camera.side = 0.45


func _nearest_pickup() -> Node3D:
	var best: Node3D = null
	var closest := INF
	for item: Node3D in get_tree().get_nodes_in_group("pickups"):
		var gap := item.global_position.distance_to(player.global_position)
		if gap < item.reach and gap < closest:
			closest = gap
			best = item
	return best


func _prompt() -> String:
	if Game.broken:
		return "R  repair the broken wheel"
	if on_foot:
		var item := _nearest_pickup()
		if item:
			return "F  %s" % item.prompt()
		if player.global_position.distance_to(wagon.global_position) < 5.0:
			return "E  climb aboard"
		var h := Game.hour()
		return "G  make camp" if (h > 19.0 or h < 5.0) and Game.supplies.firewood >= CAMP_WOOD else ""
	if not _fort.is_empty():
		return "B  trade at %s" % _fort.name
	if wagon.halted:
		return "Space  walk on      E  climb down"
	if wagon.halt_at >= 0.0:
		return "Pulling up..."
	if wagon.hauling and not _offered.is_empty():
		return "Space  stop for %s" % Story.SIGHTS[_offered.kind]
	if wagon.hauling:
		return "Long haul  %.0f mph      T  slow down" % (wagon.haul_speed * 2.237)
	return "T  long haul      Space  stop      E  climb down"


func _on_halted(_reason: String) -> void:
	wagon.set_hauling(false)


func _on_recentred(offset: Vector3) -> void:
	wagon.global_position += offset
	player.global_position += offset
	dog.global_position += offset
	camera.shift(offset)


func _on_ended(won: bool) -> void:
	playing = false
	camping = false
	wagon.set_hauling(false)
	hud.show_ending(won)
