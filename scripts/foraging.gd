class_name Foraging
extends Node3D
## Diving for a clam and eating it, step by step (F starts it).
##
## The otter dives, searches below, comes up on its back with a clam and a
## stone, pounds the clam open on its chest, eats it and drops the shell.
## A small clam is opened with one paw and gone in a single bite. A big one
## takes a big stone in both paws and several bites. Sometimes it finds nothing,
## comes up with empty paws and cries.
## SeaOtter calls [method advance] before moving and [method pose] after the
## model has taken its everyday pose; this only changes what differs from that.

signal started
## A bite of clam went down: `share` of the whole clam.
signal bitten(share: float, big_clam: bool)

enum Stage { IDLE, DIVING, SEARCHING, SURFACING, POUNDING, OPENING, EATING, TIDYING, CRYING }

const DIVE_TIME := 2.1
const SURFACE_TIME := 1.7
const OPEN_TIME := 1.5
const TIDY_TIME := 2.2
const CRY_TIME := 8.5
## Search time is reported to other players in this many steps a second.
const SEARCH_STEPS := 40.0

const DIVE_DEPTH := 1.9
const DIVE_PITCH := deg_to_rad(78.0)
const SURFACE_PITCH := deg_to_rad(-55.0)

# Places on the otter, in the model's space (+Z head, +Y belly, +X right).
const STONE_RAISED := Vector3(0.10, 0.305, 0.17)
const STONE_ON_BELLY := Vector3(0.085, 0.142, 0.06)
const STONE_TUCKED := Vector3(0.18, 0.03, 0.14)
const BIG_STONE_RAISED := Vector3(0.0, 0.39, 0.20)
const BIG_STONE_ON_BELLY := Vector3(0.150, 0.140, 0.0)
const BIG_STONE_OVERBOARD := Vector3(0.31, 0.11, 0.03)
## The short arm only reaches over the clam with the shoulder hunched up.
const SHOULDER_HUNCH := 0.075
## How much longer the arms get to lift the big stone (hidden by the fur).
const BIG_STRETCH := 1.3
## Stone centre to paw centre: the paw holds it from above and outside.
const GRIP := Vector3(0.034, 0.034, 0.012)
## Same for one paw resting on top of the big stone.
const BIG_GRIP := Vector3(0.0, 0.062, 0.02)
## The hinge points left, so the clam opens like a book.
const CLAM_YAW := PI / 2.0

## How often the otter finds nothing at all.
@export_range(0.0, 1.0) var nothing_chance: float = 0.3
## When it does find something, how often that is a big clam.
@export_range(0.0, 1.0) var big_clam_chance: float = 0.4
## Seconds spent below.
@export var shortest_search: float = 3.0
@export var longest_search: float = 5.0

var stage: Stage = Stage.IDLE
## What the otter found on this dive.
var big: bool = false
var empty_handed: bool = false
var otter: SeaOtter

var _time: float = 0.0
var _length: float = 0.0
## Since the dive began, over all stages.
var _elapsed: float = 0.0
var _search_time: float = 0.0
var _strikes: int = 0
var _strikes_done: int = 0
var _strike_time: float = 0.46
## A breather after every few strikes, as long as one strike.
var _strikes_in_a_row: int = 3
var _bites: int = 1
var _bite_time: float = 1.7
var _clam_size: float = 1.0
var _stone_size: float = 1.0
var _splashed: bool = false
## Sounds made in this stage so far.
var _voiced: int = 0
var _tossed: bool = false
var _thrown: Array[Thrown] = []
var _clam: Clam
var _stone: Stone
var _effects: ForageEffects
var _sad_face: SadFace
var _rng := RandomNumberGenerator.new()


## Something let go of, on its way into the water.
class Thrown:
	var node: Node3D
	var velocity: Vector3
	var splash: float
	var wet: bool = false


func _ready() -> void:
	_rng.randomize()
	_effects = ForageEffects.new()
	add_child(_effects)


