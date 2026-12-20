class_name Atmosphere
extends Node3D
## Night sky, moon light, fog, rain, thunder/lightning, ambient audio, flickering lamps.

const SKY_SHADER := """
shader_type sky;
uniform vec3 top_color = vec3(0.012, 0.02, 0.05);
uniform vec3 horizon_color = vec3(0.05, 0.075, 0.12);
uniform float cloud_cover = 0.3;
uniform vec3 moon_dir = vec3(0.45, 0.55, 0.7);

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

void sky() {
    vec3 d = normalize(EYEDIR);
    float h = clamp(d.y, 0.0, 1.0);
    vec3 col = mix(horizon_color, top_color, pow(h, 0.45));
    if (d.y < 0.0) {
        col = horizon_color * (1.0 + d.y * 0.6);
    }
    float r = hash13(floor(d * 160.0));
    float star = step(0.9965, r) * smoothstep(0.02, 0.35, d.y);
    col += vec3(star) * (1.0 - cloud_cover) * 0.9;
    vec3 md = normalize(moon_dir);
    float md_dot = dot(d, md);
    float moon = smoothstep(0.9993, 0.9997, md_dot);
    float halo = pow(max(md_dot, 0.0), 80.0) * 0.25;
    col += vec3(0.75, 0.82, 1.0) * (moon * (1.0 - cloud_cover * 0.7) + halo * (1.0 - cloud_cover * 0.5));
    COLOR = col;
}
"""

const MOON_ENERGY := 0.55

var env: Environment
var world_env: WorldEnvironment
var moon: DirectionalLight3D
var rain: GPUParticles3D
var sky_mat: ShaderMaterial
var rain_audio: AudioStreamPlayer
var wind_audio: AudioStreamPlayer
var drone_audio: AudioStreamPlayer
var thunder_audio: AudioStreamPlayer

var _rain_on: bool = true
var _next_lightning: float = 15.0
var _flicker_t: float = 0.0
var _lod_t: float = 0.0


func setup() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var shader := Shader.new()
	shader.code = SKY_SHADER
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = shader
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.14, 0.18, 0.3)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.07, 0.09, 0.13)
	env.fog_density = 0.013
	env.fog_sky_affect = 0.35
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	moon = DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-50.0, -40.0, 0.0)
	moon.light_color = Color(0.55, 0.65, 0.95)
	moon.light_energy = MOON_ENERGY
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 80.0
	add_child(moon)
	sky_mat.set_shader_parameter("moon_dir", moon.global_transform.basis.z)

	_make_rain()
	rain_audio = _loop("rain", -9.0)
	wind_audio = _loop("wind", -11.0)
	drone_audio = _loop("drone", -17.0)
	thunder_audio = AudioStreamPlayer.new()
	thunder_audio.stream = AudioBank.get_stream("thunder")
	thunder_audio.volume_db = -3.0
	add_child(thunder_audio)
	set_rain(GameState.rain_enabled)
	set_quality(GameState.quality)


func _loop(sound: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = AudioBank.get_stream(sound, true)
	p.volume_db = db
	add_child(p)
	p.play()
	return p


func _make_rain() -> void:
	# GPU particles: the rain costs almost no CPU time
	rain = GPUParticles3D.new()
	rain.top_level = true
	rain.amount = 600
	rain.lifetime = 0.55
	rain.preprocess = 1.0
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-16, -16, -16), Vector3(32, 20, 32))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(14.0, 0.2, 14.0)
	pm.direction = Vector3(0.1, -1.0, 0.05)
	pm.spread = 2.0
	pm.gravity = Vector3(0.0, -30.0, 0.0)
	pm.initial_velocity_min = 18.0
	pm.initial_velocity_max = 22.0
	rain.process_material = pm
	var m := BoxMesh.new()
	m.size = Vector3(0.012, 0.5, 0.012)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.85, 1.0, 0.3)
	m.material = mat
	rain.draw_pass_1 = m
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rain)


func set_rain(on: bool) -> void:
	_rain_on = on
	GameState.rain_enabled = on
	Mats.set_wetness(0.95 if on else 0.12)
	if rain == null:
		return
	rain.emitting = on
	rain.visible = on
	rain_audio.volume_db = -9.0 if on else -80.0
	env.fog_density = 0.017 if on else 0.011
	sky_mat.set_shader_parameter("cloud_cover", 0.85 if on else 0.25)
	moon.light_energy = MOON_ENERGY * (0.8 if on else 1.0)
	_next_lightning = randf_range(8.0, 20.0)


func set_quality(q: int) -> void:
	match q:
		0:
			rain.amount = 250
			moon.shadow_enabled = false
			env.glow_enabled = false
		1:
			rain.amount = 450
			moon.shadow_enabled = true
			moon.directional_shadow_max_distance = 60.0
			env.glow_enabled = false
		_:
			rain.amount = 650
			moon.shadow_enabled = true
			moon.directional_shadow_max_distance = 90.0
			env.glow_enabled = true


func _process(delta: float) -> void:
	if env == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		rain.global_position = cam.global_position + Vector3(0.0, 11.0, 0.0)
	_lod_t -= delta
	if _lod_t <= 0.0:
		_lod_t = 0.3
		if cam != null:
			var cp := cam.global_position
			for l in get_tree().get_nodes_in_group("lod_light"):
				var ll := l as Light3D
				if ll != null:
					ll.visible = ll.global_position.distance_squared_to(cp) < 3600.0
	_flicker_t -= delta
	if _flicker_t <= 0.0:
		_flicker_t = 0.07
		for l in get_tree().get_nodes_in_group("flicker"):
			var light := l as Light3D
			if light == null or not light.visible:
				continue
			var base: float = light.get_meta("base_energy", 1.5)
			var r := randf()
			light.light_energy = base * (randf_range(0.15, 0.5) if r < 0.07 else randf_range(0.85, 1.05))
	if _rain_on:
		_next_lightning -= delta
		if _next_lightning <= 0.0:
			_next_lightning = randf_range(18.0, 45.0)
			_lightning()


func _lightning() -> void:
	var base := moon.light_energy
	var t := create_tween()
	t.tween_property(moon, "light_energy", 3.2, 0.05)
	t.tween_property(moon, "light_energy", base, 0.12)
	t.tween_property(moon, "light_energy", 2.4, 0.04)
	t.tween_property(moon, "light_energy", base, 0.35)
	get_tree().create_timer(randf_range(0.6, 3.0)).timeout.connect(func() -> void:
		if is_instance_valid(thunder_audio):
			thunder_audio.pitch_scale = randf_range(0.8, 1.1)
			thunder_audio.play())
