class_name CameraRig
extends Camera3D
## Orbits whoever is being played. Drag-free mouse look; the wheel zooms.

const FOV := 62.0

var world: World
var target: Node3D
var station := 0.0
var follow_yaw := false  # turn with the wagon while driving
var height := 1.6
var distance := 9.0
var side := 0.0  # looking over a shoulder
var yaw := 0.0
var pitch := -0.12
var aiming := false
var _focus := Vector3.ZERO
var _aim := 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var feel := lerpf(1.0, 0.45, _aim)
		yaw -= event.relative.x * 0.0028 * feel
		pitch = clampf(pitch - event.relative.y * 0.0024 * feel, -1.2, 0.6)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance * 0.9, 2.0)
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
	_aim = move_toward(_aim, 1.0 if aiming else 0.0, delta * 6.0)
	fov = lerpf(FOV, 34.0, _aim)
	var turn := yaw + (target.global_rotation.y if follow_yaw else 0.0)
	var look := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, pitch)
	var pivot := _focus + Vector3(0, height + _aim * 0.1, 0)
	var eye := pivot + look * Vector3(lerpf(side, 0.8, _aim), 0.3 * (1.0 - _aim), lerpf(distance, 2.4, _aim))
	if not follow_yaw:  # on foot, come in closer rather than go through a wall
		var ray := PhysicsRayQueryParameters3D.create(pivot, eye, 0b11)
		var wall := get_world_3d().direct_space_state.intersect_ray(ray)
		if wall:
			eye = pivot.lerp(wall.position, 0.88)
	eye.y = maxf(eye.y, world.height_under(eye, station) + 0.4)
	global_transform = Transform3D(look, eye)