## Give the otter its props; called by the otter once it is ready.
func setup(for_otter: SeaOtter, model: OtterModel) -> void:
	otter = for_otter
	_effects.ocean = otter.ocean
	_clam = Clam.new()
	_stone = Stone.new()
	_sad_face = SadFace.new()
	model.add_sad_face(_sad_face)
	model.add_child(_clam)
	model.add_child(_stone)
	_clam.hide()
	_stone.hide()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_F:
			start()
			get_viewport().set_input_as_handled()


func start() -> void:
	if stage == Stage.IDLE and not (otter and otter.is_in_kelp()):
		_pick_catch()
		_elapsed = 0.0
		_enter(Stage.DIVING)
		started.emit()


## Put this dive into a report for other players. Everything about a dive is
## settled when it begins, so a few numbers are enough to replay it.
func describe(to: OtterState) -> void:
	if stage == Stage.IDLE:
		return
	to.dive = 1 | int(empty_handed) << 1 | int(big) << 2 | _strikes << 3
	to.dive_search = roundi(_search_time * SEARCH_STEPS)
	to.dive_time = _elapsed


## Replay another player's dive, which is `elapsed` seconds along by now.
func follow(report: OtterState, elapsed: float) -> void:
	if report.dive != 0 and (stage == Stage.IDLE or absf(elapsed - _elapsed) > 0.3):
		empty_handed = report.dive & 2 != 0
		_set_catch(report.dive & 4 != 0, maxi(report.dive >> 3 & 7, 1))
		_search_time = report.dive_search / SEARCH_STEPS
		_skip_to(elapsed)
	elif report.dive == 0 and stage != Stage.IDLE:
		_enter(Stage.IDLE)


func _skip_to(elapsed: float) -> void:
	var at := Stage.DIVING
	var left := elapsed
	while at != Stage.IDLE and left >= _stage_length(at):
		left -= _stage_length(at)
		at = _stage_after(at)
	if at == Stage.IDLE:
		if stage != Stage.IDLE:
			_enter(Stage.IDLE)
		return
	if at > Stage.SURFACING:
		_enter(Stage.SURFACING)  # brings out the clam and the stone
	_enter(at)
	_time = maxf(left, 0.0)
	_elapsed = elapsed


func is_busy() -> bool:
	return stage != Stage.IDLE


func is_crying() -> bool:
	return stage == Stage.CRYING


## On its back at the surface, with the clam or crying over the lack of one.
func is_feeding() -> bool:
	return stage >= Stage.SURFACING


func is_under_water() -> bool:
	return stage == Stage.SEARCHING


## Going down head first starts from the belly.
func wants_belly_down() -> bool:
	return stage == Stage.DIVING


## Move the story along. Call once per frame, before the otter moves.
func advance(delta: float) -> void:
	if stage == Stage.IDLE:
		return
	_time += delta
	_elapsed += delta
	if _time >= _length:
		var left_over := _time - _length
		_enter(_stage_after(stage))
		_time = left_over
	for thrown in _thrown:
		_fly(thrown, delta)


func _stage_after(done: Stage) -> Stage:
	if done == Stage.SURFACING and empty_handed:
		return Stage.CRYING
	if done == Stage.TIDYING or done == Stage.CRYING:
		return Stage.IDLE
	return (done + 1) as Stage


func _stage_length(of: Stage) -> float:
	match of:
		Stage.DIVING:
			return DIVE_TIME
		Stage.SEARCHING:
			return _search_time
		Stage.SURFACING:
			return SURFACE_TIME
		Stage.POUNDING:
			return _strike_start(_strikes - 1) + _strike_time
		Stage.OPENING:
			return OPEN_TIME
		Stage.EATING:
			return _bite_time * _bites
		Stage.TIDYING:
			return TIDY_TIME
		Stage.CRYING:
			return CRY_TIME
	return 0.0


