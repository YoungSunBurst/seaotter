class_name SeaOtter
extends Node3D
## A sea otter lying on its back, bobbing on the ocean surface.
##
## The otter's facing direction (head) is local +Z. Body height follows the
## water with a damped spring; tilt comes from sampling the surface under the
## head, tail and both sides, so the long body rocks over the swell.

## Swimming feet first is slower, relative to swim_speed.
## Paddling is silent for now, at the player's wish; the sound is kept.
const PADDLING_HEARD := true
const BACKWARD_SPEED := 0.6
## Otters push gently apart when closer than this (metres).
const PERSONAL_SPACE := 1.15
const OTTER_SHADER := preload("res://shaders/otter.gdshader")

@export var ocean: Ocean
## Use the found river-otter asset (shader-posed) instead of the hand-built model.
@export var use_asset_model: bool = false

@export_group("Earth Position")
## Spawn somewhere random in the world's oceans (otherwise use spawn_lat_lon).
@export var spawn_randomly: bool = true
## (latitude, longitude) in degrees. Default: Monterey Bay, California.
@export var spawn_lat_lon: Vector2 = Vector2(36.62, -121.95)

## How often a random spawn is near a coast, with land on the horizon.
@export_range(0.0, 1.0) var coastal_spawn_chance: float = 0.4
## Metres travelled on Earth per metre swum, so coasts are minutes away
## instead of hours.
@export var travel_scale: float = 1000.0
## The otter cannot get closer to land than this (km); there is no beach yet.
@export var shore_distance_km: float = 3.0

@export_group("Swimming")
## Relaxed swimming on the back / fast swimming on the belly (m/s).
@export var swim_speed: float = 1.2
@export var fast_swim_speed: float = 3.0
## Radians per second while a turn key is held.
@export var turn_speed: float = 1.4

@export_group("Currents")
## Drift speed (m/s) in a real current of 1 m/s; 0 = no drift. Slower currents
## are boosted (drift grows with the square root of the real speed), because
## most of the ocean moves at only a few centimetres per second. Keep it below
## swim_speed so every current can be swum against.
@export_range(0.0, 3.0) var current_strength: float = 0.9
## Seconds the otter takes to pick up a change in the current.
@export var current_response: float = 2.0

@export_group("Asset Model Pose")
## glTF units -> metres (the source mesh is ~9.6 units long).
@export var model_scale: float = 0.14
## Height (in model units, measured from the feet) that sits at the waterline.
@export var waterline: float = 1.6
## Raise the head end out of the water.
@export_range(-30.0, 30.0) var head_up_degrees: float = 4.0

@export_group("Floating")
@export var bob_stiffness: float = 8.0
@export var tilt_response: float = 3.0
## Half the body length / width used to sample the surface (metres).
@export var sample_half_length: float = 0.45
@export var sample_half_width: float = 0.22
@export var yaw_drift: float = 0.08

var _yaw: float = 0.0
var _vel_y: float = 0.0
var _prev_target_y: float = NAN
var _t: float = 0.0
var _material: ShaderMaterial
# Position on Earth in degrees. Plain floats: Vector2 is only 32-bit, too
# coarse to add up small per-frame steps.
var _lat: float = 0.0
var _lon: float = 0.0
## Where in the scene (x, z) that is.
var _charted: Vector2
## 0 for the directions (world x, z) in which a coast holds it back.
var _way_open: Vector2 = Vector2.ONE

## Dev helper: swim without keyboard input, as (turn right, forward).
var auto_swim: Vector2 = Vector2.ZERO
var auto_swim_fast: bool = false
## Held on the on-screen controls, as (turn right, forward) and sprint.
var touch_steer: Vector2 = Vector2.ZERO
var touch_fast: bool = false
## True while the coast is stopping the otter from getting closer.
var at_shore: bool = false

## Own swimming speed, relative to the water.
var _velocity: Vector3 = Vector3.ZERO
## How the water carries the otter along (world space, m/s).
var _drift: Vector3 = Vector3.ZERO
var _swimming: bool = false
var _turn: float = 0.0
## Everyone to keep clear of.
var neighbours: Array[SeaOtter] = []
## Set while paws are held or about to be: only slow swimming, on the back.
var holding_paws: bool = false
## Rocks in the water that it cannot swim through. Set by Dokdo.
var rocks: Dokdo
## Tucks the chin to show the face, 0..1 as far as wanted.
var show_face: bool = false
var _face_shown: float = 0.0
## Holding paws with another player, or on the way to it.
var bond: PawBond
## What this otter's own player asks for, as (turn right, forward).
var own_steer: Vector2 = Vector2.ZERO
var _effort: float = 0.0
var _strokes: int = 0
var _was_holding: bool = false
var _roll: float = 0.0

