extends GPUParticles3D
## A thin column of smoke, tall enough to be seen from the road.

static var _shared: Array = []
## Smoke has no light of its own, so Daylight sets this as the day goes by.
static var tint := Color.WHITE


func _init() -> void:
	if _shared.is_empty():
		_shared = [_motion(), _puff()]
	amount = 60
	lifetime = 15.0
	preprocess = 15.0
	process_material = _shared[0]
	draw_pass_1 = _shared[1]
	visibility_aabb = AABB(Vector3(-20, -2, -20), Vector3(50, 60, 40))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(_delta: float) -> void:
	_shared[1].material.albedo_color = tint


static func _motion() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0.18, 1, 0.05)
	m.spread = 4.0
	m.initial_velocity_min = 2.0
	m.initial_velocity_max = 2.6
	m.gravity = Vector3(0.06, 0, 0.02)
	m.angle_max = 360.0
	m.scale_min = 0.7
	m.scale_max = 1.3
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.12))
	grow.add_point(Vector2(1, 1.0))
	m.scale_curve = CurveTexture.new()
	m.scale_curve.curve = grow
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.92, 0.86, 0.8, 0.0), Color(0.92, 0.88, 0.84, 0.16), Color(0.9, 0.88, 0.88, 0.0)])
	fade.offsets = PackedFloat32Array([0.0, 0.12, 1.0])
	m.color_ramp = GradientTexture1D.new()
	m.color_ramp.gradient = fade
	return m


static func _puff() -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(3.4, 3.4)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft_dot()
	mesh.material = mat
	return mesh


## A round, soft-edged dot, also used for fireflies.
static func soft_dot() -> GradientTexture2D:
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	dot.width = 64
	dot.height = 64
	dot.gradient = Gradient.new()
	dot.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	dot.gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	return dot
