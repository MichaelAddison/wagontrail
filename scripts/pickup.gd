extends Node3D
## Something to gather on foot: berries, timber, or an abandoned crate.

signal taken

const PROMPTS := {"berry_bush": "pick berries", "log": "cut timber", "crate": "search the crate"}

var kind := "berry_bush"


func _ready() -> void:
	add_to_group("pickups")
	add_child(load("res://assets/models/%s.glb" % kind).instantiate())


func prompt() -> String:
	return PROMPTS[kind]


func take() -> void:
	match kind:
		"berry_bush":
			Game.find("food", 6, "You gather 6 lb of berries.")
		"log":
			if Game.supplies.tools <= 0:
				Game.message.emit("You need tools to work this timber.")
				return
			Game.find("spare_parts", 1, "You shape the timber into a spare wagon part.")
		"crate":
			match absi(hash(get_parent().name)) % 4:
				0: Game.find("medicine", 1, "Inside the crate: a dose of medicine.")
				1: Game.find("ammunition", 10, "Inside the crate: 10 rounds of ammunition.")
				2: Game.find("clothing", 1, "Inside the crate: a set of warm clothing.")
				3: Game.find("food", 25, "Inside the crate: 25 lb of flour and bacon.")
	remove_from_group("pickups")
	taken.emit()
	queue_free()
