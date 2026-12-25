class_name CameraRig
extends Camera3D
## Orbits whoever is being played. Drag-free mouse look; the wheel zooms.

var target: Node3D
var station := 0.0
var follow_yaw := false  # turn with the wagon while driving
var height := 1.6
var distance := 9.0
var yaw := 0.0
var pitch := -0.12
var _focus := Vector3.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0028
		pitch = clampf(pitch - event.relative.y * 0.0024, -1.2, 0.45)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance * 0.9, 3.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(distance * 1.1, 40.0)


func snap() -> void:
	_focus = target.global_position


func shift(offset: Vector3) -> void:
	_focus += offset
	global_position += offset


func update(delta: float) -> void:
	# Stiffer when moving fast, or the wagon would pull out of frame.
	var gap := target.global_position - _focus
	_focus += gap * clampf(delta * 14.0, 0.0, 1.0) if gap.length() < 3.0 else gap - gap.normalized() * 2.0
	var turn := yaw + (target.global_rotation.y if follow_yaw else 0.0)
	var look := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, pitch)
	var eye := _focus + Vector3(0, height, 0) + look * Vector3(0.6 if not follow_yaw else 0.0, 0.3, distance)
	eye.y = maxf(eye.y, Trail.height_under(eye, station) + 0.5)
	global_transform = Transform3D(look, eye)
