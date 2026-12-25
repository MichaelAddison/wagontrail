class_name Site
extends Node3D
## One of the places from sites.gd, built in the scene with things to do.

const Pickup := preload("res://scripts/pickup.gd")
const Smoke := preload("res://scripts/smoke.gd")
const SOLID := ["wreck", "cabin", "register_rock", "overlook", "bee_tree", "spring"]
const FISH := 4  # to a spring

var info := {}
## Opens a page of text: func(title, text, options). Options are [label, action].
var tell := func(_title: String, _text: String, _options: Array) -> void: pass
## Lets time pass behind a black screen: func(hours, action).
var rest := func(_hours: float, action: Callable) -> void: action.call()
## Shows the surrounding country: func(site).
var survey := func(_site: Dictionary) -> void: pass

var _model: Node3D
var _people: Array = []
var _hawks: Node3D
var _time := 0.0
var _flame: Node3D
var _fire: OmniLight3D
var _bite := 0.0
var _caught := 0
var _float: MeshInstance3D
var _line: Node3D


func _ready() -> void:
	name = "Site"
	_time = absi(hash(info.id)) % 100
	match info.kind:
		"camp", "trapper": _build_camp()
		"overlook": _show("cairn")
		_: _show(info.kind)
	if info.kind in SOLID:
		for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
			if mesh.name.begins_with("Water"):
				continue
			mesh.create_trimesh_collision()
	call("_" + info.kind)
	if info.beacon and not info.kind in ["camp", "trapper"]:
		_circle_hawks()


func _show(model: String) -> void:
	_model = World.model(model).instantiate()
	add_child(_model)


func _put(model: String, at: Vector3, turn := 0.0) -> Node3D:
	var node: Node3D = World.model(model).instantiate()
	add_child(node)
	node.position = at
	node.rotation.y = turn
	return node


## Something to do at a named spot on the model, or at a position.
func _spot(where: Variant, text: String, action: Callable, keep := false) -> Node3D:
	var key := "%s/%s" % [info.id, text]
	if Game.taken.has(key):
		return null
	var spot := Pickup.new()
	spot.text = text
	spot.action = action
	spot.keep = keep
	add_child(spot)
	spot.position = where if where is Vector3 else to_local(_model.find_child(where, true, false).global_position)
	spot.taken.connect(func() -> void: Game.taken[key] = true)
	return spot


func _pick(list: Array) -> Variant:
	return Story.pick(list, info.id)


## Reads out a diary page, if this place has one. Returns whether it did.
func _page(after := "") -> bool:
	if info.page < 0 or Game.pages.has(info.page):
		return false
	Game.pages.append(info.page)
	var page: Dictionary = Story.PAGES[info.page]
	tell.call(page.title, page.text + after, [])
	if info.page == 2 and not Game.dog:
		Game.dog = true
		Game.message.emit("A thin brown dog gets up from the grass and leans against your leg.")
	return true


# --- places -----------------------------------------------------------------

func _wreck() -> void:
	_spot("SpotA", "open the trunk", func() -> void:
		var got := Game.gain([{"clothing": 1, "herbs": 1}, {"medicine": 1, "clothing": 1}, {"tools": 1}, {"trade_goods": 2}, {"money": 12}][absi(hash(info.id)) % 5])
		if not _page("\n\nAlso in the trunk: %s." % got):
			tell.call("The trunk", "It was packed with care by someone who meant to unpack it.\n\nYou take %s." % got, []))
	_spot("SpotB", "search the crates", func() -> void:
		var got := Game.gain([{"food": 30}, {"ammunition": 12}, {"spare_parts": 1}, {"food": 15, "ammunition": 6}, {"spare_parts": 1, "firewood": 2}][absi(hash(info.id + "b")) % 5])
		Game.message.emit("Among the broken boards you find %s." % got))


func _grave() -> void:
	_spot("SpotA", "read the marker", func() -> void:
		if _page():
			return
		tell.call("A marker", _pick(Story.EPITAPHS), [
			["Pick some flowers for it", func() -> void:
				Game.comfort(4.0)
				Game.message.emit("You lay flowers on the stones. Everyone is quiet for a while, and better for it.")],
			["Walk on", Callable()]]))


func _cabin() -> void:
	_spot("SpotA", "open the chest", func() -> void:
		var got := Game.gain([{"ammunition": 20, "food": 20}, {"hides": 2, "medicine": 1}, {"tools": 1, "food": 10}, {"clothing": 2}][absi(hash(info.id)) % 4])
		Game.message.emit("In the chest: %s." % got))
	_spot("SpotB", "read the paper on the table", func() -> void:
		if not _page():
			tell.call("On the table", _pick(Story.NOTES), []))
	_spot("SpotC", "sleep in a real bed", func() -> void:
		rest.call(7.0, func() -> void:
			Game.comfort(12.0)
			Game.message.emit("Seven hours under a roof. You feel like a person again.")))


