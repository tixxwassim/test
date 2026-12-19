class_name Mats
extends RefCounted
## Central material library. Albedo textures come from res://assets/textures/4k
## (or 2k if the 4k folder was removed, see README), normal maps from
## res://assets/textures/normal. Foliage uses a wind-sway shader.

## If some faces look invisible (winding problem), set this to true.
const FORCE_DOUBLE_SIDED := false
## Normal maps give the surfaces their depth (bricks, planks, rust...). Turn off if you need more FPS.
const USE_NORMAL_MAPS := true

const NORMAL_NAMES: Array = ["grass", "concrete", "plaster", "wood_siding", "brick", "roof_tiles", "wood_floor", "metal", "asphalt", "bark", "car_paint"]

static var _cache: Dictionary = {}
static var _tree_cache: Dictionary = {}
static var _tier: String = ""

const DEFS := {
	"plaster_a": {"tex": "plaster", "col": Color(0.86, 0.8, 0.66)},
	"plaster_b": {"tex": "plaster", "col": Color(0.62, 0.74, 0.72)},
	"plaster_c": {"tex": "plaster", "col": Color(0.9, 0.9, 0.85)},
	"siding_blue": {"tex": "wood_siding", "col": Color(0.5, 0.62, 0.72)},
	"siding_red": {"tex": "wood_siding", "col": Color(0.72, 0.34, 0.27)},
	"siding_yellow": {"tex": "wood_siding", "col": Color(0.95, 0.8, 0.32)},
	"siding_green": {"tex": "wood_siding", "col": Color(0.46, 0.62, 0.46)},
	"siding_white": {"tex": "wood_siding", "col": Color(0.92, 0.9, 0.85)},
	"brick": {"tex": "brick", "col": Color(1.0, 0.72, 0.62)},
	"roof_red": {"tex": "roof_tiles", "col": Color(0.85, 0.45, 0.35)},
	"roof_dark": {"tex": "roof_tiles", "col": Color(0.5, 0.55, 0.62)},
	"roof_metal": {"tex": "metal", "col": Color(0.85, 0.87, 0.88), "rough": 0.55, "metal": 0.3},
	"floor": {"tex": "wood_floor", "col": Color(0.85, 0.68, 0.52)},
	"wood": {"tex": "wood_floor", "col": Color(0.62, 0.46, 0.34)},
	"door": {"tex": "wood_floor", "col": Color(0.55, 0.4, 0.3)},
	"concrete": {"tex": "concrete", "col": Color(0.95, 0.95, 0.95)},
	"rock": {"tex": "concrete", "col": Color(0.6, 0.6, 0.64)},
	"metal": {"tex": "metal", "col": Color(0.8, 0.84, 0.86), "rough": 0.5, "metal": 0.5},
	"rust": {"tex": "metal", "col": Color(1.0, 0.55, 0.32), "rough": 0.85},
	"pump": {"tex": "car_paint", "col": Color(0.85, 0.2, 0.15), "rough": 0.5},
	"barrier": {"tex": "car_paint", "col": Color(1.0, 0.55, 0.15), "rough": 0.7},
	"road": {"tex": "asphalt", "col": Color(1, 1, 1), "rough": 0.38},
	"terrain": {"tex": "grass", "col": Color(1, 1, 1), "rough": 1.0, "vertex": true},
	"bush": {"tex": "leaves", "col": Color(0.3, 0.5, 0.25), "rough": 1.0},
	"lamp": {"col": Color(1, 0.85, 0.55), "emit": Color(1, 0.78, 0.4), "energy": 3.0},
	"neon": {"col": Color(1, 0.3, 0.2), "emit": Color(1, 0.15, 0.1), "energy": 2.5},
	"headlight": {"col": Color(1, 1, 0.85), "emit": Color(1, 0.95, 0.75), "energy": 2.0},
	"taillight": {"col": Color(0.9, 0.1, 0.05), "emit": Color(1, 0.05, 0.02), "energy": 1.0},
	# --- vehicles: dirty, rusty, sun-faded ---
	"car_paint": {"tex": "car_paint", "col": Color(0.5, 0.74, 0.7), "rough": 0.62, "metal": 0.3},
	"wreck_a": {"tex": "car_paint", "col": Color(0.85, 0.5, 0.38), "rough": 0.8},
	"wreck_b": {"tex": "car_paint", "col": Color(0.45, 0.6, 0.5), "rough": 0.8},
	"wreck_c": {"tex": "car_paint", "col": Color(0.78, 0.74, 0.55), "rough": 0.8},
	"mud": {"tex": "concrete", "col": Color(0.4, 0.3, 0.2), "rough": 1.0},
	"car_glass": {"tex": "concrete", "col": Color(0.1, 0.12, 0.13), "rough": 0.25},
	"rubber": {"col": Color(0.05, 0.05, 0.05), "rough": 1.0},
	"paper": {"col": Color(0.9, 0.88, 0.78), "emit": Color(0.9, 0.85, 0.6), "energy": 0.6},
	"gold": {"col": Color(0.9, 0.7, 0.15), "emit": Color(1, 0.75, 0.2), "energy": 0.9, "metal": 0.6, "rough": 0.3},
	"brass": {"col": Color(0.85, 0.7, 0.3), "emit": Color(1, 0.8, 0.3), "energy": 0.8, "metal": 0.6, "rough": 0.3},
	"fuelcan": {"col": Color(0.78, 0.12, 0.08), "emit": Color(0.9, 0.1, 0.05), "energy": 0.5},
	"canvas": {"col": Color(0.3, 0.38, 0.22), "emit": Color(0.35, 0.5, 0.2), "energy": 0.4},
	# --- foliage (sway shader) ---
	"bark": {"tex": "bark", "col": Color(0.75, 0.62, 0.5)},
	"leaves": {"tex": "leaves", "col": Color(0.35, 0.6, 0.3)},
	"leaves_dead": {"tex": "leaves", "col": Color(0.55, 0.45, 0.3)},
}

