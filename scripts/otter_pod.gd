class_name OtterPod
extends Node3D
## Keeps a few wild otters around the player and lets them hold paws (E).

const WILD_OTTER := preload("res://scenes/wild_otter.tscn")
## (body colour, face colour, size) for each otter in turn.
const LOOKS: Array[Array] = [
	[Color(0.34, 0.20, 0.10), Color(0.70, 0.60, 0.46), 0.94],
	[Color(0.19, 0.13, 0.09), Color(0.57, 0.48, 0.37), 1.0],
	[Color(0.40, 0.25, 0.14), Color(0.74, 0.65, 0.52), 0.88],
]

## The player waits (no sprinting) once a called otter is this close.
const WAIT_DISTANCE := 7.0

@export var player: SeaOtter
@export var ocean: Ocean
@export_range(0, 6) var count: int = 3
## An otter this close (metres) answers when called.
@export var call_distance: float = 14.0
## Otters left further behind than this turn up again ahead of the player.
@export var lose_distance: float = 45.0
## Fur layers of the wild otters; fewer is faster.
@export_range(0, 32) var fur_shells: int = 10

var otters: Array[WildOtter] = []
## Paws of real players; they take over while the wild otters are away.
var links: PawLinks
## The wild otters make room while playing together (see Online). Those in view
## stay until nobody is looking, unless hide_all() sends them off at once.
var away: bool = false:
	set(value):
		if value == away:
			return
		away = value
		if partner:
			_let_go()
## The otter coming over or holding paws, if any.
var partner: WildOtter

var _rng := RandomNumberGenerator.new()
## Otter whose arm is linked to the player's. Outlives partner for a moment
## after letting go, while the arms ease back.
var _linked: WildOtter
var _link_weight: float = 0.0


func _ready() -> void:
	# Run after every otter has moved, so the paws meet exactly.
	process_priority = 10
	_rng.randomize()
	var everyone: Array[SeaOtter] = [player]
	var first_angle := _rng.randf() * TAU
	for i in count:
		var look: Array = LOOKS[i % LOOKS.size()]
		var otter := WILD_OTTER.instantiate() as WildOtter
		var model := otter.get_node("Model") as OtterModel
		model.wear(OtterLook.new(look[0], look[1]))
		model.scale = Vector3.ONE * look[2]
		model.fur_shells = fur_shells
		otter.leader = player
		otter.ocean = ocean
		# The first one is close by, the others further out.
		var angle := first_angle + TAU * (i + _rng.randf_range(0.0, 0.4)) / count
		otter.position = player.global_position + _around(angle, 3.0 + 3.0 * i)
		add_child(otter)
		otters.append(otter)
		everyone.append(otter)
	for otter in otters:
		otter.neighbours = everyone
	if player.foraging:
		player.foraging.started.connect(_on_player_dived)
	if player.kelp:
		player.kelp.started.connect(_on_player_dived)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_E:
			toggle_hold()
			get_viewport().set_input_as_handled()


## Call the nearest otter over, or let go of the current one.
func toggle_hold() -> void:
	if away:
		links.toggle()
		return
	if partner:
		_let_go()
		return
	if player.is_foraging() or player.is_in_kelp():
		return
	partner = get_nearest()
	if partner:
		partner.call_over()
		Sounds.play_at(player, player.global_position, &"call", 0.7)


## Nearest otter within calling distance, or null.
func get_nearest() -> WildOtter:
	if away:
		return null
	var best: WildOtter = null
	var best_distance := call_distance
	for otter in otters:
		var distance := otter.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best = otter
			best_distance = distance
	return best


## Whether the paw button does anything right now.
func can_toggle() -> bool:
	if away:
		return links.can_toggle()
	var busy := player.is_foraging() or player.is_in_kelp()
	return partner != null or (not busy and get_nearest() != null)


## What the paw button does right now.
func get_label() -> String:
	if away:
		return links.get_label()
	if is_holding():
		return tr("손 놓기")
	return tr("그만") if partner else tr("손잡기")


## What is going on, and unless the buttons say so, what E does about it.
func get_hint(with_key: bool) -> String:
	if away:
		return links.get_hint(with_key)
	if is_holding():
		return tr("E: 손 놓기") if with_key else ""
	if partner:
		return tr("해달이 다가오고 있어요…") + ("    " + tr("E: 그만 부르기") if with_key else "")
	return tr("E: 근처 해달과 손잡기") if with_key and can_toggle() else ""


func is_holding() -> bool:
	if away:
		return links.is_holding()
	return partner != null and partner.state == WildOtter.State.HOLDING


func _process(delta: float) -> void:
	for otter in otters:
		if away:
			if otter.visible and _is_out_of_sight(otter):
				_show(otter, false)
		elif not otter.visible:
			_bring_back(otter)
			_show(otter, true)
		elif otter.global_position.distance_to(player.global_position) > lose_distance:
			if otter == partner:
				_let_go()
			_bring_back(otter)
	if partner:
		# Slow down for an otter that has nearly arrived, so it can line up.
		var apart := partner.global_position.distance_to(player.global_position)
		player.holding_paws = partner.state != WildOtter.State.COMING or apart < WAIT_DISTANCE
	_update_link(delta)


## Diving takes both paws.
func _on_player_dived() -> void:
	if partner:
		_let_go()


func _let_go() -> void:
	partner.let_go()
	partner = null
	player.holding_paws = false


func _update_link(delta: float) -> void:
	if _link_weight <= 0.0:
		_linked = partner
	if _linked == null:
		return
	var goal := partner.get_reach() if _linked == partner else 0.0
	_link_weight = move_toward(_link_weight, goal, delta * (4.0 if player.is_foraging() else 1.5))
	if _link_weight > 0.0:
		SeaOtter.join_paws(player, _linked, _linked.side, smoothstep(0.0, 1.0, _link_weight))


## Gone at once, in view or not.
func hide_all() -> void:
	for otter in otters:
		_show(otter, false)


func _show(otter: WildOtter, here: bool) -> void:
	otter.visible = here
	otter.process_mode = Node.PROCESS_MODE_INHERIT if here else Node.PROCESS_MODE_DISABLED


func _is_out_of_sight(otter: WildOtter) -> bool:
	var at := otter.global_position
	if at.distance_to(player.global_position) > lose_distance * 0.8:
		return true
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return true
	return camera.get_frustum().any(func(side: Plane) -> bool: return side.distance_to(at) > 1.5)


## Far enough away that appearing in the swell goes unnoticed.
func _bring_back(otter: WildOtter) -> void:
	var v := player.get_ground_velocity()
	var ahead := atan2(v.x, v.z) if v.length() > 0.3 else _rng.randf() * TAU
	var at := player.global_position
	at += _around(ahead + _rng.randf_range(-0.7, 0.7), lose_distance * 0.9)
	at.y = ocean.get_height(at.x, at.z)
	otter.global_position = at


func _around(angle: float, radius: float) -> Vector3:
	return Vector3(sin(angle), 0.0, cos(angle)) * radius
