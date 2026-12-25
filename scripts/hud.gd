class_name Hud
extends CanvasLayer
## All on-screen text, plus the store and the title and ending screens.

signal store_closed
signal begin(load_saved: bool)

const INK := Color("fbeed6")
const DIM := Color("e6cfae")
const PANEL := Color(0.16, 0.09, 0.13, 0.62)

var status := _label(22)
var party := _label(17)
var stores := _label(17)
var prompt := _label(20)
var journal := _label(18)
var crosshair := _label(26)
var progress := ProgressBar.new()
var store_open := false

var _root := Control.new()
var _log: Array = []
var _panel: PanelContainer
var _markup := 1.0


func _ready() -> void:
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_pin(status, Control.PRESET_TOP_LEFT)
	_pin(party, Control.PRESET_BOTTOM_LEFT)
	_pin(stores, Control.PRESET_BOTTOM_RIGHT)
	_pin(prompt, Control.PRESET_CENTER_BOTTOM)
	_pin(journal, Control.PRESET_TOP_RIGHT)
	_pin(crosshair, Control.PRESET_CENTER)
	stores.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	journal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.text = "+"
	progress.show_percentage = false
	progress.custom_minimum_size.y = 5
	progress.add_theme_stylebox_override("background", _box(Color(0, 0, 0, 0.25), 0))
	progress.add_theme_stylebox_override("fill", _box(Color("ffb066"), 0))
	_root.add_child(progress)
	progress.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	Game.message.connect(say)


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_shadow_color", Color(0.1, 0.04, 0.08, 0.7))
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


func _pin(l: Control, preset: Control.LayoutPreset) -> void:
	_root.add_child(l)
	l.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 24)
	l.grow_horizontal = {Control.PRESET_TOP_LEFT: Control.GROW_DIRECTION_END, Control.PRESET_BOTTOM_LEFT: Control.GROW_DIRECTION_END,
		Control.PRESET_CENTER_BOTTOM: Control.GROW_DIRECTION_BOTH, Control.PRESET_CENTER: Control.GROW_DIRECTION_BOTH}.get(preset, Control.GROW_DIRECTION_BEGIN)
	l.grow_vertical = Control.GROW_DIRECTION_END if preset in [Control.PRESET_TOP_LEFT, Control.PRESET_TOP_RIGHT] else Control.GROW_DIRECTION_BEGIN


func _box(color: Color, pad: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.set_corner_radius_all(6 if pad else 0)
	b.set_content_margin_all(pad)
	return b


func say(text: String) -> void:
	_log.append([text, Time.get_ticks_msec() + 9000])
	if _log.size() > 5:
		_log.pop_front()


func refresh(wagon: Wagon) -> void:
	_log = _log.filter(func(e: Array) -> bool: return e[1] > Time.get_ticks_msec())
	journal.text = "\n".join(_log.map(func(e: Array) -> String: return e[0]))
	var s := wagon.station
	var next := Trail.next_landmark(s)
	var h := Game.hour()
	status.text = "%s   %d:%02d\n%s, %s\nMile %.1f of %.0f\n%s in %.1f miles" % [
		Game.date_text(), int(h), int(fposmod(h, 1.0) * 60.0), Biomes.at(s).name, Game.WEATHER[Game.weather].name.to_lower(),
		s / Trail.MILE, Trail.length / Trail.MILE, next.name, maxf(next.station - s, 0.0) / Trail.MILE]
	progress.value = s / Trail.length * 100.0
	var lines := []
	for p: Dictionary in Game.party:
		var state := "%d%%" % ceili(p.health) if p.health > 0.0 else "dead"
		lines.append("%s  %s%s" % [p.name, state, "  (%s)" % p.illness if p.illness != "" else ""])
	party.text = "\n".join(lines)
	lines = ["$%.2f" % Game.money]
	for id: String in Game.GOODS:
		lines.append("%s  %d" % [Game.GOODS[id].name, Game.supplies[id]])
	stores.text = "\n".join(lines)


# --- panels -----------------------------------------------------------------

func _open_panel(title: String, body: String) -> VBoxContainer:
	close_panel()
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _box(Color(PANEL, 0.88), 32))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_panel.add_child(col)
	var head := _label(34)
	head.text = title
	col.add_child(head)
	var text := _label(18)
	text.text = body
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 620
	text.add_theme_color_override("font_color", DIM)
	col.add_child(text)
	_root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	crosshair.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return col


func close_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null


func panel_open() -> bool:
	return _panel != null


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(action)
	return b


func show_title() -> void:
	var col := _open_panel("Fjord", "Independence, Missouri. April 1850. Two thousand miles of open country lie between your family and a new life in Oregon City.\n\nW/S  drive      A/D  steer      Shift  change pace      T  long haul\nE  leave or board the wagon      F  gather      Left click  fire rifle\nR  repair      H  treat the sick      B  trade at a fort      F5  save\nMouse looks, wheel zooms, Esc frees the pointer.")
	var start := _button("Outfit a new wagon", func() -> void:
		close_panel()
		begin.emit(false))
	col.add_child(start)
	if Game.has_save():
		col.add_child(_button("Continue the journey", func() -> void:
			close_panel()
			begin.emit(true)))
	start.grab_focus()


func show_ending(won: bool) -> void:
	var alive := Game.alive().size()
	var col := _open_panel("Oregon City" if won else "The trail ends here",
		"%s. %d of %d in your party made it to a new life in Oregon." % [Game.date_text(), alive, Game.party.size()] if won
		else "%s. Your party rests beside the trail, %.0f miles from Independence." % [Game.date_text(), Game.station / Trail.MILE])
	col.add_child(_button("Begin again", func() -> void:
		close_panel()
		show_title()))


## The outfitter. Forts further west charge more.
func show_store(place: String, markup: float) -> void:
	store_open = true
	_markup = markup
	var col := _open_panel(place, "Four people eat about 8 lb of food a day, and the journey takes some 145 days. Hunting and gathering must make up the rest.")
	var purse := _label(22)
	col.add_child(purse)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	var counts := {}
	var update := func() -> void:
		purse.text = "You have $%.2f" % Game.money
		for id: String in counts:
			counts[id].text = str(Game.supplies[id])
	for id: String in Game.GOODS:
		var good: Dictionary = Game.GOODS[id]
		for text: String in [good.name, "$%.2f for %d" % [good.price * markup, good.lot]]:
			var l := _label(18)
			l.text = text
			grid.add_child(l)
		counts[id] = _label(18)
		counts[id].custom_minimum_size.x = 60
		counts[id].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(counts[id])
		grid.add_child(_button("Buy", func() -> void:
			Game.buy(id, _markup)
			update.call()))
		grid.add_child(_button("Sell", func() -> void:
			Game.sell(id)
			update.call()))
	update.call()
	var done := _button("Take the reins", func() -> void:
		store_open = false
		close_panel()
		store_closed.emit())
	col.add_child(done)
	done.grab_focus()
