class_name Sounds
## Every sound of the game. tools/make_sounds.py makes them all, from nothing
## but noise and tones; see there for what each one is.

const FILE := "user://settings.cfg"
const BANK: Dictionary[StringName, AudioStream] = {
	&"paddle": preload("res://assets/sounds/paddle.wav"),
	&"splash": preload("res://assets/sounds/splash.wav"),
	&"plop": preload("res://assets/sounds/plop.wav"),
	&"tap": preload("res://assets/sounds/tap.wav"),
	&"knock": preload("res://assets/sounds/knock.wav"),
	&"crack": preload("res://assets/sounds/crack.wav"),
	&"munch": preload("res://assets/sounds/munch.wav"),
	&"gulp": preload("res://assets/sounds/gulp.wav"),
	&"whimper": preload("res://assets/sounds/whimper.wav"),
	&"chirp": preload("res://assets/sounds/chirp.wav"),
	&"call": preload("res://assets/sounds/call.wav"),
	&"click": preload("res://assets/sounds/click.wav"),
	&"chime": preload("res://assets/sounds/chime.wav"),
}
## Metres within which an otter is heard at full strength, and beyond which
## not at all.
const NEAR := 4.0
const FAR := 70.0

## What the player can make louder or softer, each on its own: everything,
## the sounds of things happening, and the sea and rain heard all the time.
enum Kind { ALL, EFFECTS, BACKGROUND }
## The audio bus of each, and its key in the settings file.
const BUSES: Dictionary[Kind, StringName] = {
	Kind.ALL: &"Master", Kind.EFFECTS: &"Effects", Kind.BACKGROUND: &"Background",
}
const KEYS: Dictionary[Kind, String] = {
	Kind.ALL: "volume", Kind.EFFECTS: "effects", Kind.BACKGROUND: "background",
}

## How loud each is, 0..1, as the player has set it.
static var volumes: Dictionary[Kind, float] = {
	Kind.ALL: 0.8, Kind.EFFECTS: 1.0, Kind.BACKGROUND: 1.0,
}


static func load_volume() -> void:
	_make_buses()
	var file := ConfigFile.new()
	file.load(FILE)
	for kind: Kind in Kind.values():
		var saved: Variant = file.get_value("sound", KEYS[kind], volumes[kind])
		if saved is float or saved is int:
			volumes[kind] = clampf(saved, 0.0, 1.0)
		_apply(kind)


static func set_volume(kind: Kind, to: float) -> void:
	volumes[kind] = clampf(to, 0.0, 1.0)
	_apply(kind)
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("sound", KEYS[kind], volumes[kind])
	file.save(FILE)


## Effects and Background both go on to Master.
static func _make_buses() -> void:
	for kind: Kind in [Kind.EFFECTS, Kind.BACKGROUND]:
		if AudioServer.get_bus_index(BUSES[kind]) == -1:
			AudioServer.add_bus()
			var bus := AudioServer.bus_count - 1
			AudioServer.set_bus_name(bus, BUSES[kind])
			AudioServer.set_bus_send(bus, &"Master")


static func _apply(kind: Kind) -> void:
	var bus := AudioServer.get_bus_index(BUSES[kind])
	AudioServer.set_bus_mute(bus, volumes[kind] <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volumes[kind], 0.001)))


## A sound from a place in the world, heard from the camera. `loudness` 0..1;
## `pitch` 1 is as made, and a little of it is left to chance.
static func play_at(owner: Node, at: Vector3, name: StringName, loudness: float = 1.0, pitch: float = 1.0) -> void:
	if not owner.is_inside_tree() or loudness <= 0.0:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = BANK[name]
	player.volume_db = linear_to_db(loudness)
	player.pitch_scale = pitch * randf_range(0.94, 1.06)
	player.unit_size = NEAR
	player.max_distance = FAR
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	player.bus = BUSES[Kind.EFFECTS]
	player.top_level = true
	player.finished.connect(player.queue_free)
	owner.add_child(player)
	player.global_position = at
	player.play()


## A sound that is not anywhere, such as for the buttons.
static func play(name: StringName, loudness: float = 1.0, kind: Kind = Kind.ALL) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = BANK[name]
	player.volume_db = linear_to_db(loudness)
	player.bus = BUSES[kind]
	player.finished.connect(player.queue_free)
	tree.root.add_child(player)
	player.play()


static func click() -> void:
	play(&"click", 0.7)
