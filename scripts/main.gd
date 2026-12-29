extends Node3D
## Scene root. Esc quits.
##
## Dev helper: `Godot --path . -- --screenshot=out.png [--delay=3]
## [--cam-yaw=40] [--cam-pitch=18] [--cam-dist=3.6] [--hide-ocean=1]
## [--lat=36.6 --lon=-121.9] [--map=large] [--swim=slow|fast]
## [--swim-turn=-1..1]` saves a frame and quits. With cam-yaw the camera stays
## put instead of following behind. [--hold=1] calls an otter over to hold paws,
## [--forage=small|big|nothing] dives and finds that, [--kelp=1] wraps up in kelp,
## [--server=ws://host:9310/ws] uses that multiplayer server from now on ("none"
## forgets it), [--play=alone|together|ask|dress|place] answers the question at the start;
## with any of these options the answer is "alone" unless told otherwise,
## [--rain=0..1] [--snow=0..1] instead of the real weather,
## [--touch=1] shows the on-screen buttons and lets the mouse press them.

@onready var _camera: OrbitCamera = $OrbitCamera
@onready var _otter: SeaOtter = $SeaOtter
@onready var _minimap: Minimap = $HUD/Minimap
@onready var _pod: OtterPod = $OtterPod
@onready var _touch: TouchControls = $HUD/TouchControls
@onready var _online: Online = $Online
@onready var _menu: GameMenu = $HUD/GameMenu
@onready var _day_sky: DaySky = $DaySky
@onready var _weather: Weather = $Weather


func _ready() -> void:
	var opts := _parse_user_args()
	_face_land()
	if opts.has("cam-pitch"):
		_camera.pitch_degrees = float(opts["cam-pitch"])
	if opts.has("cam-dist"):
		_camera.distance = float(opts["cam-dist"])
	if opts.has("lat") and opts.has("lon"):
		_otter.set_spawn(Vector2(float(opts["lat"]), float(opts["lon"])))
		_face_land()
	if opts.has("time"):  # UTC, such as 2026-12-17T12:00:00
		_day_sky.fixed_time = Time.get_unix_time_from_datetime_string(opts["time"])
	if opts.has("rain") or opts.has("snow"):  # 0..1
		_weather.fixed = Vector2(float(opts.get("rain", "0")), float(opts.get("snow", "0")))
	if opts.has("cam-yaw"):
		_camera.yaw_degrees = float(opts["cam-yaw"])
		_camera.follow_behind = false
	if opts.has("swim"):
		_otter.auto_swim = Vector2(float(opts.get("swim-turn", "0")), 1.0)
		_otter.auto_swim_fast = opts["swim"] == "fast"
	if opts.has("hold"):
		_pod.toggle_hold()
	if opts.has("forage"):
		_otter.foraging.nothing_chance = 1.0 if opts["forage"] == "nothing" else 0.0
		_otter.foraging.big_clam_chance = 1.0 if opts["forage"] == "big" else 0.0
		_otter.foraging.start()
	if opts.has("kelp"):
		_otter.kelp.start()
	if opts.has("server"):
		_online.use_server(opts["server"])
	match opts.get("play", "alone" if opts else "ask"):
		"alone":
			_menu.play_alone()
		"together":
			_menu.play_together()
		"dress":
			_menu.dress()
		"place":
			_menu.choose_place()
		_:
			_menu.ask()
	if opts.has("touch"):
		_touch.try_with_mouse = true
		Input.emulate_touch_from_mouse = true
		_touch.set_active(true)
	if opts.get("map", "") == "large":
		_minimap.large = true
	if opts.has("hide-ocean"):
		($Ocean as Node3D).visible = false
	if opts.has("screenshot"):
		_camera.auto_orbit_speed = 0.0
		_take_screenshot(opts["screenshot"], float(opts.get("delay", "3")))


## Start with the otter headed for the most prominent land, if any is in sight,
## and the camera looking the same way.
func _face_land() -> void:
	if _otter.face_land():
		_camera.yaw_degrees = -rad_to_deg(_otter.get_heading())


func _parse_user_args() -> Dictionary:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var kv := arg.substr(2).split("=", true, 1)
			opts[kv[0]] = kv[1]
	return opts


func _take_screenshot(path: String, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(path)
	if err != OK:
		push_error("screenshot failed: %s" % error_string(err))
	get_tree().quit()
