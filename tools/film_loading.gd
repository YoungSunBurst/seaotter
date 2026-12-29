extends SceneTree
## Films the loading screen: the otter saved on this device holding paws with a
## wild one, seen from above, frame by frame into a folder. Then run
## tools/make_loading.py on that folder.
##
## HOME=<a test home whose Sea Otter folder holds my_otter.cfg> \
##   Godot --path . --always-on-top --resolution 1920x1080 --fixed-fps 30 \
##   --audio-driver Dummy --script tools/film_loading.gd -- <frames folder>
##
## The window must stay visible: the game holds still while it cannot draw.
## Everything here only lasts for the filming; nothing is saved but the place.

const PLACE := Vector2(36.62, -121.92)  # Monterey Bay, where sea otters live
const WHEN := "2026-12-18T20:30:00"  # midday there
const DISTANCE := 3.1
const PITCH := 76.0
const FRAMES := 270
const FPS := 30.0


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("give the folder for the frames")
		quit(1)
		return
	var folder := args[0]
	DirAccess.make_dir_recursive_absolute(folder)
	MyPlace.new(PLACE, 0.9).save_mine()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.get_node("DaySky").fixed_time = Time.get_unix_time_from_datetime_string(WHEN)
	main.get_node("HUD").visible = false
	(main.get_node("HUD/GameMenu") as GameMenu).play_alone()
	var pod: OtterPod = main.get_node("OtterPod")
	var cam: OrbitCamera = main.get_node("OrbitCamera")
	var online: Online = main.get_node("Online")
	# From straight above, crest foam looks like clouds; leave it out.
	var black := Image.create(4, 4, true, Image.FORMAT_L8)
	(main.get_node("Ocean") as Ocean)._material.set_shader_parameter(
		"foam_noise", ImageTexture.create_from_image(black)
	)
	for i in 30:
		await process_frame
	pod.toggle_hold()
	var waited := 0
	while not pod.is_holding() and waited < 900:
		await process_frame
		waited += 1
	if not pod.is_holding():
		push_error("no otter came to hold paws")
		quit(1)
		return

	# The camera looks at the middle of the pair, with no lag behind the waves.
	cam.distance = DISTANCE
	cam.pitch_degrees = PITCH
	cam.yaw_degrees = 0.0
	cam.auto_orbit_speed = 0.0
	var middle := Node3D.new()
	main.add_child(middle)
	cam.target = middle
	# The waves follow the shared sea clock, which is real time; saving frames
	# is slower than that, so tie the clock to the frames instead.
	var start := online.sea_time()
	var ticks := [0]
	var step := func() -> void:
		ticks[0] += 1
		online._offset = start + ticks[0] / FPS - online._clock()
		middle.global_transform = pod.player.global_transform
		middle.global_position = (
			(pod.player._model.global_position + pod.partner._model.global_position) * 0.5
		)
		cam._focus = middle.global_position + Vector3.UP * 0.1
		for otter in pod.otters:
			otter.visible = otter == pod.partner
	var guard := Guard.new()
	guard.process_mode = Node.PROCESS_MODE_ALWAYS
	guard.process_priority = -100
	root.add_child(guard)
	for i in 60:
		step.call()
		await process_frame
	for i in FRAMES:
		step.call()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%04d.png" % [folder, i])
	print("filmed %d frames into %s" % [FRAMES, folder])
	quit()


## Holds the game still while the window cannot be drawn, so no moment is lost.
class Guard:
	extends Node

	func _process(_delta: float) -> void:
		get_tree().paused = not DisplayServer.window_can_draw()