@onready var _pose: Node3D = $Pose
@onready var _model: OtterModel = $Model
## Diving for clams; only the player's otter has this node.
@onready var foraging: Foraging = get_node_or_null("Foraging")
## Wrapping up in kelp to rest; the player's and other players' otters.
@onready var kelp: KelpWrap = get_node_or_null("Kelp")


func _ready() -> void:
	_yaw = rotation.y
	if spawn_randomly:
		spawn_lat_lon = pick_random_place()
	set_spawn(spawn_lat_lon)
	if use_asset_model:
		_model.queue_free()
		_model = null
		_apply_pose()
		_material = ShaderMaterial.new()
		_material.shader = OTTER_SHADER
		_apply_material(_pose)
	else:
		_pose.queue_free()
		_pose = null
	if foraging:
		if _model:
			foraging.setup(self, _model)
		else:
			foraging.queue_free()
			foraging = null
	if kelp:
		if _model:
			kelp.setup(self, _model)
		else:
			kelp.queue_free()
			kelp = null
	if ocean:
		var p := global_position
		global_position = Vector3(p.x, ocean.get_height(p.x, p.z), p.z)


func _process(delta: float) -> void:
	_t += delta
	if foraging:
		foraging.advance(delta)
	if kelp:
		kelp.advance(delta)
	_swim(delta)
	_move(delta)
	if ocean:
		_float(delta)
	if _model:
		_model.animate(_t, delta, _effort, _roll)
		_hear(delta)
		_face_shown = move_toward(_face_shown, 1.0 if show_face else 0.0, delta * 1.5)
		if _face_shown > 0.0:
			_model.look_at_chest(smoothstep(0.0, 1.0, _face_shown))
		if foraging:
			foraging.pose(_model)
		if kelp:
			kelp.pose(_model)
	else:
		_material.set_shader_parameter("anim_time", _t)


## Feet paddling, and the joy of taking a paw.
## Strokes are heard only from close by: many otters paddling far off would
## only make a din.
func _hear(_delta: float) -> void:
	# One stroke heard per whole kick, and only from the otter the camera
	# follows: many otters paddling around would be tiring to hear.
	var strokes := floori(_model.get_kick_phase() / TAU)
	if PADDLING_HEARD and strokes != _strokes and _effort > 0.3 and not is_under_water() and _is_followed():
		Sounds.play_at(self, global_position, &"paddle", 0.35 * _effort, lerpf(0.9, 1.15, _roll) * randf_range(0.95, 1.05))
	_strokes = strokes
	if holding_paws and not _was_holding:
		Sounds.play_at(self, global_position, &"chirp", 0.8)
	_was_holding = holding_paws


func _is_followed() -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera is OrbitCamera and (camera as OrbitCamera).target == self


## Ride the swell: height, tilt and the trail left in the water.
func _float(delta: float) -> void:
	_yaw += sin(_t * 0.17) * yaw_drift * (1.0 - _effort) * delta
	var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var p := global_position

	var h_front := _height_at(p + fwd * sample_half_length)
	var h_back := _height_at(p - fwd * sample_half_length)
	var h_left := _height_at(p - right * sample_half_width)
	var h_right := _height_at(p + right * sample_half_width)
	var target_y := (h_front + h_back + h_left + h_right) * 0.25

	# Critically damped spring that tracks the surface height *and* its vertical
	# speed, so the otter rides the swell instead of lagging into it.
	var target_vel := 0.0
	if delta > 0.0 and not is_nan(_prev_target_y):
		target_vel = (target_y - _prev_target_y) / delta
	_prev_target_y = target_y
	if not is_under_water():
		ocean.add_wake(self, p - fwd * sample_half_length, _velocity.length() / fast_swim_speed)
	var k := bob_stiffness
	_vel_y += ((target_y - p.y) * k * k + 2.0 * k * (target_vel - _vel_y)) * delta
	p.y += _vel_y * delta
	global_position = p

	var along := fwd * (2.0 * sample_half_length) + Vector3.UP * (h_front - h_back)
	var across := right * (2.0 * sample_half_width) + Vector3.UP * (h_right - h_left)
	var up := along.cross(across).normalized()
	if up.y < 0.0:
		up = -up
	var target_basis := _basis_from(up, fwd)
	var w := 1.0 - exp(-tilt_response * delta)
	basis = basis.orthonormalized().slerp(target_basis, w).orthonormalized()


