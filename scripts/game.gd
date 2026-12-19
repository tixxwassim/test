extends Node3D
## Game scene root: builds the world, spawns player + car, wires systems together.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const VEHICLE_SCENE := preload("res://scenes/vehicle.tscn")

@onready var atmosphere: Atmosphere = $Atmosphere
@onready var hud: HUD = $HUD

var player: Player
var vehicle: Vehicle
var world: WorldBuilder

# --- frame-rate governor: keeps ~60 FPS by adapting the 3D render resolution ---
const TARGET_FPS := 60.0
const MIN_SCALE := 0.5
var _scale_cap: float = 0.85
var _scale: float = 0.85
var _gov_t: float = 0.0
var _gov_warmup: float = 4.0


func _ready() -> void:
	Engine.max_fps = 60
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
	hud.setup()
	hud.quality_changed.connect(_apply_quality)
	hud.rain_toggled.connect(atmosphere.set_rain)
	GameState.mission_changed.connect(_autosave)
	_apply_quality()
	hud.show_loading(false)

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


func _apply_quality() -> void:
	var q := GameState.quality
	match q:
		0:
			_scale_cap = 0.65
		1:
			_scale_cap = 0.85
		_:
			_scale_cap = 1.0
	_scale = minf(_scale, _scale_cap)
	get_viewport().scaling_3d_scale = _scale
	atmosphere.set_quality(q)


func _autosave() -> void:
	GameState.save_game()


func _process(delta: float) -> void:
	if world == null or get_tree().paused:
		return
	_gov_warmup -= delta
	if _gov_warmup > 0.0:
		return
	_gov_t += delta
	if _gov_t < 1.0:
		return
	_gov_t = 0.0
	var fps := Engine.get_frames_per_second()
	if fps < TARGET_FPS - 6.0 and _scale > MIN_SCALE:
		_scale = maxf(MIN_SCALE, _scale - 0.07)       # too slow: render fewer pixels
	elif fps >= TARGET_FPS - 2.0 and _scale < _scale_cap:
		_scale = minf(_scale_cap, _scale + 0.03)      # headroom: sharpen again
	get_viewport().scaling_3d_scale = _scale
