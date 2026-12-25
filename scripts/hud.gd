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
var compass := Compass.new()

var _root := Control.new()
var _shade := ColorRect.new()  # black for passing time, red for a wound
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
	_root.add_child(compass)
	compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 14)
	compass.hide()
	_shade.color = Color(0, 0, 0, 0)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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


## Darkens the screen, or clears it again. Can be awaited.
func fade(to: float, seconds: float) -> void:
	_shade.color = Color(0, 0, 0, _shade.color.a)
	var t := create_tween()
	t.tween_property(_shade, "color:a", to, seconds)
	await t.finished


func flash() -> void:
	if _shade.color.a > 0.0 and _shade.color.r == 0.0:
		return
	_shade.color = Color(0.6, 0.08, 0.05, 0.45)
	create_tween().tween_property(_shade, "color:a", 0.0, 0.7)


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
	for id: String in Game.FINDS:
		if Game.supplies[id] > 0:
			lines.append("%s  %d" % [Game.FINDS[id].name, Game.supplies[id]])
	stores.text = "\n".join(lines)


# --- panels -----------------------------------------------------------------

func _open_panel(title: String, body: String, beside := false) -> VBoxContainer:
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
	text.custom_minimum_size.x = 380 if beside else 620
	text.add_theme_color_override("font_color", DIM)
	col.add_child(text)
	_root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT if beside else Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE, 24 if beside else 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_END if beside else Control.GROW_DIRECTION_BOTH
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
	if action.is_valid():
		b.pressed.connect(action)
	return b


## A page of text with a button for each [label, action].
func ask(title: String, text: String, options: Array, beside := false) -> void:
	var col := _open_panel(title, text, beside)
	for option: Array in options:
		col.add_child(_button(option[0], option[1]))
	col.get_child(2).grab_focus()


## What the party has found, with a gap for every diary page still out there.
func show_journal(done: Callable) -> void:
	var kinds := {}
	for kind: String in Game.visited.values():
		kinds[kind] = kinds.get(kind, 0) + 1
	var lines := ["%d of %d pages of Ruth Tolliver's diary." % [Game.pages.size(), Story.PAGES.size()]]
	lines.append("%d places visited%s" % [Game.visited.size(), "." if kinds.is_empty() else ": " + ", ".join(kinds.keys().map(func(k: String) -> String: return "%s %d" % [Sites.KINDS[k].name.to_lower(), kinds[k]])) + "."])
	if not Game.tally.is_empty():
		lines.append("Taken: " + ", ".join(Game.tally.keys().map(func(k: String) -> String: return "%s %d" % [k, Game.tally[k]])) + ".")
	if Game.carved > 0:
		lines.append("Your names are cut in the rock at %d place%s." % [Game.carved, "" if Game.carved == 1 else "s"])
	if Game.dog:
		lines.append("Button is with you.")
	var col := _open_panel("Journal", "\n".join(lines))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	for i in Story.PAGES.size():
		var page: Dictionary = Story.PAGES[i]
		var found := Game.pages.has(i)
		var b := _button("%d.  %s" % [i + 1, page.title if found else "missing, near mile %d" % roundi(page.station / Trail.MILE)], func() -> void:
			ask(page.title, page.text, [["Back", func() -> void: show_journal(done)]]))
		b.disabled = not found
		b.custom_minimum_size.x = 306
		grid.add_child(b)
	var shut := _button("Close", func() -> void:
		close_panel()
		done.call())
	col.add_child(shut)
	shut.grab_focus()


func show_title() -> void:
	var col := _open_panel("Fjord", "Independence, Missouri. April 1850. Two thousand miles of open country lie between your family and a new life in Oregon City.\n\nThe oxen walk on by themselves. You guide them.\n\nA/D or Left/Right  steer      Shift  change pace      Space  stop or go\nT  long haul      S  back up      E  leave or board the wagon\n\nOn foot, the land is yours for 500 feet either side of the road.\nW/A/S/D  walk      Shift  run      C  crouch      F  gather, talk, search\nRight click  aim      Left click  fire      G  make camp      Q  lantern\n\nJ  journal      R  repair      H  treat the sick      B  trade at a fort      F5  save\nMouse looks, wheel zooms, Esc frees the pointer.")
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
		("%s. %d of %d in your party made it to a new life in Oregon." % [Game.date_text(), alive, Game.party.size()] + Story.epilogue(Game.pages.size(), Game.dog)) if won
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
	if Game.supplies.hides > 0:
		var pelts := _button("Sell %s for $%.2f" % [Game.amount("hides", Game.supplies.hides), Game.supplies.hides * Game.HIDE_PRICE], Callable())
		pelts.pressed.connect(func() -> void:
			Game.sell_hides()
			pelts.hide()
			update.call())
		col.add_child(pelts)
	var done := _button("Take the reins", func() -> void:
		store_open = false
		close_panel()
		store_closed.emit())
	col.add_child(done)
	done.grab_focus()