## Somewhere in the world's oceans, now and then with a coast in sight.
func pick_random_place() -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if rng.randf() < coastal_spawn_chance:
		return WorldGeo.random_coastal_point(rng)
	return WorldGeo.random_ocean_point(rng)


## Place the otter at an Earth position.
func set_spawn(lat_lon: Vector2) -> void:
	spawn_lat_lon = lat_lon
	_lat = lat_lon.x
	_lon = lat_lon.y
	_charted = Vector2(global_position.x, global_position.z)
	_drift = _current_velocity()


## Move to another spot in the water at once, with the head pointing along yaw.
func appear_at(at: Vector2, yaw: float, lat_lon: Vector2) -> void:
	_yaw = yaw
	basis = Basis(Vector3.UP, yaw)
	_velocity = Vector3.ZERO
	_vel_y = 0.0
	_prev_target_y = NAN
	global_position = Vector3(at.x, ocean.get_height(at.x, at.y), at.y)
	set_spawn(lat_lon)


## Start at a place on Earth, facing the land that can be seen from there.
func start_at(lat_lon: Vector2) -> void:
	set_spawn(lat_lon)
	_velocity = Vector3.ZERO
	face_land()


## Go on from where it was before.
func resume_at(place: MyPlace) -> void:
	set_spawn(place.lat_lon)
	_velocity = Vector3.ZERO
	set_heading(place.heading)


## Point the head at the most prominent land. False if none is in sight.
func face_land() -> bool:
	if Dokdo.distance_km(_lat, _lon) < Dokdo.NEARBY_KM:
		var there := get_way_to(Dokdo.LAT_LON)
		set_heading(atan2(there.x, -there.z))
		return true
	var view := Elevation.skyline(_lat, _lon)
	if view.x > 0.0:
		set_heading(view.y)
	return view.x > 0.0


## Way to a place on Earth, in metres to swim. Right for nearby places; to others
## it is roughly the direction and how far it is.
func get_way_to(lat_lon: Vector2) -> Vector3:
	var way := _way(lat_lon.x, lat_lon.y)
	return Vector3(way.x, 0.0, way.y)


## Where in the scene (x, z) a place on Earth is, seen from this otter.
func chart(lat: float, lon: float) -> Vector2:
	return _charted + _way(lat, lon)


func _way(lat: float, lon: float) -> Vector2:
	var metres := WorldGeo.METERS_PER_DEGREE / travel_scale
	var narrower := cos(deg_to_rad((lat + _lat) * 0.5))
	return Vector2(wrapf(lon - _lon, -180.0, 180.0) * narrower * metres, (_lat - lat) * metres)


## What other players need to know to show this otter.
func get_state() -> OtterState:
	var state := OtterState.new()
	state.lat = _lat
	state.lon = _lon
	state.yaw = _yaw
	var velocity := get_ground_velocity()
	state.velocity = Vector2(velocity.x, velocity.z) * _way_open
	state.effort = _effort
	state.roll = _roll
	state.steer = own_steer
	if foraging:
		foraging.describe(state)
	if kelp:
		kelp.describe(state)
	if bond:
		bond.describe(state)
	return state


## Current Earth position (lat, lon) in degrees.
func get_lat_lon() -> Vector2:
	return Vector2(_lat, _lon)


## Point the head, in radians clockwise from north.
func set_heading(azimuth: float) -> void:
	_yaw = wrapf(PI - azimuth, -PI, PI)
	basis = Basis(Vector3.UP, _yaw)


## Direction the head points, in radians clockwise from north.
func get_heading() -> float:
	return PI - _yaw


func is_swimming() -> bool:
	return _swimming


## Diving or eating: paws are taken.
func is_foraging() -> bool:
	return foraging != null and foraging.is_busy()


func is_under_water() -> bool:
	return (foraging != null and foraging.is_under_water()) or (kelp != null and kelp.is_under_water())