func _build_camp() -> void:
	_model = _put("campfire", Vector3.ZERO)
	_flame = _model.find_child("Flame", true, false)
	_fire = OmniLight3D.new()
	_fire.light_color = Color(1.0, 0.62, 0.3)
	_fire.omni_range = 13.0
	_fire.position.y = 1.0
	add_child(_fire)
	add_to_group("fires")
	var smoke := Smoke.new()
	smoke.position.y = 0.8
	add_child(smoke)
	_put("log_seat", Vector3(0, 0, 1.9))
	_put("log_seat", Vector3(1.9, 0, 0.2), PI / 2)


func _camp() -> void:
	_put("tent", Vector3(-4.2, 0, -2.6), 0.9)
	_put("tent", Vector3(-1.0, 0, -5.4), 0.1)
	var wagon := _put("wagon", Vector3(5.2, 0, -3.0), -0.6)
	wagon.find_child("Harness", true, false).queue_free()
	_put("ox", Vector3(8.2, 0, 2.6), 2.2)
	_put("ox_dun", Vector3(9.6, 0, 0.4), 1.4)
	_people = [_put("emigrant_1", Vector3(-1.5, 0, 0.3), -PI / 2), _put("emigrant_2", Vector3(0.4, 0, -1.7), PI)]
	var lines: Array = _pick(Story.CAMPERS)
	_spot(Vector3(-1.2, 0, 0.8), "talk to the travellers", func() -> void:
		var next := _rumour()
		if _page("\n\n" + lines[1]):
			return
		tell.call("At their fire", "%s\n\n%s\n\n%s" % [lines[0], lines[1], next], []))
	_offer(Vector3(0.9, 0, -1.4), "trade with them", [
		["trade_goods", 1, "food", 40], ["medicine", 1, "food", 60], ["food", 40, "medicine", 1],
		["ammunition", 10, "clothing", 1], ["hides", 1, "ammunition", 12], ["food", 50, "spare_parts", 1]])
	_supper()


func _trapper() -> void:
	_put("tent", Vector3(-3.4, 0, -2.4), 0.8)
	_put("dead_tree", Vector3(4.8, 0, -3.2), 1.0)
	_put("firewood", Vector3(2.2, 0, -1.6), 0.4)
	_people = [_put("trapper", Vector3(-1.4, 0, 0.5), -PI / 2)]
	_spot(Vector3(-1.1, 0, 0.9), "talk to the trapper", func() -> void:
		if not _page():
			tell.call("The trapper", "%s\n\n%s" % [_pick(Story.TRAPPER), _rumour()], []))
	_offer(Vector3(-1.7, 0, -0.6), "trade with him", [
		["hides", 1, "money", 5], ["hides", 3, "clothing", 2], ["food", 20, "ammunition", 15], ["trade_goods", 1, "hides", 3]])
	_supper()


func _supper() -> void:
	_spot(Vector3(0, 0, 1.3), "share a meal", func() -> void:
		Game.comfort(6.0)
		Game.message.emit("Beans, and something they call bread. It is the company that does you good."))


func _rumour() -> String:
	for next: Dictionary in Sites.between(info.s + 400.0, info.s + 9000.0):
		if not Game.visited.has(next.id):
			Game.spotted[next.id] = true
			return "They tell you to watch for %s, %.1f miles on, to the %s of the road." % [
				Story.SIGHTS[next.kind], (next.s - info.s) / Trail.MILE, "right" if next.d > 0.0 else "left"]
	return "They wish you dry roads."


## A few swaps, chosen by place: [give, amount, get, amount].
func _offer(at: Vector3, text: String, swaps: Array) -> void:
	var from := absi(hash(info.id + "swap"))
	_spot(at, text, func() -> void: _haggle([swaps[from % swaps.size()], swaps[(from + 1) % swaps.size()], swaps[(from + 3) % swaps.size()]], "\"See if anything here suits you.\""), true)


func _haggle(swaps: Array, line: String) -> void:
	var options := []
	for swap: Array in swaps:
		options.append(["%s for %s" % [Game.amount(swap[0], swap[1]), Game.amount(swap[2], swap[3])], func() -> void:
			if Game.supplies[swap[0]] < swap[1]:
				_haggle(swaps, "\"You're short of that, friend.\"")
				return
			Game.supplies[swap[0]] -= swap[1]
			var got := Game.gain({swap[2]: swap[3]})
			_haggle(swaps, "\"Done.\" You have %s." % got)])
	options.append(["Leave it there", Callable()])
	tell.call("A trade", line, options)


func _overlook() -> void:
	_spot("SpotA", "take in the view", func() -> void: survey.call(info), true)
	if info.page >= 0:
		_spot(Vector3(0.7, 0.4, 0.9), "look under the stones", func() -> void: _page())


func _skull() -> void:
	_spot("SpotA", "read the writing on the skull", func() -> void:
		if not _page():
			tell.call("Written on bone", _pick(Story.SKULLS), []))