func _enter(next: Stage) -> void:
	stage = next
	_time = 0.0
	_length = _stage_length(stage)
	_splashed = false
	_voiced = 0
	_effects.bubbling = stage == Stage.SEARCHING
	match stage:
		Stage.IDLE:
			_thrown.clear()
			_clam.hide()
			_stone.hide()
		Stage.SURFACING:
			_tossed = false
			_clam.top_level = false
			_stone.top_level = false
			_stone.basis = Basis.from_scale(Vector3.ONE * _stone_size)
			_clam.open = 0.0
			_clam.meat = 1.0
			_clam.visible = not empty_handed
			_stone.visible = not empty_handed
		Stage.POUNDING:
			_strikes_done = 0


## Decide what this dive will bring, and how long it takes to find.
func _pick_catch() -> void:
	empty_handed = _rng.randf() < nothing_chance
	var is_big := not empty_handed and _rng.randf() < big_clam_chance
	_set_catch(is_big, _rng.randi_range(4, 7) if is_big else _rng.randi_range(3, 6))
	_search_time = _rng.randf_range(shortest_search, longest_search)


func _set_catch(is_big: bool, strikes: int) -> void:
	big = is_big
	_strikes = strikes
	if big:
		_clam_size = 1.6
		_stone_size = 1.55
		_strike_time = 0.85
		_strikes_in_a_row = 2
		_bites = 5
		_bite_time = 1.7
	else:
		_clam_size = 0.8
		_stone_size = 1.0
		_strike_time = 0.46
		_strikes_in_a_row = 3
		_bites = 1
		_bite_time = 2.8


## Pose the model for this moment. Call after OtterModel.animate().
func pose(model: OtterModel) -> void:
	model.visible = stage != Stage.SEARCHING
	if stage != Stage.CRYING and _sad_face.visible:
		_sad_face.hide()
		model.squeeze_eyes(1.0, 0.0)
		model.chew(0.0)
	match stage:
		Stage.DIVING:
			_pose_dive(model)
		Stage.SURFACING:
			_pose_surfacing(model)
		Stage.POUNDING:
			_pose_pounding(model)
		Stage.OPENING:
			_pose_opening(model)
		Stage.EATING:
			_pose_eating(model)
		Stage.TIDYING:
			_pose_tidying(model)
		Stage.CRYING:
			_pose_crying(model)


## Roll onto the belly, tip the head down and slide under, tail last.
func _pose_dive(model: OtterModel) -> void:
	var sink := clampf((_time - 0.75) / (DIVE_TIME - 0.75), 0.0, 1.0)
	model.rotation.x += DIVE_PITCH * smoothstep(0.45, 1.35, _time)
	model.position.y -= DIVE_DEPTH * sink * sink
	if _time > 1.15:
		_splash_once(model, 0.8)


## Shoot up head first, then settle on the back holding the catch.
func _pose_surfacing(model: OtterModel) -> void:
	var rise := clampf(_time / 0.75, 0.0, 1.0)
	model.rotation.x += SURFACE_PITCH * (1.0 - smoothstep(0.35, 1.25, _time))
	model.position.y -= 1.5 * (1.0 - rise) * (1.0 - rise)
	model.position.y += 0.07 * sin(PI * clampf((_time - 0.55) / 0.8, 0.0, 1.0))
	if _time > 0.3:
		_splash_once(model, 1.0)
	if empty_handed:
		_show_empty_paws(model, 0.0, 1.0)
	else:
		_hold_catch(model, 0.0, 0.0)
	model.look_at_chest(smoothstep(0.9, SURFACE_TIME, _time))


## Both paws held up in front of the chest, with nothing in them. sunk: how far
## they have dropped to the belly, out of the way of the face.
func _show_empty_paws(model: OtterModel, sunk: float, weight: float) -> void:
	var up := Vector3(0.068, 0.205, 0.155)
	var down := Vector3(0.050, 0.160, 0.075)
	for side: float in [-1.0, 1.0]:
		model.reach(side, up.lerp(down, sunk) * Vector3(side, 1.0, 1.0), weight)