## Diving for kelp, wrapped in it or unwinding it.
func is_in_kelp() -> bool:
	return kelp != null and kelp.is_busy()


## Sad about finding nothing.
func is_crying() -> bool:
	return foraging != null and foraging.is_crying()


## Lying on its back with what it found, or crying.
func is_feeding() -> bool:
	return foraging != null and foraging.is_feeding()


## Velocity over the sea floor: own swimming plus the current.
func get_ground_velocity() -> Vector3:
	return _velocity + _drift


## Change what it looks like. May be called before it enters the sea.
func wear(look: OtterLook) -> void:
	(get_node("Model") as OtterModel).wear(look)


func get_look() -> OtterLook:
	return (get_node("Model") as OtterModel).look


## World position of a shoulder. side: -1 = left (-X), 1 = right (+X).
func get_shoulder(side: float) -> Vector3:
	return _model.to_global(_model.get_shoulder(side))


## Stretch one arm to a world point and turn the face that way.
## Call after this otter's _process; weight 0..1 blends from the idle pose.
func reach(side: float, point: Vector3, weight: float) -> void:
	if _model:
		var target := _model.to_local(point)
		_model.reach(side, target, weight, 0.0, _model.get_stretch(side, target))
		_model.look_aside(side, weight)


## Two otters stretch a paw toward each other: they meet midway between the
## shoulders, a little above the water. side: where b lies, 1 = right of a.
static func join_paws(a: SeaOtter, b: SeaOtter, side: float, weight: float) -> void:
	var from := a.get_shoulder(side)
	var to := b.get_shoulder(-side)
	var middle := (from + to) * 0.5 + Vector3.UP * 0.09
	var apart := (to - from).normalized() * 0.022
	a.reach(side, middle - apart, weight)
	b.reach(-side, middle + apart, weight)


## Real ocean current at the otter's position, as (east, north) in m/s.
func get_current() -> Vector2:
	return Currents.at(_lat, _lon)


## Turn and push as _steer() asks. The push always goes along the body.
func _swim(delta: float) -> void:
	var steer := _steer(delta)
	var fast := steer.y > 0.0 and _swim_fast()
	_swimming = steer != Vector2.ZERO
	_yaw = wrapf(_yaw - steer.x * turn_speed * delta, -PI, PI)
	var speed := fast_swim_speed if fast else swim_speed
	if steer.y < 0.0:
		speed *= BACKWARD_SPEED
	var target := Vector3(sin(_yaw), 0.0, cos(_yaw)) * speed * steer.y
	# Pick up speed quickly, glide to a stop slowly; held by kelp, soon still.
	var held := kelp != null and kelp.holds()
	var pickup := 2.5 if steer.y != 0.0 else (3.0 if held else 0.9)
	_velocity = _velocity.lerp(target, 1.0 - exp(-pickup * delta))
	# Turning on the spot takes gentler paddling than swimming.
	var effort := clampf(maxf(absf(steer.y), absf(steer.x) * 0.6), 0.0, 1.0)
	_effort = move_toward(_effort, effort, delta * 1.5)
	var belly_down := (
		fast
		or (foraging != null and foraging.wants_belly_down())
		or (kelp != null and kelp.wants_belly_down())
	)
	_roll = move_toward(_roll, 1.0 if belly_down else 0.0, delta * 1.3)


## Swimming and the current add up: with the current the otter is faster,
## against a strong one it may barely hold its place.
func _move(delta: float) -> void:
	# Held by the kelp, the current no longer takes the otter.
	var held := kelp != null and kelp.holds()
	var current := Vector3.ZERO if held else _current_velocity()
	_drift = _drift.lerp(current, 1.0 - exp(-delta / (0.4 if held else current_response)))
	var before := global_position
	global_position += (_velocity + _drift + _keep_clear()) * delta
	if bond:
		bond.pull(delta)
	if rocks:
		global_position += rocks.keep_out(global_position)
	var step := global_position - before
	_travel(step.x * travel_scale, -step.z * travel_scale)
	_charted = Vector2(global_position.x, global_position.z)


