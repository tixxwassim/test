extends Node3D
## Game scene root: builds the world, spawns player + car, wires systems together
## and keeps the frame rate near 60 FPS (adaptive 3D resolution, FSR upscaling,
## and automatic reduction of the post-process level if needed).

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const VEHICLE_SCENE := preload("res://scenes/vehicle.tscn")

const TARGET_FPS := 60.0
const MIN_SCALE := 0.5

@onready var atmosphere: Atmosphere = $Atmosphere
@onready var hud: HUD = $HUD

var player: Player
var vehicle: Vehicle
var world: WorldBuilder
var postfx: PostFX

var _is_mobile: bool = false
var _scale_cap: float = 0.8
var _scale: float = 0.8
var _use_fsr: bool = false
var _gov_t: float = 0.0
var _gov_warmup: float = 5.0
var _lag_secs: int = 0


func _ready() -> void:
	Engine.max_fps = 60
	_is_mobile = RenderingServer.get_current_rendering_method() == "mobile"
	get_tree().set_quit_on_go_back(false)
	get_tree().paused = false
	GameState.prompt = ""
	hud.show_loading(true)
	await get_tree().process_frame
	await get_tree().process_frame

	world = WorldBuilder.new()
	world.name = "World"
	add_child(world)
	await world.build()

	player = PLAYER_SCENE.instantiate() as Player
	add_child(player)
	vehicle = VEHICLE_SCENE.instantiate() as Vehicle
	add_child(vehicle)
	_place_actors()

	atmosphere.setup()
	postfx = PostFX.new()
	postfx.name = "PostFX"
	add_child(postfx)
	postfx.set_level(GameState.fx_level)
	postfx.set_rain(1.0 if GameState.rain_enabled else 0.0)
	hud.setup()
	hud.quality_changed.connect(_apply_quality)
	hud.rain_toggled.connect(_on_rain_toggled)
	hud.fx_changed.connect(func() -> void: postfx.set_level(GameState.fx_level))
	GameState.mission_changed.connect(_autosave)
	_apply_quality()
	hud.show_loading(false)
	print("LAST STOP renderer: ", RenderingServer.get_current_rendering_method())

	if GameState.flags.is_empty() and GameState.mission_index == 0:
		GameState.message.emit("Find fuel for your car. Check the gas station.")


func _place_actors() -> void:
	var pl := GameState.pending_load
	var dir := Vector3(60.0, 0.0, 26.0) - WorldBuilder.SPAWN_POS
	if pl.has("player"):
		player.load_save_data(pl["player"])
	else:
		player.global_position = WorldBuilder.SPAWN_POS
		player.rotation.y = atan2(-dir.x, -dir.z)
	player.spawn_pos = WorldBuilder.SPAWN_POS
	if pl.has("vehicle"):
		vehicle.load_save_data(pl["vehicle"])
	else:
		vehicle.global_transform = Transform3D(Basis(Vector3.UP, WorldBuilder.CAR_YAW), WorldBuilder.CAR_POS)
	if pl.has("player") and bool(pl["player"].get("in_car", false)):
		vehicle.fuel = maxf(vehicle.fuel, 0.05)
		vehicle.call_deferred("enter", player)
	GameState.pending_load = {}


func _on_rain_toggled(on: bool) -> void:
	atmosphere.set_rain(on)
	postfx.set_rain(1.0 if on else 0.0)


func _apply_quality() -> void:
	var q := GameState.quality
	match q:
		0:
			_scale_cap = 0.65
		1:
			_scale_cap = 0.8
		_:
			_scale_cap = 1.0
	_scale = minf(_scale, _scale_cap)
	_apply_scale()
	atmosphere.set_quality(q)
	world.apply_quality(q)


func _apply_scale() -> void:
	var vp := get_viewport()
	# FSR (sharp upscaling) is available in the Vulkan "Mobile" renderer
	var want_fsr := _is_mobile and _scale < 0.99
	if want_fsr != _use_fsr:
		_use_fsr = want_fsr
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if want_fsr else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = _scale


func _autosave() -> void:
	GameState.save_game()


func _process(delta: float) -> void:
	if world == null or postfx == null or get_tree().paused:
		return
	_gov_warmup -= delta
	if _gov_warmup > 0.0:
		return
	_gov_t += delta
	if _gov_t < 1.0:
		return
	_gov_t = 0.0
	var fps := Engine.get_frames_per_second()
	if fps < TARGET_FPS - 6.0:
		if _scale > MIN_SCALE:
			_scale = maxf(MIN_SCALE, _scale - 0.07)    # too slow: render fewer pixels
			_lag_secs = 0
		else:
			_lag_secs += 1                             # already at minimum resolution
			if _lag_secs >= 4 and GameState.fx_level > 0:
				GameState.fx_level -= 1
				postfx.set_level(GameState.fx_level)
				GameState.message.emit("Lowering shader effects to keep the frame rate up.")
				_lag_secs = 0
	elif fps >= TARGET_FPS - 2.0:
		_lag_secs = 0
		if _scale < _scale_cap:
			_scale = minf(_scale_cap, _scale + 0.03)   # headroom: sharpen again
	_apply_scale()