## Look at the empty paws, well up, burst into tears, rub the eyes and get over it.
func _pose_crying(model: OtterModel) -> void:
	var t := _time
	var over := smoothstep(CRY_TIME - 1.4, CRY_TIME - 0.3, t)
	var sadness := smoothstep(0.5, 1.3, t) * (1.0 - over)
	var crying := smoothstep(1.5, 2.2, t) * (1.0 - smoothstep(CRY_TIME - 2.4, CRY_TIME - 1.4, t))
	var flow := smoothstep(1.2, 2.0, t) * (1.0 - over)
	# Sobs come in pulses, each one jolting the body.
	var sob := pow(maxf(sin(t * TAU / 0.95), 0.0), 3.0) * crying
	# One paw at a time wipes an eye, so the face stays in view.
	var rub_left := smoothstep(3.9, 4.3, t) - smoothstep(5.0, 5.4, t)
	var rub_right := smoothstep(5.3, 5.7, t) - smoothstep(6.4, 6.8, t)
	_cry_out(model, t)

	model.rotation.x -= deg_to_rad(2.5) * sob
	model.position.y += 0.012 * sob
	model.look_at_chest(1.0 - over, 0.12 * sadness - 0.13 * sob)
	# A slow "no, nothing there" first, a sway while crying after.
	var shake := sin((t - 0.1) * 7.0) * 0.16 * (1.0 - smoothstep(0.9, 1.5, t)) * smoothstep(0.0, 0.3, t)
	model.turn_head(shake + sin(t * 2.3) * 0.07 * crying)
	var shut := clampf(0.25 * crying + 0.7 * sob + rub_left + rub_right, 0.0, 1.0)
	_sad_face.show_mood(t, sadness, flow, shut)
	model.squeeze_eyes(1.0 + 0.45 * sadness, shut)
	model.chew((0.3 + 0.7 * sob) * crying + absf(sin(t * 17.0)) * 0.15 * sadness)

	_show_empty_paws(model, smoothstep(0.9, 1.7, t), 1.0 - over)
	for side: float in [-1.0, 1.0]:
		var rubbing := rub_right if side > 0.0 else rub_left
		var turn := t * 10.0  # little circles over the eye
		var rub := Vector3(0.012 * side * cos(turn), 0.034 + 0.008 * sin(turn), -0.026)
		model.reach(side, model.get_eye(side) + rub, rubbing, 0.05 * rubbing, lerpf(1.0, 1.4, rubbing))


## A little cry on seeing the empty paws, then one with every sob, each a bit lower.
func _cry_out(model: OtterModel, t: float) -> void:
	const FIRST := 0.7
	var due := FIRST + (0.95 * 0.25 + 1.5) * float(_voiced > 0) + 0.95 * maxf(_voiced - 1, 0)
	if t < due or t > CRY_TIME - 2.2:
		return
	var pitch := (0.85 if _voiced == 0 else 1.08) - 0.03 * _voiced
	Sounds.play_at(self, model.to_global(model.get_mouth()), &"whimper", 0.6 if _voiced == 0 else 0.75, pitch)
	_voiced += 1


func _pose_pounding(model: OtterModel) -> void:
	var index := 0
	while index < _strikes - 1 and _time >= _strike_start(index + 1):
		index += 1
	var phase := (_time - _strike_start(index)) / _strike_time
	var since_hit := INF
	if phase >= 0.8:
		if _strikes_done <= index:
			_strikes_done = index + 1
			var hit := model.to_global(_stone_on_clam())
			_effects.chip(hit, (12 if big else 5) + 2 * index)
			Sounds.play_at(self, hit, &"knock" if big else &"tap", 0.9, 1.0 + 0.03 * (index % 3))
		since_hit = (phase - 0.8) * _strike_time
	elif index > 0:
		since_hit = _time - _strike_start(index - 1) - 0.8 * _strike_time
	var lift := _lift(phase)
	var jolt := _jolt(since_hit)
	_rock_body(model, lift, jolt)
	# The clam is knocked into the fur and springs back.
	_hold_catch(model, lift, 0.012 * jolt)
	model.look_at_chest(1.0, 0.05 * lift - 0.03 * jolt)


