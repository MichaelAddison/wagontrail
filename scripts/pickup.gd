extends Node3D
## Something to do on foot: a plant to pick, or a spot at one of the places.
## Set kind for a plant, or text and action for anything else.

signal taken

## [prompt, supply, amount, message]
const PLANTS := {
	"berry_bush": ["pick berries", "food", 6, "You gather 6 lb of berries."],
	"wild_onion": ["dig up wild onions", "food", 3, "Wild onions, 3 lb. They will help the stew."],
	"mushroom": ["pick mushrooms", "food", 3, "A hatful of mushrooms, 3 lb."],
	"prickly_pear": ["pick prickly pears", "food", 4, "4 lb of prickly pear, and one thorn in your thumb."],
	"yarrow": ["gather yarrow", "herbs", 1, "A handful of yarrow. Three make a dose of medicine."],
	"firewood": ["gather firewood", "firewood", 1, "An armful of firewood."],
}

var kind := ""
var text := ""
var action: Callable
var reach := 2.8
## Stays after use, such as a fishing spot.
var keep := false


func _ready() -> void:
	add_to_group("pickups")
	if kind != "":
		add_child(World.model(kind).instantiate())


func prompt() -> String:
	return PLANTS[kind][0] if kind in PLANTS else {"log": "cut timber", "crate": "search the crate"}.get(kind, text)


func take() -> void:
	if action.is_valid():
		action.call()
		if not keep:
			_finish(false)
		return
	match kind:
		"log":
			if Game.supplies.tools <= 0:
				Game.message.emit("You need tools to shape this timber. You break off some firewood.")
				Game.find("firewood", 2, "")
			else:
				Game.find("spare_parts", 1, "You shape the timber into a spare wagon part.")
		"crate":
			match absi(hash(get_parent().name)) % 4:
				0: Game.find("medicine", 1, "Inside the crate: a dose of medicine.")
				1: Game.find("ammunition", 10, "Inside the crate: 10 rounds of ammunition.")
				2: Game.find("clothing", 1, "Inside the crate: a set of warm clothing.")
				3: Game.find("food", 25, "Inside the crate: 25 lb of flour and bacon.")
		_:
			var plant: Array = PLANTS[kind]
			Game.find(plant[1], plant[2], plant[3])
	_finish(true)


func _finish(vanish: bool) -> void:
	remove_from_group("pickups")
	taken.emit()
	if vanish:
		queue_free()
