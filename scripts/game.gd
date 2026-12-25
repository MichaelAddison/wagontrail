extends Node
## Autoload "Game": the state of the journey, with no scene knowledge.
##
## Everything here is plain data changed through functions, so a multiplayer
## host can own it and send it to clients later.

signal message(text: String)
signal halted(reason: String)
signal bandits_spotted
signal journey_ended(won: bool)

## Wagons covered roughly this much a day. In long haul the calendar follows
## the odometer, so the whole trail takes about 145 days.
const METRES_PER_DAY := 24_000.0
const START_DATE := {"year": 1850, "month": 4, "day": 15}

const GOODS := {  # price in dollars, per-purchase amount
	"food": {"name": "Food (lb)", "price": 5.0, "lot": 50},
	"clothing": {"name": "Clothing (sets)", "price": 8.0, "lot": 1},
	"ammunition": {"name": "Ammunition (rounds)", "price": 4.0, "lot": 20},
	"medicine": {"name": "Medicine (doses)", "price": 6.0, "lot": 1},
	"spare_parts": {"name": "Spare wagon parts", "price": 12.0, "lot": 1},
	"tools": {"name": "Tools (kits)", "price": 15.0, "lot": 1},
	"trade_goods": {"name": "Trade goods", "price": 5.0, "lot": 1},
}
const ILLNESSES := ["cholera", "dysentery", "mountain fever", "measles"]
const WEATHER := {  # haze multiplier, light, wagon speed
	"clear": {"name": "Clear", "haze": 1.0, "light": 1.0, "speed": 1.0},
	"hazy": {"name": "Hazy", "haze": 2.4, "light": 0.9, "speed": 1.0},
	"rain": {"name": "Rain", "haze": 4.0, "light": 0.5, "speed": 0.8},
	"storm": {"name": "Thunderstorm", "haze": 7.0, "light": 0.3, "speed": 0.55},
}

var money := 400.0
var supplies := {}
var party: Array = []
var days := 0.27  # since midnight on START_DATE; 0.27 is about 6:30 am
var weather := "clear"
var broken := false
var station := 130.0
var over := false
var save_path := "user://journey.json"
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.randomize()
	reset()


func reset() -> void:
	money = 400.0
	supplies = {}
	for id: String in GOODS:
		supplies[id] = 0
	party = []
	for n in ["You", "Abigail", "Josiah", "Clara"]:
		party.append({"name": n, "health": 100.0, "illness": ""})
	days = 0.27
	weather = "clear"
	broken = false
	station = 130.0
	over = false


# --- time -------------------------------------------------------------------

func hour() -> float:
	return fposmod(days, 1.0) * 24.0


func date_text() -> String:
	const MONTHS := ["January", "February", "March", "April", "May", "June", "July",
		"August", "September", "October", "November", "December"]
	var start := Time.get_unix_time_from_datetime_dict(START_DATE)
	var d := Time.get_date_dict_from_unix_time(start + int(days) * 86400)
	return "%s %d, %d" % [MONTHS[d.month - 1], d.day, d.year]


func pass_time(amount: float) -> void:
	if over:
		return
	var before := int(days)
	days += amount
	for i in int(days) - before:
		_new_day()


func alive() -> Array:
	return party.filter(func(p: Dictionary) -> bool: return p.health > 0.0)


func _new_day() -> void:
	var people := alive()
	var need := people.size() * 2
	var fed: bool = supplies.food >= need
	supplies.food = maxi(supplies.food - need, 0)
	var cold: bool = supplies.clothing < people.size() and weather in ["rain", "storm"]
	for p: Dictionary in people:
		var change := 3.0
		if not fed:
			change -= 11.0
		if cold:
			change -= 4.0
		if p.illness != "":
			change -= 9.0
			if rng.randf() < 0.12:
				message.emit("%s has recovered from %s." % [p.name, p.illness])
				p.illness = ""
		p.health = clampf(p.health + change, 0.0, 100.0)
		if p.health <= 0.0:
			message.emit("%s has died%s." % [p.name, " of " + p.illness if p.illness != "" else ""])
			halted.emit("A death in the party")
	if not fed:
		message.emit("There is not enough food. Hunt or gather along the trail.")
	if alive().is_empty():
		_end(false)
		return
	_roll_events(fed, cold)


