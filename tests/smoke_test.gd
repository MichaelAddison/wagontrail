extends Node
## End-to-end check that the game still works. CI runs this on every PR:
##   godot --headless --fixed-fps 60 res://tests/smoke_test.tscn
## Exits with 1 if anything fails.

var _failed := 0
var _checks := 0
var _main: Main
var _from_input := Callable()


func _ready() -> void:
	seed(1)
	Game.rng.seed = 1
	Game.save_path = "user://smoke_test.json"  # never touch a real saved game
	_test_trail()
	_test_journey()
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	_main.hud.close_panel()
	_main.resume()
	await _test_driving()
	await _test_on_foot()
	await _test_encounters()
	await _test_exploring()
	await _test_camp()
	await _test_long_haul()
	await _test_dev_keys()
	await _test_arrivals()
	await _test_places()
	print("%d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed else 0)


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func riders() -> int:
	return _main.wagon._riders.filter(func(r: Node3D) -> bool: return r.is_visible_in_tree()).size()


## A key tap, sent the way the game receives it.
func press(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_main._unhandled_input(event)


func _test_trail() -> void:
	print("Trail data")
	check(absf(Trail.length / Trail.MILE - 2170.0) < 1.0, "trail is 2,170 miles long (%.1f)" % (Trail.length / Trail.MILE))
	var steepest := 0.0
	var worst_miss := 0.0
	var misses: Array[float] = []
	var s := 500.0
	while s < Trail.length - 500.0:
		steepest = maxf(steepest, absf(Trail.at(s + 50.0)[2] - Trail.at(s - 50.0)[2]) / 100.0)
		var p := Trail.at(s)
		var t := Trail.direction(s)
		var sd := Trail.project(p[0] + t.y * 25.0, p[1] - t.x * 25.0, s + 20.0)
		worst_miss = maxf(worst_miss, maxf(absf(sd[0] - s), absf(sd[1] - 25.0)))
		misses.append(absf(Trail.dem(p[0], p[1]) - p[2]))
		s += 7000.0 / 3.0
	misses.sort()
	var peak := Trail.dem(-1987715.0, 2757641.0)
	check(misses[misses.size() / 2] < 15.0, "terrain matches the road (median %.1f m apart)" % misses[misses.size() / 2])
	check(peak > 3000.0, "Mount Hood is where it should be (%.0f m)" % peak)
	check(steepest < 0.10, "no grade a wagon cannot climb (steepest %.1f%%)" % (steepest * 100.0))
	check(worst_miss < 1.0, "trail and world coordinates agree (worst %.2f m)" % worst_miss)
	check(Trail.landmarks[0].id == "independence" and Trail.landmarks[-1].id == "oregon_city", "runs Independence to Oregon City")


func _test_journey() -> void:
	print("Journey rules")
	Game.reset()
	check(Game.date_text() == "April 15, 1850", "starts April 15, 1850 (%s)" % Game.date_text())
	check(Game.buy("food") and Game.supplies.food == 50 and is_equal_approx(Game.money, 395.0), "buying food costs money")
	Game.money = 0.0
	check(not Game.buy("tools"), "cannot buy without money")
	Game.pass_time(1.0)
	check(Game.supplies.food == 42, "four people eat 8 lb a day")
	Game.station = 1234.5
	Game.save()
	var day := Game.days
	Game.reset()
	check(Game.load_save() and Game.supplies.food == 42 and Game.station == 1234.5 and is_equal_approx(Game.days, day), "a saved journey loads back")
	DirAccess.remove_absolute(Game.save_path)
	Game.reset()
	Game.pass_time(60.0)
	check(Game.over and Game.alive().is_empty(), "a party with no food does not survive")
	var arrived := 0
	for i in 40:
		Game.reset()
		Game.supplies = {"food": 1300, "clothing": 4, "ammunition": 0, "medicine": 10, "spare_parts": 5, "tools": 1, "trade_goods": 0, "firewood": 0, "herbs": 0, "hides": 0}
		for day_n in 146:
			Game.pass_time(1.0)
			if Game.broken:
				Game.repair()
			for p: Dictionary in Game.alive():
				if p.illness != "" and Game.supplies.medicine > 0:
					Game.treat()
		arrived += Game.alive().size()
	check(arrived > 80, "a well supplied party can make it (%d%% survive)" % (arrived * 100 / 160))
	Game.reset()


func _test_driving() -> void:
	print("Driving")
	var wagon := _main.wagon
	check(riders() == 4, "all four of the party have a seat")
	wagon.halted = true
	await ticks(90)
	var rest := wagon.station
	check(wagon.global_basis.y.y > 0.95, "wagon settles upright")
	check(wagon.get_node("FrontLeft").is_in_contact() and wagon.get_node("RearRight").is_in_contact(), "wheels touch the ground")
	await ticks(60)
	check(absf(wagon.station - rest) < 0.3, "stands still when told to stop")
	wagon.halted = false
	await ticks(600)
	check(wagon.station - rest > 18.0, "the oxen walk on with no key held (%.1f m in 10 s)" % (wagon.station - rest))
	check(absf(wagon.speed() - 3.2) < 0.8, "holds a steady pace (%.1f m/s)" % wagon.speed())
	check(wagon.global_basis.y.y > 0.95, "stays upright")
	var before := wagon.lateral
	Input.action_press("right")
	await ticks(150)
	Input.action_release("right")
	check(wagon.lateral > before + 0.5, "steers right (%.1f m)" % (wagon.lateral - before))
	press("jump")
	await ticks(180)
	check(wagon.speed() < 0.3, "Space brings the team to a stop")
	_main.go_to(5000.0)
	wagon.halted = true
	await ticks(60)
	press("jump")
	await ticks(180)
	check(wagon.speed() > 2.0, "and Space sets them walking again")
	Input.action_press("back")
	await ticks(240)
	check(wagon.linear_velocity.dot(-wagon.global_basis.z) < -0.3, "backs up out of trouble")
	Input.action_release("back")
	for way: String in ["left", "right"]:
		_main.go_to(5000.0)
		wagon.pace = 2
		Input.action_press(way)
		await ticks(50)
		Input.action_release(way)
		var widest := 0.0
		for i in 60:
			await ticks(60)
			widest = maxf(widest, absf(wagon.lateral))
		check(widest > Wagon.EDGE and widest < 40.0, "left alone after a turn %s, the oxen stay near the road (%.0f m at most)" % [way, widest])
		check(wagon.global_basis.y.y > 0.9, "and upright")
	wagon.pace = 1


func _test_on_foot() -> void:
	print("On foot")
	_main.go_to(5000.0)  # open country, clear of the buildings in town
	await ticks(60)
	await ticks(120)
	press("mount")
	check(not _main.on_foot, "nobody jumps from a moving wagon")
	await ticks(180)
	check(_main.on_foot, "E stops the team, then you climb down")
	check(riders() == 3, "and your seat is empty")
	await ticks(60)
	Input.action_press("forward")
	var wagon_at := _main.wagon.station
	var from := _main.player.global_position
	await ticks(120)
	check(_main.player.global_position.distance_to(from) > 4.0, "the settler walks")
	check(absf(_main.wagon.station - wagon_at) < 0.3, "the wagon will not move without a driver")
	_main.camera.yaw = _main.wagon.global_rotation.y - PI / 2
	Input.action_press("sprint")
	await ticks(2100)
	var d: float = Trail.locate(_main.player.global_position, _main.player.station)[1]
	check(d > 120.0 and d < Player.LEASH + 3.0, "can explore, but not lose sight of the trail (%.0f m from it)" % d)
	Input.action_release("sprint")
	Input.action_release("forward")
	_main._board()


func _test_encounters() -> void:
	print("Encounters")
	_main.go_to(5000.0)
	await ticks(60)
	_main._step_down()
	Game.supplies.ammunition = 5
	Game.supplies.food = 0
	var prey: Node3D = Main.Creature.new()
	prey.kind = "pronghorn"
	prey.home_s = 5020.0
	prey.home_d = 9.0
	prey.world = _main.world
	_main.world.add_child(prey)
	prey.set_process(false)  # hold still for the shot
	await ticks(3)
	_main.camera.look_at(prey.global_position + Vector3(0, 0.7, 0))
	_main.player.shoot()
	check(Game.supplies.ammunition == 4 and prey._dead, "a shot costs a round and brings down game")
	_main.player.global_position = prey.global_position + Vector3(1, 0.3, 0)
	await ticks(40)
	var carcass := _main._nearest_pickup()
	if carcass:
		carcass.take()
	check(Game.supplies.food == 45 and Game.supplies.hides == 1, "dressing it gives meat and a hide (%d lb)" % Game.supplies.food)

	var bush: Node3D = World.Pickup.new()
	bush.kind = "berry_bush"
	_main.world.add_child(bush)
	bush.global_position = _main.player.global_position + Vector3(0.5, 0, 0)
	var found := _main._nearest_pickup()
	check(found != null, "something to gather is in reach")
	if found:
		var before: int = Game.supplies.values().reduce(func(a: int, b: int) -> int: return a + b)
		bush.take()
		check(Game.supplies.values().reduce(func(a: int, b: int) -> int: return a + b) > before, "gathering adds supplies")

	_main._board()
	Game.supplies.spare_parts = 1
	Game.break_wagon()
	var stuck := _main.wagon.station
	await ticks(120)
	check(absf(_main.wagon.station - stuck) < 0.5, "a broken wagon cannot move")
	Game.repair()
	await ticks(120)
	check(_main.wagon.station - stuck > 1.0 and Game.supplies.spare_parts == 0, "a repair uses a part and gets it rolling")

	Game.supplies = {"food": 100, "clothing": 0, "ammunition": 0, "medicine": 0, "spare_parts": 0, "tools": 0, "trade_goods": 0, "firewood": 0, "herbs": 0, "hides": 0}
	_main.wagon.halted = true
	_main._spawn_bandits()
	await ticks(1500)
	check(Game.supplies.food < 90, "bandits rob a wagon that stops for them (%d lb left)" % Game.supplies.food)
	Game.reset()


## Presses the first button of whatever panel is open.
func answer(n := 0) -> void:
	var buttons := _main.hud._panel.find_children("*", "Button", true, false)
	buttons[n].pressed.emit()


func _test_exploring() -> void:
	print("Exploring")
	Game.reset()
	# The land itself.
	var worst := 0.0
	var sites := Sites.between(0.0, Trail.length)
	var kinds := {}
	for site: Dictionary in sites:
		kinds[site.kind] = kinds.get(site.kind, 0) + 1
	check(sites.size() > 2500 and kinds.size() == Sites.KINDS.size(), "%d places to find, of %d kinds" % [sites.size(), kinds.size()])
	var pages := sites.filter(func(site: Dictionary) -> bool: return site.page >= 0)
	check(pages.size() == Story.PAGES.size(), "every diary page has a place")
	check(sites.all(func(site: Dictionary) -> bool: return absf(site.d) + site.pad < Player.LEASH), "all within reach on foot")
	for i in [30, 4000, 9000, 15000]:
		var data := TerrainBuilder.chunk(i)
		for n in 200:
			var s: float = (i + randf()) * TerrainBuilder.CHUNK
			var d := randf_range(-165.0, 165.0)
			var at := TerrainBuilder.point(data.verts, i, s, d) + Trail.to_local(data.x, data.y, 0.0)
			if Sites.near(i).is_empty():
				worst = maxf(worst, absf(at.y - Trail.place(s, d).y))
	check(worst < 9.0, "the ground is where the map says (%.1f m at worst)" % worst)
	# Every kind of place: walk up, use everything, read everything.
	for kind: String in Sites.KINDS:
		var site: Dictionary = sites.filter(func(x: Dictionary) -> bool: return x.kind == kind and x.s > 30_000.0 and x.page < 0)[0]
		_main.go_to(site.s)
		_main._step_down()
		var at := _main.world.spot(site.s, site.d)
		_main.player.global_position = at + (_main.wagon.global_position - at).normalized() * (site.pad + 2.0) + Vector3(0, 1.0, 0)
		_main.player.station = site.s
		await ticks(50)
		var spots := get_tree().get_nodes_in_group("pickups").filter(func(x: Node3D) -> bool: return x.get_parent() is Site and x.get_parent().info.id == site.id)
		var used := 0
		for spot: Node3D in spots:
			var level: float = _main.world.height_under(spot.global_position, site.s)
			if absf(spot.global_position.y - level) > 2.6:
				check(false, "%s: '%s' is out of reach" % [kind, spot.prompt()])
			spot.take()
			used += 1
			if spot.text == "take in the view":
				await ticks(800)
			elif spot.text.begins_with("sleep"):
				await ticks(130)
			elif _main.hud.panel_open():
				var last := _main.hud._panel.find_children("*", "Button", true, false).size() - 1
				answer(last)
			await ticks(2)
		check(used > 0 and _main.playing and Game.visited.has(site.id), "%s: %d things to do, and play goes on" % [kind, used])
	# Fishing.
	var spring: Dictionary = sites.filter(func(x: Dictionary) -> bool: return x.kind == "spring" and x.s > 90_000.0)[0]
	_main.go_to(spring.s)
	_main._step_down()
	await ticks(5)
	var line: Node3D = get_tree().get_nodes_in_group("pickups").filter(func(x: Node3D) -> bool: return x.get("text") == "cast a line" and x.get_parent().info.id == spring.id)[0]
	var food: int = Game.supplies.food
	line.take()
	for i in 900:
		await ticks(1)
		if line.text == "PULL!":
			line.take()
			break
	check(Game.supplies.food > food, "a well timed pull lands a fish (%d lb)" % (Game.supplies.food - food))
	# The diary, and Button.
	for page: Dictionary in [pages[2], pages[0]]:
		_main.go_to(page.s)
		_main._step_down()
		await ticks(5)
		for spot: Node3D in get_tree().get_nodes_in_group("pickups"):
			if spot.get_parent() is Site and spot.get_parent().info.id == page.id and not Game.pages.has(page.page):
				spot.take()
				if _main.hud.panel_open():
					answer()
		check(Game.pages.has(page.page), "'%s' can be found" % Story.PAGES[page.page].title)
	check(Game.dog, "Button joins the party")
	await ticks(240)
	check(_main.dog.visible and _main.dog.global_position.distance_to(_main.player.global_position) < 45.0, "and keeps close")
	press("journal")
	check(_main.hud.panel_open() and not _main.playing, "the journal opens")
	var buttons := _main.hud._panel.find_children("*", "Button", true, false)
	buttons[-1].pressed.emit()
	check(_main.playing and not _main.hud.panel_open(), "and closes")
	Game.taken["x"] = true
	Game.save()
	var had := [Game.pages.duplicate(), Game.visited.size(), Game.supplies.duplicate()]
	Game.reset()
	check(Game.load_save() and Game.pages == had[0] and Game.visited.size() == had[1] and Game.dog and Game.taken.has("x"), "discoveries are saved")
	DirAccess.remove_absolute(Game.save_path)
	# Dangers on foot.
	_main.go_to(300_000.0)
	_main._step_down()
	_main.player.global_position = _main.world.spot(300_000.0, 60.0) + Vector3(0, 0.5, 0)
	_main.player.station = 300_000.0
	await ticks(5)
	var health: float = Game.party[0].health
	var wolf := _main._spawn("wolf", 300_010.0, 75.0, _main.player)
	await ticks(1100)
	check(Game.party[0].health < health, "a wolf bites (%.0f to %.0f)" % [health, Game.party[0].health])
	if is_instance_valid(wolf):
		wolf.hit()
		check(wolf._dead, "and can be shot")
	Game.party[0].health = 10.0
	Game.hurt(9.0, "The test")
	await ticks(150)
	check(_main.playing and Game.party[0].health > 15.0 and _main.player.global_position.distance_to(_main.wagon.global_position) < 6.0, "badly hurt, you wake by the wagon")
	var calm := _main.player.stealth()
	press("crouch")
	check(_main.player.stealth() < calm * 0.5, "crouching gets you closer to game")
	press("crouch")
	_main._board()


func _test_camp() -> void:
	print("Camp")
	Game.reset()
	_main.go_to(40_000.0)
	_main._step_down()
	await ticks(30)
	press("camp")
	check(not _main.camping, "no camp without firewood")
	Game.supplies.merge({"firewood": 9, "herbs": 3, "hides": 3, "food": 200, "tools": 1}, true)
	press("camp")
	await ticks(2)
	check(_main.camping and riders() == 0 and _main.camp._riders.size() == 4, "the party leaves the wagon and sits by the fire")
	check(Game.supplies.firewood == 7, "which takes firewood")
	Game.party[1].health = 50.0
	answer(2)
	check(Game.supplies.food == 192 and Game.party[1].health > 55.0, "supper does them good")
	for n in [2, 3, 4]:
		answer(n)
	check(Game.supplies.medicine == 1 and Game.supplies.clothing == 1 and Game.supplies.spare_parts == 1, "medicine, a coat and a spare part made by hand")
	var day := Game.days
	answer(0)
	await ticks(1200)
	check(Game.days > day + 0.3 and absf(Game.hour() - 6.2) < 0.2 and _main.hud.panel_open(), "they sleep till morning (%.1f h)" % Game.hour())
	var all := _main.hud._panel.find_children("*", "Button", true, false)
	all[-1].pressed.emit()
	await ticks(20)
	check(_main.playing and _main.on_foot and riders() == 3, "and break camp")
	_main._board()


func _test_long_haul() -> void:
	print("Long haul")
	_main.go_to(1_000_000.0)
	var recentred := [0]
	_main.world.recentred.connect(func(_o: Vector3) -> void: recentred[0] += 1)
	Game.supplies.food = 100
	var day := Game.days
	press("long_haul")
	var furthest := 0.0
	for i in 40:
		await ticks(60)
		_main.wagon.set_hauling(true)  # carry on after any event
		Game.broken = false
		furthest = maxf(furthest, _main.wagon.global_position.length() - _main.wagon.global_position.y)
	var gone := _main.wagon.station - 1_000_000.0
	check(gone > 3000.0, "covers ground (%.1f km in 40 s)" % (gone / 1000.0))
	check(Game.days - day > gone / Game.METRES_PER_DAY * 0.9, "the calendar keeps pace (%.2f days)" % (Game.days - day))
	check(recentred[0] >= 1 and furthest < 4000.0, "scene stays near the origin (%d recentres)" % recentred[0])
	press("long_haul")
	await ticks(600)
	check(not _main.wagon.hauling and absf(_main.wagon.speed() - 3.2) < 0.8, "T eases back to a walk (%.1f m/s)" % _main.wagon.speed())
	press("long_haul")
	await ticks(300)
	press("jump")
	await ticks(600)
	check(not _main.wagon.hauling and _main.wagon.speed() < 0.3, "Space stops a long haul")
	var beacon: Dictionary = Sites.between(1_200_000.0, 1_260_000.0).filter(func(x: Dictionary) -> bool: return x.beacon)[0]
	_main.go_to(beacon.s - 5000.0)
	press("long_haul")
	for i in 3600:
		await ticks(1)
		_main.wagon.set_hauling(true)
		Game.broken = false
		if not _main._offered.is_empty():
			break
	check(_main._offered.get("id", "") == beacon.id, "someone calls out a place ahead")
	press("jump")
	for i in 1500:
		await ticks(1)
		if not _main.wagon.hauling:
			break
	check(absf(_main.wagon.station - beacon.s) < 8.0, "and Space pulls up beside it (%.1f m off)" % absf(_main.wagon.station - beacon.s))
	check(_main.wagon.global_basis.y.y > 0.9, "lands upright")
	_main.go_to(700_000.0)
	_main.wagon.set_hauling(true)
	_main.wagon.station += 5000.0
	_main.wagon.set_hauling(false)
	check(await settle() < 0.6, "stops on solid ground, even where no land has been built yet")


## Runs an action where real key presses and clicks arrive: before the physics
## step, when moving a body is easily undone. Calling it directly hides that.
func as_input(action: Callable) -> void:
	_from_input = action
	Input.parse_input_event(InputEventKey.new())
	while _from_input.is_valid():
		await get_tree().process_frame


func _input(_event: InputEvent) -> void:
	if _from_input.is_valid():
		var action := _from_input
		_from_input = Callable()
		action.call()


func tap(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	await as_input(func() -> void: _main._unhandled_input(event))


## The furthest the wagon strays from the ground, in metres, while it settles.
func settle() -> float:
	var worst := 0.0
	for i in 90:
		await ticks(1)
		var wagon := _main.wagon
		worst = maxf(worst, absf(wagon.global_position.y - _main.world.height_under(wagon.global_position, wagon.station)))
	return worst if _main.wagon.global_basis.y.y > 0.9 else INF


func _test_arrivals() -> void:
	print("Arriving somewhere new")
	var worst := 0.0
	_main.go_to(130.0)
	await ticks(60)
	for i in 6:
		await tap(KEY_F2)
		worst = maxf(worst, await settle())
	check(worst < 0.6, "jumping lands on the ground (%.2f m off at worst)" % worst)
	worst = 0.0
	for s: float in [1_900_000.0, 130.0, 1_022_000.0, 3_000_000.0]:
		Game.station = s
		Game.save()
		_main.go_to(300_000.0)
		_main.playing = false
		await ticks(30)
		await as_input(func() -> void: _main.hud.begin.emit(true))
		worst = maxf(worst, await settle())
		check(absf(_main.wagon.station - s) < 20.0, "a saved journey goes on from mile %.0f" % (s / Trail.MILE))
	check(worst < 0.6, "with the wagon on the ground (%.2f m off at worst)" % worst)


func _test_dev_keys() -> void:
	print("Development keys")
	var wagon := _main.wagon
	Game.broken = false
	Game.weather = "storm"
	_main.go_to(500_000.0)
	var days := Game.days
	await tap(KEY_F2)
	check(absf(wagon.station - 500_000.0 - 50.0 * Trail.MILE) < 1.0, "F2 jumps 50 miles")
	check(Game.days - days < 0.01, "in next to no time")
	await ticks(120)
	check(wagon.global_basis.y.y > 0.9 and absf(wagon.global_position.y - Trail.height_under(wagon.global_position, wagon.station)) < 0.6, "and lands on the road")
	await tap(KEY_F3)
	var top := 0.0
	for i in 1200:
		await ticks(1)
		Game.broken = false
		if not wagon.hauling:  # something happened on the way
			await tap(KEY_F3)
		top = maxf(top, wagon.haul_speed)
	check(absf(top * 2.23694 - 500.0) < 1.0, "F3 goes 500 mph, even in a storm (%.0f)" % (top * 2.23694))
	if not wagon.rushing:
		await tap(KEY_F3)
		await ticks(60)
	await tap(KEY_F3)
	await ticks(240)
	check(not wagon.hauling and not wagon.rushing and wagon.speed() < 8.0, "F3 again slows to a walk")
	# This test runs far faster than real time, so time the building instead.
	var start := Time.get_ticks_usec()
	for i in 5:
		TerrainBuilder.chunk(3000 + i)
	var took := (Time.get_ticks_usec() - start) / 5.0e6
	check(took < TerrainBuilder.CHUNK / Wagon.RUSH_SPEED * 0.5, "land is built faster than it is crossed (%.0f ms a chunk)" % (took * 1000.0))
	press("long_haul")
	await ticks(900)
	check(wagon.haul_speed <= Wagon.HAUL_SPEED, "and long haul is its usual speed")
	wagon.set_hauling(false)
	_main.go_to(Trail.length - 20_000.0)
	await tap(KEY_F2)
	check(not Game.over and wagon.station < Trail.length - 400.0, "F2 stops short of Oregon City")
	Game.weather = "clear"


func _test_places() -> void:
	print("Every landmark")
	for m: Dictionary in Trail.landmarks:
		var s := clampf(m.station, 40.0, Trail.length - 150.0)
		_main.go_to(s)
		_main.wagon.halted = true
		await ticks(120)
		var ground := Trail.height_under(_main.wagon.global_position, s)
		var gap := _main.wagon.global_position.y - ground
		check(absf(gap) < 0.6 and _main.wagon.global_basis.y.y > 0.9, "%s is solid ground (%.2f m)" % [m.name, gap])
