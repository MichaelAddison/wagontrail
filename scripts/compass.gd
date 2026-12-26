class_name Compass
extends Control
## A strip of compass across the top while you are on foot, with the wagon and
## any places the party has noticed.

const HALF := 1.05  # radians shown to each side

var heading := 0.0
## Each [bearing, metres, name, color].
var marks: Array = []
var _font := ThemeDB.fallback_font


func _init() -> void:
	custom_minimum_size = Vector2(560, 58)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_marks(at: Vector3, yaw: float, places: Array) -> void:
	heading = -yaw
	marks.clear()
	for place: Array in places:
		var gap: Vector3 = place[0] - at
		marks.append([atan2(gap.x, -gap.z), Vector2(gap.x, gap.z).length(), place[1], place[2]])
	queue_redraw()


func _draw() -> void:
	var w := size.x
	draw_rect(Rect2(0, 0, w, 26), Color(0.16, 0.09, 0.13, 0.42))
	for i in 24:
		var x := _x(i * TAU / 24.0)
		if x < 0.0:
			continue
		if i % 3 == 0:
			_text(x, 20, ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][i / 3], 17 if i % 6 == 0 else 13, Color("fbeed6"))
		else:
			draw_line(Vector2(x, 9), Vector2(x, 17), Color(0.98, 0.93, 0.84, 0.45), 1.5)
	var best := -1
	for n in marks.size():
		var turn := angle_difference(heading, marks[n][0])
		var x := w * 0.5 + clampf(turn / HALF, -1.0, 1.0) * w * 0.5
		var c: Color = marks[n][3]
		draw_colored_polygon([Vector2(x, 25), Vector2(x - 7, 35), Vector2(x + 7, 35)], c)
		if absf(turn) < 0.35 and (best < 0 or absf(turn) < absf(angle_difference(heading, marks[best][0]))):
			best = n
	if best >= 0:
		_text(w * 0.5, 54, "%s, %d m" % [marks[best][2], marks[best][1]], 16, marks[best][3])


func _x(bearing: float) -> float:
	var turn := angle_difference(heading, bearing)
	return size.x * (0.5 + turn / HALF * 0.5) if absf(turn) < HALF * 0.97 else -1.0


func _text(x: float, y: float, text: String, font_size: int, color: Color) -> void:
	var half := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	draw_string(_font, Vector2(x - half, y + 1.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.1, 0.04, 0.08, 0.7))
	draw_string(_font, Vector2(x - half, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