func _roll_events(fed: bool, cold: bool) -> void:
	if rng.randf() < 0.35:
		weather = ["clear", "clear", "clear", "hazy", "hazy", "rain", "storm"][rng.randi() % 7]
		if weather == "storm":
			message.emit("A thunderstorm rolls in. The going will be slow.")
	var risk := 0.025 + (0.04 if not fed else 0.0) + (0.03 if cold else 0.0)
	var well := alive().filter(func(p: Dictionary) -> bool: return p.illness == "")
	if rng.randf() < risk and not well.is_empty():
		var p: Dictionary = well[rng.randi() % well.size()]
		p.illness = ILLNESSES[rng.randi() % ILLNESSES.size()]
		message.emit("%s has fallen ill with %s." % [p.name, p.illness])
		halted.emit("Sickness")
	elif rng.randf() < 0.035:
		break_wagon()
	elif rng.randf() < 0.035:
		message.emit("Riders in the brush. Bandits!")
		halted.emit("Bandits")
		bandits_spotted.emit()


func break_wagon() -> void:
	broken = true
	message.emit("A wheel has given way. The wagon cannot move until it is repaired.")
	halted.emit("Broken wheel")


# --- choices ----------------------------------------------------------------

func buy(id: String, markup := 1.0) -> bool:
	var cost: float = GOODS[id].price * markup
	if money < cost:
		return false
	money -= cost
	supplies[id] += GOODS[id].lot
	return true


func sell(id: String) -> bool:
	if supplies[id] < GOODS[id].lot:
		return false
	supplies[id] -= GOODS[id].lot
	# Trade goods earn a profit further west; everything else sells at a loss.
	money += GOODS[id].price * (1.0 + 2.0 * station / Trail.length if id == "trade_goods" else 0.5)
	return true


func repair() -> void:
	if not broken:
		return
	if supplies.spare_parts > 0:
		supplies.spare_parts -= 1
		message.emit("You fit a spare. The wagon is ready to roll.")
	elif supplies.tools > 0:
		broken = false
		message.emit("With no spare parts, you spend two days carving a new wheel.")
		pass_time(2.0)
		return
	else:
		message.emit("No spare parts and no tools. You lose five days trading for help.")
		broken = false
		pass_time(5.0)
		return
	broken = false


func treat() -> void:
	for p: Dictionary in alive():
		if p.illness != "":
			if supplies.medicine <= 0:
				message.emit("There is no medicine left.")
				return
			supplies.medicine -= 1
			message.emit("%s is given medicine and begins to mend." % p.name)
			p.illness = ""
			return
	message.emit("Nobody is ill.")


func find(id: String, amount: int, text: String) -> void:
	supplies[id] += amount
	message.emit(text)


func robbed() -> void:
	var had := supplies.keys().filter(func(k: String) -> bool: return supplies[k] > 0)
	if had.is_empty():
		message.emit("The bandits find nothing worth taking.")
		return
	var id: String = had[rng.randi() % had.size()]
	var lost: int = ceili(supplies[id] * 0.3)
	supplies[id] -= lost
	message.emit("A bandit makes off with supplies: %d %s." % [lost, GOODS[id].name.to_lower()])


func arrive() -> void:
	_end(true)


func _end(won: bool) -> void:
	if not over:
		over = true
		journey_ended.emit(won)


# --- saving -----------------------------------------------------------------

func save() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"money": money, "supplies": supplies, "party": party,
		"days": days, "weather": weather, "broken": broken, "station": station}))


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func load_save() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not data is Dictionary or not data.has_all(["money", "supplies", "party", "days", "weather", "broken", "station"]):
		return false
	reset()
	money = data.money
	for id: String in GOODS:
		supplies[id] = int(data.supplies.get(id, 0))  # JSON turns ints into floats
	party = data.party
	days = data.days
	weather = data.weather if data.weather in WEATHER else "clear"
	broken = data.broken
	station = data.station
	return true