func _register_rock() -> void:
	_spot("SpotA", "read the names", func() -> void:
		var carve := ["Cut your own names below", func() -> void:
			Game.carved += 1
			Game.comfort(5.0)
			Game.message.emit("%s, 1850. It will outlast all of you." % ", ".join(Game.alive().map(func(p: Dictionary) -> String: return p.name if p.name != "You" else "Your name")))]
		if info.page >= 0 and not Game.pages.has(info.page):
			Game.pages.append(info.page)
			tell.call(Story.PAGES[info.page].title, Story.PAGES[info.page].text, [carve, ["Leave it as it is", Callable()]])
			return
		tell.call("Hundreds of names", "Some are cut an inch deep, by people with a day to spare. Some are only a scratch and a year. Near the bottom, very small, someone has written: ALSO ME.", [carve, ["Leave it as it is", Callable()]]))


func _bee_tree() -> void:
	_spot("SpotA", "take some honey", func() -> void:
		var got := Game.gain({"food": 12})
		if Game.supplies.firewood > 0:
			Game.supplies.firewood -= 1
			Game.message.emit("You smoke the bees out gently, and carry off %s of honey." % got.trim_suffix(" of food"))
		else:
			Game.message.emit("%s of honey, and more stings than you can count. Smoke would have helped." % got.trim_suffix(" of food").capitalize())
			Game.hurt(8.0, "The bees"))


func _spring() -> void:
	_spot("SpotA", "drink, and fill the barrel", func() -> void:
		Game.comfort(8.0)
		Game.message.emit("Cold and clear. You carry some back for the others."))
	if info.page >= 0:
		_spot(Vector3(5.2, 0.3, 4.6), "pick up the folded page", func() -> void: _page())
	_line = _spot("SpotB", "cast a line", _fish, true)
	if _line:
		_line.reach = 3.4
		_float = MeshInstance3D.new()
		_float.mesh = SphereMesh.new()
		_float.mesh.radius = 0.09
		_float.mesh.height = 0.18
		_float.material_override = StandardMaterial3D.new()
		_float.material_override.albedo_color = Color("c23b2e")
		add_child(_float)
		_float.hide()


# --- fishing ----------------------------------------------------------------

func _fish() -> void:
	if not _float.visible:
		_float.show()
		_bite = randf_range(2.5, 7.0)
		_line.text = "pull in the line"
	elif _bite < 0.0:
		_float.hide()
		_caught += 1
		Game.count("fish")
		var weight := randi_range(3, 9)
		Game.find("food", weight, "A %d lb %s!" % [weight, ["trout", "catfish", "perch"][randi() % 3]])
		_line.text = "cast a line"
		if _caught >= FISH:
			Game.message.emit("That seems to be all the fish there are.")
			Game.taken["%s/cast a line" % info.id] = true
			_line.queue_free()
			_line = null
	else:
		_float.hide()
		_line.text = "cast a line"
		Game.message.emit("Too soon. The hook comes back bare.")


# --- life -------------------------------------------------------------------

## Hawks over a place can be seen from the road, as smoke can.
func _circle_hawks() -> void:
	_hawks = Node3D.new()
	add_child(_hawks)
	for i in 3:
		var hawk: Node3D = World.model("hawk").instantiate()
		_hawks.add_child(hawk)
		hawk.scale = Vector3.ONE * 2.2


func _process(delta: float) -> void:
	_time += delta
	if _hawks:
		for i in _hawks.get_child_count():
			var a := _time * (0.32 + i * 0.05) + i * 2.1
			var r := 13.0 + i * 5.0
			var hawk: Node3D = _hawks.get_child(i)
			hawk.position = Vector3(cos(a) * r, 26.0 + i * 5.0 + sin(_time * 0.4 + i) * 2.0, sin(a) * r)
			hawk.rotation = Vector3(0, -a + PI, -0.35)
	if _flame:
		flicker(_flame, _fire, _time)
	for i in _people.size():
		_people[i].rotation.y += sin(_time * 0.4 + i * 2.0) * delta * 0.06
		(_people[i].find_child("Head", true, false) as Node3D).rotation.y = sin(_time * 0.5 + i * 1.7) * 0.4
	if _float and _float.visible and _line:
		_bite -= delta
		if _bite < -1.1:  # it got away
			_bite = randf_range(2.5, 6.0)
			_line.text = "pull in the line"
		elif _bite < 0.0:
			_line.text = "PULL!"
		_float.position = _line.position * 0.62 + Vector3(0, 0.02 + sin(_time * 2.0) * 0.02 - (0.12 * absf(sin(_time * 14.0)) if _bite < 0.0 else 0.0), 0)
		_float.position.y = clampf(_float.position.y, -0.05, 0.2)


## Shared with the party's own campfire.
static func flicker(flame: Node3D, light: OmniLight3D, time: float) -> void:
	var beat := sin(time * 11.0) * 0.5 + sin(time * 17.3 + 1.0) * 0.5
	flame.scale = Vector3(1.0 - beat * 0.08, 1.0 + beat * 0.16, 1.0 + beat * 0.06)
	flame.rotation.y = sin(time * 1.7) * 0.4
	light.light_energy = 2.6 + beat * 0.45
