extends Node
## End-to-end check that the game still works. CI runs this on every PR:
##   godot --headless --fixed-fps 60 res://tests/smoke_test.tscn
## Exits with 1 if anything fails.

var _failed := 0
var _checks := 0
var _main: Main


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
	await _test_long_haul()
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
		Game.supplies = {"food": 1300, "clothing": 4, "ammunition": 0, "medicine": 10, "spare_parts": 5, "tools": 1, "trade_goods": 0}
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
	await ticks(90)
	var rest := wagon.station
	check(wagon.global_basis.y.y > 0.95, "wagon settles upright")
	check(wagon.get_node("FrontLeft").is_in_contact() and wagon.get_node("RearRight").is_in_contact(), "wheels touch the ground")
	await ticks(60)
	check(absf(wagon.station - rest) < 0.3, "wagon stands still with the brake on")
	Input.action_press("forward")
	await ticks(600)
	check(wagon.station - rest > 18.0, "drives forward (%.1f m in 10 s)" % (wagon.station - rest))
	check(absf(wagon.speed() - 3.2) < 0.8, "holds a steady pace (%.1f m/s)" % wagon.speed())
	check(wagon.global_basis.y.y > 0.95, "stays upright")
	var before := wagon.lateral
	Input.action_press("right")
	await ticks(150)
	Input.action_release("right")
	check(wagon.lateral > before + 0.5, "steers right (%.1f m)" % (wagon.lateral - before))
	Input.action_release("forward")
	await ticks(180)
	check(wagon.speed() < 0.3, "brakes to a stop")


func _test_on_foot() -> void:
	print("On foot")
	_main.go_to(5000.0)  # open country, clear of the buildings in town
	await ticks(60)
	_main._step_down()
	Input.action_press("forward")
	var wagon_at := _main.wagon.station
	var from := _main.player.global_position
	await ticks(120)
	check(_main.player.global_position.distance_to(from) > 4.0, "the settler walks")
	check(absf(_main.wagon.station - wagon_at) < 0.3, "the wagon will not move without a driver")
	_main.camera.yaw = _main.wagon.global_rotation.y - PI / 2
	Input.action_press("sprint")
	await ticks(600)
	var d: float = Trail.locate(_main.player.global_position, _main.player.station)[1]
	check(d > 20.0 and d < Player.LEASH + 3.0, "can explore, but only within 30 m of the trail (%.1f m)" % d)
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
	check(Game.supplies.ammunition == 4 and Game.supplies.food == 45, "hunting costs a round and brings in food (%d lb)" % Game.supplies.food)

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
	Input.action_press("forward")
	var stuck := _main.wagon.station
	await ticks(120)
	check(absf(_main.wagon.station - stuck) < 0.5, "a broken wagon cannot move")
	Game.repair()
	await ticks(120)
	check(_main.wagon.station - stuck > 1.0 and Game.supplies.spare_parts == 0, "a repair uses a part and gets it rolling")
	Input.action_release("forward")

	Game.supplies = {"food": 100, "clothing": 0, "ammunition": 0, "medicine": 0, "spare_parts": 0, "tools": 0, "trade_goods": 0}
	_main._spawn_bandits()
	await ticks(1500)
	check(Game.supplies.food < 90, "bandits rob a wagon that stops for them (%d lb left)" % Game.supplies.food)
	Game.reset()


func _test_long_haul() -> void:
	print("Long haul")
	_main.go_to(1_000_000.0)
	var recentred := [0]
	_main.world.recentred.connect(func(_o: Vector3) -> void: recentred[0] += 1)
	Game.supplies.food = 100
	var day := Game.days
	_main.wagon.set_hauling(true)
	Input.action_press("forward")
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
	Input.action_release("forward")
	await ticks(600)
	check(not _main.wagon.hauling and _main.wagon.speed() < 1.0, "comes to rest")
	check(_main.wagon.global_basis.y.y > 0.9, "lands upright")


func _test_places() -> void:
	print("Every landmark")
	for m: Dictionary in Trail.landmarks:
		var s := clampf(m.station, 40.0, Trail.length - 150.0)
		_main.go_to(s)
		await ticks(120)
		var ground := Trail.height_under(_main.wagon.global_position, s)
		var gap := _main.wagon.global_position.y - ground
		check(absf(gap) < 0.6 and _main.wagon.global_basis.y.y > 0.9, "%s is solid ground (%.2f m)" % [m.name, gap])