## Shock of a blow, seconds after it landed: a sharp rise that dies away.
func _jolt(since_hit: float) -> float:
	return smoothstep(0.0, 0.05, since_hit) * exp(-since_hit * (9.0 if big else 16.0))


## Heaving the big stone moves the whole body, and the blow pushes it down.
func _rock_body(model: OtterModel, lift: float, jolt: float) -> void:
	if big:
		model.rotation.x += deg_to_rad(6.0) * jolt - deg_to_rad(7.0) * lift
		model.position.y += 0.015 * lift - 0.04 * jolt


## The shell gives way; the stone is laid down and the clam folds open.
func _pose_opening(model: OtterModel) -> void:
	if not _splashed:
		_splashed = true
		var hit := model.to_global(_stone_on_clam())
		_effects.chip(hit, 60 if big else 26)
		Sounds.play_at(self, hit, &"crack", 0.9, 0.85 if big else 1.1)
	_rock_body(model, 0.0, _jolt(_time + 0.2 * _strike_time))
	_clam.open = smoothstep(0.35, 1.15, _time)
	var lay_down := smoothstep(0.0, 0.7 if big else 0.55, _time)
	var stone := _stone_on_clam().lerp(_stone_on_belly(), lay_down)
	stone.y += 0.04 * sin(PI * lay_down)
	var lift_clam := smoothstep(0.5, OPEN_TIME, _time)
	_place_clam(_clam_on_chest().lerp(_clam_in_paws(), lift_clam))
	if big:
		# The left paw lets go of the stone first and takes the clam.
		var grip := _big_grip(1.0).lerp(BIG_GRIP, lay_down)
		_reach_far(model, -1.0, _stone_on_clam() + _big_grip(-1.0), 1.0)
		_reach_far(model, 1.0, stone + grip, 1.0)
		_stone.position = stone
		model.reach(-1.0, _clam_side(-1.0), smoothstep(0.0, 0.45, _time))
	else:
		model.reach(-1.0, _clam_side(-1.0), 1.0)
		_hold_stone(model, stone, SHOULDER_HUNCH * (1.0 - lay_down))
		# The paw stops just short of the belly; let the stone settle there.
		_stone.position = _stone.position.lerp(stone, lay_down)
	model.reach(1.0, _clam_side(1.0), smoothstep(0.75, 1.3, _time))
	model.look_at_chest(1.0)


## Bring the clam to the mouth, tear off a bite, lower it a little and chew.
func _pose_eating(model: OtterModel) -> void:
	var bite := minf(floorf(_time / _bite_time), _bites - 1.0)
	var t := _time - bite * _bite_time
	var at_mouth := smoothstep(0.0, 0.4, t) - smoothstep(0.75, 1.1, t)
	var chewing := smoothstep(0.35, 0.5, t) - smoothstep(_bite_time - 0.2, _bite_time, t)
	var eaten := bite + smoothstep(0.45, 0.8, t)
	if _voiced <= bite and t > 0.45:
		_voiced += 1
		bitten.emit(1.0 / _bites, big)
		var mouth_at := model.to_global(model.get_mouth())
		if big:
			Sounds.play_at(self, mouth_at, &"munch", 0.8, randf_range(0.95, 1.1))
		else:
			Sounds.play_at(self, mouth_at, &"gulp", 0.9, 1.2)
	_clam.meat = 1.0 - eaten / _bites
	# Small tugs while the teeth are in the meat.
	var tug := sin(t * 26.0) * 0.004 * at_mouth
	model.look_at_chest(1.0, 0.10 * at_mouth + tug * 4.0)
	model.chew(chewing * (0.5 + 0.5 * sin(t * 19.0)))
	var mouth := model.get_mouth()
	# High enough that the wide shell clears the fur of the neck.
	mouth += Vector3(0.0, 0.052 if big else 0.016, -0.03 - Clam.HALF_WIDTH * (_clam_size - 1.0))
	# A small one is tipped up and emptied in one go.
	var tip := 0.0 if big else deg_to_rad(40.0) * at_mouth
	_place_clam(_clam_in_paws().lerp(mouth, at_mouth) + Vector3.UP * tug, tip)
	model.reach(-1.0, _clam_side(-1.0), 1.0)
	model.reach(1.0, _clam_side(1.0), 1.0)
	_stone.position = _stone_on_belly()


