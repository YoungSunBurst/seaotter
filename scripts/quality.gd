class_name Quality
extends Node
## How finely everything is drawn, as the player wants it: each option has a
## level, kept on the device. Buttons and text always stay sharp.

enum Option { RESOLUTION, SHADOWS, FUR, OCEAN, EDGES, FRAMES }

const FILE := "user://settings.cfg"
const NAMES: Dictionary[Option, String] = {
	Option.RESOLUTION: "해상도",
	Option.SHADOWS: "그림자",
	Option.FUR: "털",
	Option.OCEAN: "바다 물결",
	Option.EDGES: "가장자리 다듬기",
	Option.FRAMES: "초당 화면 수",
}
## What the levels of each option are called, from 0 up.
const LEVELS: Dictionary[Option, Array] = {
	Option.RESOLUTION: ["낮음", "보통", "높음", "자동"],
	Option.SHADOWS: ["끄기", "보통", "높음"],
	Option.FUR: ["낮음", "보통", "높음"],
	Option.OCEAN: ["낮음", "보통", "높음"],
	Option.EDGES: ["끄기", "보통", "높음"],
	Option.FRAMES: ["30", "60", "최대"],
}
## The resolution that phones find for themselves; computers draw all of it.
const AUTO := 3

const SCALES: Array[float] = [0.5, 0.7, 1.0]
const SHADOW_RANGES: Array[float] = [0.0, 20.0, 40.0]
const FUR_SHARES: Array[float] = [0.3, 0.5, 1.0]
## Squares along each side of the sea. Coarser ones would cut through the waves
## so far that otters no longer lie right in the water.
const OCEAN_SQUARES: Array[int] = [160, 220, 300]
const EDGES: Array[Viewport.MSAA] = [
	Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X
]
const FRAMES: Array[int] = [30, 60, 0]

## What AUTO tries on phones, one after the other, while frames come too slowly.
const AUTO_SCALES: Array[float] = [0.8, 0.65, 0.5]
const SLOW_FPS := 40.0
## Seconds of slow frames before stepping down, and the wait after start or a
## step while shaders load and things settle.
const PATIENCE := 2.0
const SETTLE_TIME := 5.0

@export var light: DirectionalLight3D
@export var ocean: Ocean

var _levels: Dictionary[Option, int] = {}
var _step: int = 0
var _slow_for: float = 0.0
var _settling: float = SETTLE_TIME


## Before anything is built, so that the fur is made only once.
func _enter_tree() -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	_levels = recommended()
	for option: Option in Option.values():
		var saved: Variant = file.get_value("quality", _key(option), -1)
		if saved is int and saved >= 0 and saved < LEVELS[option].size():
			_levels[option] = saved
	Device.fur_share = FUR_SHARES[_levels[Option.FUR]]


func _ready() -> void:
	for option: Option in Option.values():
		_apply(option)


## What suits the device best.
static func recommended() -> Dictionary[Option, int]:
	return {
		Option.RESOLUTION: AUTO,
		Option.SHADOWS: 2,
		# Fur is the most expensive thing on screen.
		Option.FUR: 1 if Device.is_mobile() else 2,
		Option.OCEAN: 2,
		Option.EDGES: 2,
		Option.FRAMES: 2,
	}


## The same level for everything that makes a picture; the frames are left alone.
static func all_at(level: int) -> Dictionary[Option, int]:
	var all: Dictionary[Option, int] = {}
	for option: Option in Option.values():
		if option != Option.FRAMES:
			all[option] = level
	return all


## Whether these levels are in use; what is not mentioned does not matter.
func is_set_to(levels: Dictionary[Option, int]) -> bool:
	return levels.keys().all(func(option: Option) -> bool: return _levels[option] == levels[option])


func choose(levels: Dictionary[Option, int]) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	for option in levels:
		if _levels[option] != levels[option]:
			_levels[option] = levels[option]
			_apply(option)
		file.set_value("quality", _key(option), levels[option])
	file.save(FILE)


static func _key(option: Option) -> String:
	return (Option.find_key(option) as String).to_lower()


func _apply(option: Option) -> void:
	var level := _levels[option]
	match option:
		Option.RESOLUTION:
			var auto := level == AUTO
			_step = 0
			_slow_for = 0.0
			_settling = SETTLE_TIME
			set_process(auto and Device.is_mobile())
			var finest := AUTO_SCALES[0] if Device.is_mobile() else 1.0
			get_viewport().scaling_3d_scale = finest if auto else SCALES[level]
		Option.SHADOWS:
			light.shadow_enabled = level > 0
			light.directional_shadow_max_distance = maxf(SHADOW_RANGES[level], 1.0)
			light.directional_shadow_mode = (
				DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if level == 2
				else DirectionalLight3D.SHADOW_ORTHOGONAL
			)
		Option.FUR:
			if Device.fur_share != FUR_SHARES[level]:
				Device.fur_share = FUR_SHARES[level]
				get_tree().call_group(OtterModel.GROUP, "regrow_fur")
		Option.OCEAN:
			ocean.set_squares(OCEAN_SQUARES[level])
		Option.EDGES:
			get_viewport().msaa_3d = EDGES[level]
		Option.FRAMES:
			Engine.max_fps = FRAMES[level]


func _process(delta: float) -> void:
	if _settling > 0.0:
		_settling -= delta
		return
	# Slower than wanted, not than the player has allowed.
	var slow := SLOW_FPS if Engine.max_fps == 0 else minf(SLOW_FPS, Engine.max_fps * 0.8)
	_slow_for = _slow_for + delta if Engine.get_frames_per_second() < slow else 0.0
	if _slow_for < PATIENCE:
		return
	_slow_for = 0.0
	_settling = SETTLE_TIME
	_step += 1
	get_viewport().scaling_3d_scale = AUTO_SCALES[_step]
	if _step == AUTO_SCALES.size() - 1:
		set_process(false)