const SWAY_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float uv_scale = 3.0;
uniform float sway = 0.35;
uniform float wind_speed = 1.3;
uniform float roughness_v = 0.95;

void vertex() {
    float h = max(VERTEX.y, 0.0);
    vec3 wp = MODEL_MATRIX[3].xyz;
    float ph = wp.x * 0.11 + wp.z * 0.07;
    float gust = sin(TIME * 0.6 + wp.x * 0.02) * 0.5 + 0.5;
    float s = sin(TIME * wind_speed + ph) + 0.4 * sin(TIME * wind_speed * 2.7 + ph * 1.9);
    float amp = sway * h * h * (0.6 + 0.8 * gust) * 0.02;
    VERTEX.x += s * amp;
    VERTEX.z += cos(TIME * wind_speed * 0.8 + ph) * amp * 0.6;
}

void fragment() {
    vec3 c = texture(albedo_tex, UV * uv_scale).rgb * tint.rgb;
    ALBEDO = c;
    ROUGHNESS = roughness_v;
}
"""


static func tier() -> String:
	if _tier == "":
		_tier = "4k" if ResourceLoader.exists("res://assets/textures/4k/concrete.jpg") else "2k"
	return _tier


static func clear_cache() -> void:
	_cache.clear()
	_tree_cache.clear()


static func _load_albedo(tex_name: String) -> Texture2D:
	var path := "res://assets/textures/%s/%s.jpg" % [tier(), tex_name]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func get_mat(key: String) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key]
	var d: Dictionary = DEFS.get(key, {"col": Color(0.6, 0.6, 0.6)})
	var m := StandardMaterial3D.new()
	m.albedo_color = d.get("col", Color.WHITE)
	if d.has("tex"):
		var tname: String = d["tex"]
		var t := _load_albedo(tname)
		if t != null:
			m.albedo_texture = t
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if USE_NORMAL_MAPS and NORMAL_NAMES.has(tname):
			var npath := "res://assets/textures/normal/%s_n.jpg" % tname
			if ResourceLoader.exists(npath):
				m.normal_enabled = true
				m.normal_texture = load(npath) as Texture2D
				m.normal_scale = 0.9
	m.roughness = float(d.get("rough", 0.9))
	m.metallic = float(d.get("metal", 0.0))
	if d.has("emit"):
		m.emission_enabled = true
		m.emission = d["emit"]
		m.emission_energy_multiplier = float(d.get("energy", 1.5))
	if d.get("vertex", false):
		m.vertex_color_use_as_albedo = true
	if FORCE_DOUBLE_SIDED:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache[key] = m
	return m


## Wind-swaying material for trees ("bark", "leaves", "leaves_dead").
static func get_tree_mat(key: String) -> Material:
	if _tree_cache.has(key):
		return _tree_cache[key]
	var d: Dictionary = DEFS.get(key, {"col": Color(0.3, 0.5, 0.3), "tex": "leaves"})
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SWAY_SHADER
	sm.shader = sh
	var t := _load_albedo(str(d.get("tex", "leaves")))
	if t != null:
		sm.set_shader_parameter("albedo_tex", t)
	sm.set_shader_parameter("tint", d.get("col", Color(0.3, 0.5, 0.3)))
	if key == "bark":
		sm.set_shader_parameter("sway", 0.12)
		sm.set_shader_parameter("uv_scale", 1.5)
	_tree_cache[key] = sm
	return sm