## Fling the empty shell away, then put away the stone: a small one is tucked
## under the arm for next time, a big one is rolled overboard.
func _pose_tidying(model: OtterModel) -> void:
	model.chew(0.0)
	model.look_at_chest(1.0 - smoothstep(0.9, 1.9, _time))
	# Left paw swings the shell out over the water and lets go.
	var swing := smoothstep(0.1, 0.5, _time)
	var left := _clam_in_paws().lerp(Vector3(-0.30, 0.20, 0.20), swing)
	left.y += 0.05 * sin(PI * swing)
	if not _tossed:
		_place_clam(left)
		model.reach(-1.0, _clam_side(-1.0), 1.0)
		if swing >= 1.0:
			_tossed = true
			_throw(_clam, model.global_basis.x.normalized() * -1.3 + Vector3.UP * 1.1, 0.25)
	else:
		model.reach(-1.0, _paw_beside(left, -1.0), 1.0 - smoothstep(0.6, 1.4, _time))

	var relax := 1.0 - smoothstep(1.6, TIDY_TIME, _time)
	var from_clam := _paw_beside(_clam_in_paws(), 1.0)
	var grab := smoothstep(0.1, 0.6, _time)
	if big:
		var push := smoothstep(0.65, 1.2, _time)
		var stone := BIG_STONE_ON_BELLY.lerp(BIG_STONE_OVERBOARD, push)
		if not _stone.top_level:
			_stone.position = stone
			if push >= 1.0:
				_throw(_stone, model.global_basis.x.normalized() * 0.7 + Vector3.UP * 0.4, 0.6)
		model.reach(1.0, from_clam.lerp(stone + BIG_GRIP, grab), relax, 0.0, lerpf(1.0, BIG_STRETCH, grab))
	else:
		var tuck := smoothstep(0.75, 1.45, _time)
		var stone := STONE_ON_BELLY.lerp(STONE_TUCKED, tuck)
		stone.y += 0.07 * sin(PI * tuck)
		model.reach(1.0, from_clam.lerp(stone + GRIP, grab), relax)
		_stone.position = stone
		_stone.scale = Vector3.ONE * (1.0 - smoothstep(1.35, 1.6, _time) * 0.99)
		_stone.visible = _time < 1.6


## Let go of a prop, pushing it relative to the otter's own motion.
func _throw(node: Node3D, push: Vector3, splash: float) -> void:
	var from := node.global_transform
	node.top_level = true
	node.global_transform = from
	var thrown := Thrown.new()
	thrown.node = node
	thrown.velocity = otter.get_ground_velocity() + push
	thrown.splash = splash
	_thrown.append(thrown)


## It arcs through the air, plops in and sinks.
func _fly(thrown: Thrown, delta: float) -> void:
	var at := thrown.node.global_position
	var sea := otter.ocean.get_height(at.x, at.z) if otter.ocean else 0.0
	if at.y > sea:
		thrown.velocity.y -= 9.8 * delta
	elif not thrown.wet:
		thrown.wet = true
		thrown.velocity = otter.get_ground_velocity() + Vector3.DOWN * 0.4
		_effects.splash(at, thrown.splash)
	thrown.node.global_position = at + thrown.velocity * delta
	thrown.node.rotate_object_local(Vector3(0.6, 0.0, 0.8), 7.0 * delta)


