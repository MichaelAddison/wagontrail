class_name Daylight
extends WorldEnvironment
## Sun, sky, haze and rain, driven by the clock and the weather.
##
## The haze takes the colour of the sky at the horizon, so each ridge fades a
## little further into it. That layering is most of the look.

const LATITUDE := deg_to_rad(42.0)
const SKY := preload("res://assets/shaders/sky.gdshader")
## Sun height (sine), then: zenith, middle sky, horizon, sun light, ambient, energy
const KEYS := [
	[-0.30, "0b1030", "1a2250", "35386b", "8fa3d8", "3a4a80", 0.10],
	[-0.10, "1d1d4d", "533a6e", "b3566a", "c987a0", "5a4a80", 0.14],
	[0.03, "3a3f78", "b8607a", "ff9a56", "ff9048", "8a6488", 1.00],
	[0.16, "4a7097", "dc9a86", "ffc27d", "ffb066", "a08a98", 1.55],
	[0.42, "3f86b4", "94bcc0", "f6dcae", "ffe2b0", "a0adb8", 1.75],
	[1.00, "2f7ab4", "7fb8cc", "e8e2c4", "fff2d8", "a8b8c8", 1.85],
]

@onready var sun: DirectionalLight3D = $Sun
@onready var rain: GPUParticles3D = $Rain

var _sky := ShaderMaterial.new()
var _haze := 1.0
var _light := 1.0
var _fireflies := GPUParticles3D.new()


func _ready() -> void:
	_sky.shader = SKY
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = _sky
	env.sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.18
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.1
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssao_enabled = true
		env.ssao_intensity = 1.6
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.0012
		env.volumetric_fog_anisotropy = 0.7
		env.volumetric_fog_length = 180.0
		env.volumetric_fog_sky_affect = 0.0
	environment = env
	rain.process_material = _rain_material()
	_make_fireflies()


func _make_fireflies() -> void:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(26, 1.6, 26)
	m.gravity = Vector3.ZERO
	m.initial_velocity_max = 0.5
	m.spread = 180.0
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 0.6
	var blink := Gradient.new()
	blink.colors = PackedColorArray([Color(1, 0.9, 0.4, 0), Color(1, 0.9, 0.4, 1), Color(1, 0.8, 0.3, 0.1), Color(1, 0.9, 0.4, 1), Color(1, 0.9, 0.4, 0)])
	blink.offsets = PackedFloat32Array([0.0, 0.2, 0.5, 0.75, 1.0])
	m.color_ramp = GradientTexture1D.new()
	m.color_ramp.gradient = blink
	var quad := QuadMesh.new()
	quad.size = Vector2(0.13, 0.13)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(2.2, 2.0, 1.2)
	mat.albedo_texture = Site.Smoke.soft_dot()
	quad.material = mat
	_fireflies.process_material = m
	_fireflies.draw_pass_1 = quad
	_fireflies.amount = 90
	_fireflies.lifetime = 7.0
	_fireflies.preprocess = 4.0
	_fireflies.emitting = false
	_fireflies.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 20, 60))
	add_child(_fireflies)


func _rain_material() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(22, 1, 22)
	m.direction = Vector3(0.12, -1, 0)
	m.spread = 2.0
	m.initial_velocity_min = 22.0
	m.initial_velocity_max = 27.0
	m.gravity = Vector3.ZERO
	return m


## Skips the slow change between weathers, after a jump to a new place.
func snap() -> void:
	_haze = Game.WEATHER[Game.weather].haze
	_light = Game.WEATHER[Game.weather].light


## Direction towards the sun. Scene axes: east is +x, north is -z.
static func sun_direction(hour: float, day_of_year: float) -> Vector3:
	var turn := (hour - 12.0) / 24.0 * TAU
	var tilt := deg_to_rad(23.44) * sin(TAU * (day_of_year - 80.0) / 365.0)
	var up := sin(LATITUDE) * sin(tilt) + cos(LATITUDE) * cos(tilt) * cos(turn)
	var east := -cos(tilt) * sin(turn)
	var north := cos(LATITUDE) * sin(tilt) - sin(LATITUDE) * cos(tilt) * cos(turn)
	return Vector3(east, up, -north).normalized()


func update(delta: float, camera: Camera3D) -> void:
	var mood: Dictionary = Game.WEATHER[Game.weather]
	_haze = lerpf(_haze, mood.haze, minf(delta * 0.4, 1.0))
	_light = lerpf(_light, mood.light, minf(delta * 0.4, 1.0))
	var to_sun := sun_direction(Game.hour(), 105.0 + Game.days)
	var k := 0
	while k < KEYS.size() - 2 and to_sun.y > KEYS[k + 1][0]:
		k += 1
	var t := clampf(inverse_lerp(KEYS[k][0], KEYS[k + 1][0], to_sun.y), 0.0, 1.0)
	var c: Array[Color] = []
	for i in range(1, 6):
		var col := Color(KEYS[k][i]).lerp(Color(KEYS[k + 1][i]), t)
		var grey := Color.from_hsv(col.h, col.s * 0.35, col.v * 0.62)
		c.append(grey.lerp(col, clampf(_light, 0.0, 1.0)))
	_sky.set_shader_parameter("top", c[0])
	_sky.set_shader_parameter("middle", c[1])
	_sky.set_shader_parameter("horizon", c[2])
	_sky.set_shader_parameter("sun_color", c[3])
	_sky.set_shader_parameter("sun_dir", to_sun)
	_sky.set_shader_parameter("stars", smoothstep(-0.05, -0.25, to_sun.y) * _light)
	_sky.set_shader_parameter("cover", lerpf(0.75, 0.42, _light))
	# After dusk the same light becomes the moon, opposite the sun.
	var source := to_sun if to_sun.y > -0.06 else Vector3(-to_sun.x, maxf(-to_sun.y, 0.25), -to_sun.z)
	source.y = maxf(source.y, 0.02)
	sun.look_at_from_position(Vector3.ZERO, -source, Vector3.UP)
	sun.light_color = c[3]
	sun.light_energy = lerpf(KEYS[k][6], KEYS[k + 1][6], t) * _light
	environment.ambient_light_color = c[4]
	environment.ambient_light_energy = lerpf(0.5, 0.75, clampf(to_sun.y * 3.0 + 0.5, 0.0, 1.0))
	environment.fog_light_color = c[2].lerp(c[1], 0.35)
	environment.fog_light_energy = 1.0
	environment.fog_density = 0.00012 * _haze
	var lit := clampf(sun.light_energy * 0.5 + 0.14, 0.0, 1.0)
	Site.Smoke.tint = Color(lit, lit, lit).lerp(c[3], 0.25 * lit)
	rain.emitting = Game.weather in ["rain", "storm"]
	rain.global_position = camera.global_position + Vector3(0, 14, 0)
	_fireflies.emitting = to_sun.y < -0.05 and not rain.emitting and Biomes.at(Game.station).scatter.grass > 500
	_fireflies.global_position = camera.global_position