## Push away from neighbours that are too close.
func _keep_clear() -> Vector3:
	var push := Vector3.ZERO
	for other in neighbours:
		var away := global_position - other.global_position
		away.y = 0.0
		if away == Vector3.ZERO:  # begun at the very same place
			away = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * 0.01
		var gap := away.length()
		if other != self and gap < PERSONAL_SPACE and gap > 0.001:
			push += away / gap * (PERSONAL_SPACE - gap) * 1.6
	return push


func _current_velocity() -> Vector3:
	var current := get_current()
	var drift := current.normalized() * sqrt(current.length()) * current_strength
	return Vector3(drift.x, 0.0, -drift.y)


## Move over the Earth. Near land, slide along the coast instead of onto it.
func _travel(east_m: float, north_m: float) -> void:
	at_shore = false
	_way_open = Vector2.ONE
	if absf(east_m) + absf(north_m) < 0.01:
		return
	var here := Elevation.land_near(_lat, _lon, shore_distance_km)
	for open: Vector2 in [Vector2.ONE, Vector2.RIGHT, Vector2.DOWN]:
		var step := Vector2(east_m, north_m) * open
		var lat := clampf(_lat + step.y / WorldGeo.METERS_PER_DEGREE, -89.0, 89.0)
		var cos_lat := cos(deg_to_rad(lat))
		var lon := wrapf(_lon + step.x / (WorldGeo.METERS_PER_DEGREE * cos_lat), -180.0, 180.0)
		var there := Elevation.land_near(lat, lon, shore_distance_km)
		# Moving away from land is always fine, even from too close.
		if there == 0.0 or there < here:
			_lat = lat
			_lon = lon
			_way_open = open
			return
		# Being pushed onto a coast by the current is not worth a message.
		at_shore = _swimming
	_way_open = Vector2.ZERO


## Steering as (turn, push), each -1..1. Positive turns right / swims head first.
func _steer(delta: float) -> Vector2:
	var input := _swim_input()
	if foraging and foraging.wants_belly_down():
		input = Vector2(0.0, 0.8)  # swim into the dive
	if kelp:
		input = kelp.steer(input)
	own_steer = input
	if bond:
		input = bond.steer(input)
	# Ease in and out of turns, so a tap nudges and holding keeps rotating.
	var turn := input.x * (0.5 if holding_paws or is_feeding() else 1.0)
	_turn = move_toward(_turn, turn, delta * 5.0)
	return Vector2(_turn, input.y)


func _swim_fast() -> bool:
	if bond and bond.is_hurrying():
		return true
	if holding_paws or is_foraging():
		return false
	if auto_swim_fast or touch_fast:
		return true
	return not GameMenu.is_open and Input.is_physical_key_pressed(KEY_SHIFT)


## Keys or on-screen pad as (turn right, forward).
func _swim_input() -> Vector2:
	if auto_swim != Vector2.ZERO:
		return auto_swim
	if GameMenu.is_open:
		return Vector2.ZERO
	var keys := Vector2(
		_key_axis([KEY_A, KEY_LEFT], [KEY_D, KEY_RIGHT]),
		_key_axis([KEY_S, KEY_DOWN], [KEY_W, KEY_UP])
	)
	return (keys + touch_steer).clampf(-1.0, 1.0)


func _key_axis(negative: Array[Key], positive: Array[Key]) -> float:
	var pressed := func(key: Key) -> bool: return Input.is_physical_key_pressed(key)
	return float(positive.any(pressed)) - float(negative.any(pressed))


func _height_at(world: Vector3) -> float:
	return ocean.get_height(world.x, world.z)


func _basis_from(up: Vector3, fwd: Vector3) -> Basis:
	var x := up.cross(fwd).normalized()
	var z := x.cross(up).normalized()
	return Basis(x, up, z)


func _apply_pose() -> void:
	# Flip onto the back (roll 180° around the head-tail axis), then raise the head.
	var b := Basis(Vector3.RIGHT, deg_to_rad(-head_up_degrees)) * Basis(Vector3.BACK, PI)
	_pose.transform = Transform3D(b.scaled(Vector3.ONE * model_scale), Vector3.ZERO)
	# After the flip, model-space height `waterline` sits at local y = 0.
	_pose.position = b * Vector3(0.0, waterline, 0.0) * -model_scale


func _apply_material(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var src := mi.get_active_material(0) as BaseMaterial3D
			if src and src.albedo_texture:
				_material.set_shader_parameter("albedo_tex", src.albedo_texture)
			mi.material_override = _material
		_apply_material(child)