func _splash_once(model: OtterModel, strength: float) -> void:
	if not _splashed:
		_splashed = true
		_effects.splash(model.global_position, strength)


## Clam on the chest with the stone above it. lift: 0 = touching, 1 = raised.
func _hold_catch(model: OtterModel, lift: float, knock: float) -> void:
	var down := Vector3.DOWN * knock
	_place_clam(_clam_on_chest() + down)
	if big:
		# Both paws are on the stone; the clam lies in the fur by itself.
		var at := _stone_on_clam().lerp(BIG_STONE_RAISED, lift) + down
		for side: float in [-1.0, 1.0]:
			_reach_far(model, side, at + _big_grip(side), 1.0, 0.035 * lift)
		_stone.position = (model.get_paw(-1.0) + model.get_paw(1.0)) * 0.5 - _big_grip(0.0)
	else:
		model.reach(-1.0, _clam_side(-1.0), 1.0)
		var at := _stone_on_clam().lerp(STONE_RAISED, lift) + down
		_hold_stone(model, at, SHOULDER_HUNCH + 0.035 * lift)


## Right paw holds the small stone.
func _hold_stone(model: OtterModel, at: Vector3, shoulder: float) -> void:
	model.reach(1.0, at + GRIP, 1.0, shoulder)
	_stone.position = model.get_paw(1.0) - GRIP


func _reach_far(
	model: OtterModel, side: float, at: Vector3, weight: float, extra_lift: float = 0.0
) -> void:
	model.reach(side, at, weight, SHOULDER_HUNCH + extra_lift, BIG_STRETCH)


## tip turns the open clam toward the mouth, like a cup.
func _place_clam(at: Vector3, tip: float = 0.0) -> void:
	var facing := Basis(Vector3.RIGHT, tip) * Basis(Vector3.UP, CLAM_YAW)
	_clam.transform = Transform3D(facing * Basis.from_scale(Vector3.ONE * _clam_size), at)


## Where a paw holds the clam: the left one at its hinge, the right at its lips.
func _clam_side(side: float) -> Vector3:
	return _paw_beside(_clam.position, side)


func _paw_beside(clam: Vector3, side: float) -> Vector3:
	return clam + Vector3((0.021 + Clam.HALF_LENGTH * _clam_size) * side, -0.004, -0.004)


## Paws press the big stone from both sides.
func _big_grip(side: float) -> Vector3:
	return Vector3((Stone.HALF_SIZE.x * _stone_size + 0.010) * side, 0.008, 0.0)


func _clam_on_chest() -> Vector3:
	if big:
		return Vector3(0.0, 0.178, 0.145)
	return Vector3(0.005, 0.146 + Clam.HALF_THICKNESS * _clam_size, 0.165)


func _clam_in_paws() -> Vector3:
	return Vector3(0.0, 0.205, 0.13) if big else Vector3(0.0, 0.187, 0.145)


func _stone_on_belly() -> Vector3:
	return BIG_STONE_ON_BELLY if big else STONE_ON_BELLY


## Where the stone's centre is when it touches the shut clam.
func _stone_on_clam() -> Vector3:
	var height := Clam.HALF_THICKNESS * _clam_size + Stone.HALF_SIZE.y * _stone_size
	return _clam_on_chest() + Vector3(0.0 if big else 0.012, height, 0.0)


func _strike_start(index: int) -> float:
	@warning_ignore("integer_division")
	return _strike_time * (index + index / _strikes_in_a_row)


## Height of the stone during one strike: up gently, down hard, tiny rebound.
func _lift(phase: float) -> float:
	if phase < 0.55:
		return smoothstep(0.0, 0.55, phase)
	if phase < 0.8:
		var fall := (phase - 0.55) / 0.25
		return 1.0 - fall * fall
	return 0.08 * sin(PI * clampf((phase - 0.8) / 0.2, 0.0, 1.0))
