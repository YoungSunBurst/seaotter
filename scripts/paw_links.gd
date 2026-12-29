class_name PawLinks
extends Node
## Holding paws between players: who asks whom, and every couple in the sea,
## with their arms stretched toward each other. Nobody is held without agreeing;
## the server keeps track of that.

enum News { APART, ASKING, HOLDING }

## Paws can be asked for from this near (metres).
const ASK_DISTANCE := 10.0


## Two otters that agreed to hold paws.
class Link:
	var asker: int
	var other: int
	## Known once one of them lies beside the other.
	var lead: SeaOtter
	var beside: SeaOtter
	var side: float = 1.0
	## How far the arms are stretched, 0..1.
	var weight: float = 0.0
	var over: bool = false

	func has(id: int) -> bool:
		return id == asker or id == other


var online: Online

var _links: Array[Link] = []
## Whom the player has asked, -1 for nobody, and who has asked the player.
var _asked: int = -1
var _askers: Array[int] = []


func _ready() -> void:
	process_priority = 10  # after all otters have moved, so the paws meet exactly
	online.player.foraging.started.connect(_on_player_dived)
	if online.player.kelp:
		online.player.kelp.started.connect(_on_player_dived)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if online.pod.away and key and key.pressed and not key.echo and key.physical_keycode == KEY_E:
		toggle()
		get_viewport().set_input_as_handled()


func on_news(asker: int, other: int, news: News) -> void:
	match news:
		News.ASKING:
			if other == online.my_id:
				_askers.append(asker)
				var them: RemoteOtter = online.others.get(asker)
				if them:
					Sounds.play_at(them, them.global_position, &"call", 0.8)
			elif asker == online.my_id:
				_asked = other
		News.HOLDING:
			_forget_question(asker, other)
			_forget_question(other, asker)
			var link := Link.new()
			link.asker = asker
			link.other = other
			_links.append(link)
		News.APART:
			_forget_question(asker, other)
			_forget_question(other, asker)
			for link in _links:
				if link.has(asker) and link.has(other):
					_end(link)


## An otter left the sea.
func forget(id: int) -> void:
	_forget_question(id, online.my_id)
	_forget_question(online.my_id, id)
	for link in _links:
		if link.has(id):
			_end(link)


func forget_all() -> void:
	_asked = -1
	_askers.clear()
	for link in _links:
		_end(link)


## The one thing that makes sense now: accept, ask, take it back or let go.
func toggle() -> void:
	if _my_link() or _asked >= 0:
		online.send_let_go()
	elif can_toggle():
		online.send_ask(_whom_to_ask())
		Sounds.play_at(online.player, online.player.global_position, &"call", 0.7)


func can_toggle() -> bool:
	if _my_link() or _asked >= 0:
		return true
	var busy := online.player.is_foraging() or online.player.is_in_kelp()
	return not busy and _whom_to_ask() >= 0


func is_holding() -> bool:
	return online.player.bond != null and online.player.bond.is_holding()


## Whether this otter would like to hold the player's paw.
func is_asking(otter: RemoteOtter) -> bool:
	return _askers.any(func(id: int) -> bool: return online.others.get(id) == otter)


func get_label() -> String:
	if is_holding():
		return tr("손 놓기")
	if _my_link() or _asked >= 0:
		return tr("그만")
	return tr("손잡기!") if _askers else tr("손잡기")


func get_hint(with_key: bool) -> String:
	var link := _my_link()
	if is_holding():
		return tr("E: 손 놓기") if with_key else ""
	if link:
		var going := link.asker == online.my_id
		var coming := tr("해달에게 다가가고 있어요…") if going else tr("해달이 다가오고 있어요…")
		return coming + ("    " + tr("E: 그만두기") if with_key else "")
	if _asked >= 0:
		return tr("손을 내밀었어요. 대답을 기다려요…") + ("    " + tr("E: 그만두기") if with_key else "")
	if _askers:
		return tr("옆의 해달이 손잡고 싶어 해요!") + ("    " + tr("E: 손잡기") if with_key else "")
	return tr("E: 옆의 해달에게 손 내밀기") if with_key and can_toggle() else ""


func _my_link() -> Link:
	for link in _links:
		if not link.over and link.has(online.my_id):
			return link
	return null


## Someone who already asked comes first, then the nearest otter with free paws.
func _whom_to_ask() -> int:
	if _askers:
		return _askers[0]
	var best := -1
	var best_distance := ASK_DISTANCE
	for id: int in online.others:
		var otter := online.others[id]
		var distance := otter.get_distance()
		var busy := otter.is_foraging() or otter.is_in_kelp()
		if distance < best_distance and not busy and not _is_taken(id):
			best = id
			best_distance = distance
	return best


func _is_taken(id: int) -> bool:
	return _links.any(func(link: Link) -> bool: return not link.over and link.has(id))


func _forget_question(asker: int, other: int) -> void:
	if asker == online.my_id and other == _asked:
		_asked = -1
	if other == online.my_id:
		_askers.erase(asker)


func _end(link: Link) -> void:
	if not link.over and link.has(online.my_id):
		online.player.bond = null
		online.player.holding_paws = false
		online.update_neighbours()
	link.over = true


## Diving takes both paws.
func _on_player_dived() -> void:
	if _my_link() or _asked >= 0:
		online.send_let_go()


func _process(delta: float) -> void:
	for link: Link in _links.duplicate():
		if not link.over:
			_watch(link)
		var settled := link.lead != null and not link.over
		link.weight = move_toward(link.weight, 1.0 if settled else 0.0, delta * 1.5)
		var gone := not is_instance_valid(link.lead) or not is_instance_valid(link.beside)
		if not gone:
			_show(link)
		if link.over and (gone or link.weight == 0.0):
			_links.erase(link)


## Start the player's part, and find out when the two lie side by side.
func _watch(link: Link) -> void:
	var a := online.get_otter(link.asker)
	var b := online.get_otter(link.other)
	if a == null or b == null:
		return
	var player := online.player
	if link.has(online.my_id):
		if player.bond == null:
			player.bond = PawBond.new(player, b if a == player else a, a == player)
			online.update_neighbours()
		elif player.bond.hopeless:
			online.send_let_go()
	if link.lead:
		return
	for pair: Array in [[a, b], [b, a]]:
		var state: OtterState = (
			player.get_state() if pair[0] == player else (pair[0] as RemoteOtter).get_latest()
		)
		if state.beside:
			link.beside = pair[0]
			link.lead = pair[1]
			link.side = 1.0 if state.on_right else -1.0


## Keep the two together on this screen and stretch their arms.
func _show(link: Link) -> void:
	var weight := smoothstep(0.0, 1.0, link.weight)
	# The player's own otter is never moved for show; the other one is.
	var moved := link.lead if link.beside == online.player else link.beside
	var remote := moved as RemoteOtter
	remote.anchor = link.beside if moved == link.lead else link.lead
	remote.anchor_side = -link.side if moved == link.lead else link.side
	remote.anchor_weight = weight
	remote.process_priority = 1 if weight > 0.0 else 0  # after its partner
	if weight > 0.0:
		SeaOtter.join_paws(link.lead, link.beside, link.side, weight)
