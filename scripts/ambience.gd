class_name Ambience
extends Node
## What is heard around the otter: the calm sea, small waves lapping at its fur,
## surf on rocks nearby, and rain. Each is a loop whose loudness follows where
## the otter is and what the weather does. The sea and the lapping play all the
## time, so they are kept soft.

## Seconds to go from one loudness to the next.
const EASE := 2.5
## Surf is heard this far (metres to swim) from rocks.
const SURF_REACH := 60.0

const LOOPS: Dictionary[StringName, AudioStream] = {
	&"sea": preload("res://assets/sounds/sea.wav"),
	&"lap": preload("res://assets/sounds/lap.wav"),
	&"surf": preload("res://assets/sounds/surf.wav"),
	&"rain": preload("res://assets/sounds/rain.wav"),
}

@export var otter: SeaOtter
@export var camera: OrbitCamera
@export var weather: Weather
@export var dokdo: Dokdo

## How loud each loop is now, 0..1.
var loudness: Dictionary[StringName, float] = {}

var _players: Dictionary[StringName, AudioStreamPlayer] = {}
var _coast_in: float = 0.0
var _coast: float = 0.0


func _ready() -> void:
	Sounds.load_volume()
	for name in LOOPS:
		var player := AudioStreamPlayer.new()
		player.stream = LOOPS[name]
		player.volume_db = -80.0
		player.bus = Sounds.BUSES[Sounds.Kind.BACKGROUND]
		add_child(player)
		_players[name] = player
		loudness[name] = 0.0


func _process(delta: float) -> void:
	_coast_in -= delta
	if _coast_in <= 0.0:
		_coast_in = 1.0
		_coast = _nearness_of_coast()
	var dressing := camera.dressing != OrbitCamera.Dressing.NO
	# Snow hushes the sea.
	var hush := 1.0 - 0.4 * weather.snow
	var afloat := 0.0 if otter.is_under_water() else 1.0
	var wanted: Dictionary[StringName, float] = {
		&"sea": 0.6 * hush * (0.6 if dressing else 1.0),
		&"lap": 0.7 * hush * afloat * (0.5 if dressing else 1.0),
		&"surf": 0.75 * _coast * hush,
		&"rain": 0.0 if dressing else 0.7 * sqrt(weather.rain),
	}
	for name in wanted:
		loudness[name] = move_toward(loudness[name], wanted[name], delta / EASE)
		_set_level(name, loudness[name])


func _set_level(name: StringName, level: float) -> void:
	var player := _players[name]
	if level <= 0.001:
		player.stop()
		return
	player.volume_db = linear_to_db(level)
	if not player.playing:
		# Somewhere in the middle, so it is never the same start twice.
		player.play(randf() * player.stream.get_length())


## 0..1: how close the waves are that break on land. Otters never get very
## near a real coast, so being as near as they may counts as close.
func _nearness_of_coast() -> float:
	var at := otter.get_lat_lon()
	var rocks := 1.0 - smoothstep(4.0, SURF_REACH, dokdo.rock_distance(otter.global_position))
	var coast := 0.0
	if Elevation.land_near(at.x, at.y, otter.shore_distance_km * 1.6) > 0.0:
		coast = 0.6 if Elevation.land_near(at.x, at.y, otter.shore_distance_km * 1.15) > 0.0 else 0.3
	return maxf(rocks, coast)
