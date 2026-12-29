class_name Online
extends Node3D
## Playing together: the connection to the server, the shared clock, and the
## other players' otters (children of this node). Everyone who plays together
## is in the same sea, each at the place on Earth where that otter was last.
##
## The server is a separate project (seaotter-server) and is never part of the
## game; all the game knows is its address. Without one, playing together is
## not offered at all.

signal changed
## A board came from the server; see boards.
signal board_came(period: int)

enum Status { OFF, CONNECTING, TOGETHER, RECONNECTING }

## Where players meet. For trying out another server, --server= sets an address
## on this device (see main.gd).
const PUBLIC_SERVER := "wss://seaotter.dingchoworld.com/ws"
const SETTINGS := "user://test_server.cfg"

const VERSION := 5
const REPORTS_PER_SECOND := 12.0
const PING_EVERY := 2.0
## Quick pings at first, to get the clock right at once.
const FIRST_PINGS := 5
const FIRST_PING_EVERY := 0.15
const CONNECT_TIME := 8.0
## Keep trying to get in this long the first time.
const JOIN_TIME := 15.0
## Keep trying to get back this long; the server keeps the sea as it was a bit longer.
const RECONNECT_TIME := 120.0
## Clock errors are evened out gently (seconds per second) unless this large.
const CLOCK_SLEW := 0.04
const CLOCK_JUMP := 0.4
## Who has held paws with the most otters: in the last day, week, or ever.
enum Period { DAY, WEEK, EVER }

const REMOTE_OTTER := preload("res://scenes/remote_otter.tscn")
const REFUSALS: Dictionary[int, String] = {
	1: "새 버전이 나왔어요. 앱을 업데이트해 주세요.",
	3: "바다가 가득 찼어요. 잠시 뒤에 다시 해주세요.",
}
## Also what a server that does not answer at all comes down to for players.
const MAINTENANCE := "지금은 서버 점검 중이에요. 잠시 뒤에 다시 해주세요."
const OFFLINE := "인터넷에 연결되어 있지 않아요. 연결을 확인해 주세요."
const LOST := "연결이 끊겼어요."

@export var player: SeaOtter
@export var ocean: Ocean
@export var pod: OtterPod
@export var fur_shells: int = 10

var status: Status = Status.OFF
## Why playing together ended, for the menu to show.
var message: String = ""
var others: Dictionary[int, RemoteOtter] = {}
## What the others look like, by number; may be known before they are seen.
var _looks: Dictionary[int, OtterLook] = {}
## This player's number in the sea, -1 when alone.
var my_id: int = -1
## What everyone calls this otter, as (number, word) for OtterName.say();
## known once together.
var my_name := Vector2i.ZERO
## The others' names, by their number in the sea.
var names: Dictionary[int, Vector2i] = {}
## The latest board of each Period: {"rank", "friends", "top": [{"rank",
## "name", "friends"}, …]}; rank 0 for no friends yet.
var boards: Dictionary[int, Dictionary] = {}
var paws: PawLinks
var notices: Notices

var _server: String = PUBLIC_SERVER
var _socket: WebSocketPeer
## Connections being closed; they need attention until that is done.
var _closing: Array[WebSocketPeer] = []
var _greeted: bool = false
## Tells the server that it is the same player coming back. Not from randi():
## that gives the same numbers to games started at the same moment.
var _session: int = Crypto.new().generate_random_bytes(8).decode_s64(0)
## Seconds in the current attempt, and since joining began or the line was lost.
var _waiting: float = 0.0
var _trying_for: float = 0.0
var _retry_in: float = 0.0
var _retry_gap: float = 1.0

var _report_in: float = 0.0
var _ping_in: float = 0.0
var _pings: int = 0
## Sea time minus this device's clock: in use, and best known.
var _offset: float = 0.0
var _best_offset: float = 0.0
## Recent (round trip, offset); the fastest trip gives the best offset.
var _samples: Array[Vector2] = []
var _sample_base: float = 0.0


func _ready() -> void:
	process_priority = -20  # before the ocean, which needs the clock
	var settings := ConfigFile.new()
	_server = _page_server()
	if settings.load(SETTINGS) == OK:
		_server = settings.get_value("online", "server", _server)
	paws = PawLinks.new()
	paws.online = self
	add_child(paws)
	pod.links = paws
	notices = Notices.new()
	add_child(notices)
	notices.use_address(web_address("/notices"))


## Use another server on this device from now on; "none" goes back to normal.
func use_server(url: String) -> void:
	var settings := ConfigFile.new()
	if url == "none":
		_server = _page_server()
	else:
		_server = url
		settings.set_value("online", "server", url)
	settings.save(SETTINGS)
	notices.use_address(web_address("/notices"))
	changed.emit()


## In a browser the game came from our server, so that is the one to join: the
## public site gets the public sea, and a test server on this computer
## (tools/dev_web.sh) its own sea, away from the real players.
static func _page_server() -> String:
	if not OS.has_feature("web"):
		return PUBLIC_SERVER
	var origin: Variant = JavaScriptBridge.eval("location.origin", true)
	if not origin is String or not (origin as String).begins_with("http"):
		return PUBLIC_SERVER
	return (origin as String).replace("https://", "wss://").replace("http://", "ws://") + "/ws"


## Where the server has a page, "" without a server.
func web_address(page: String) -> String:
	if _server == "":
		return ""
	var url := _server.trim_suffix("/ws")
	return url.replace("ws://", "http://").replace("wss://", "https://") + page


func is_available() -> bool:
	return _server != ""


func is_together() -> bool:
	return status == Status.TOGETHER or status == Status.RECONNECTING


func player_count() -> int:
	return others.size() + 1


func join() -> void:
	leave()
	_trying_for = 0.0
	_retry_gap = 1.0
	_set_status(Status.CONNECTING)
	_connect()
	notices.server = Notices.Server.UNKNOWN  # what it was before may be over
	notices.ask()


func leave() -> void:
	message = ""
	boards.clear()
	_hang_up()
	_forget_others()
	_set_status(Status.OFF)


## Seconds on the clock that everyone in the sea shares.
func sea_time() -> float:
	return _clock() + _offset


func _clock() -> float:
	return Time.get_ticks_usec() / 1e6


func _set_status(to: Status) -> void:
	status = to
	_watch_company()
	changed.emit()


func _connect() -> void:
	_hang_up()
	_greeted = false
	_waiting = 0.0
	_socket = WebSocketPeer.new()
	if _socket.connect_to_url(_server) != OK:
		_socket = null


func _hang_up() -> void:
	if _socket:
		_socket.close()
		_closing.append(_socket)
		_socket = null


func _process(delta: float) -> void:
	for socket: WebSocketPeer in _closing.duplicate():
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_closing.erase(socket)
	if status == Status.OFF:
		return
	if status == Status.CONNECTING and _is_server_away():
		_give_up(_trouble(MAINTENANCE))  # no use in letting the player wait
		return
	if status != Status.TOGETHER:
		_trying_for += delta
	if _socket == null:
		_retry_in -= delta
		if status == Status.CONNECTING and _trying_for > JOIN_TIME:
			_give_up(_trouble(MAINTENANCE))
		elif _trying_for > RECONNECT_TIME:
			_give_up(_trouble(LOST))
		elif _retry_in <= 0.0:
			_connect()
	else:
		_talk(delta)
	if is_together():
		_keep_time(delta)


func _talk(delta: float) -> void:
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not _greeted:
		_greeted = true
		_say_hello()
	# Last words, such as why the server refused, may come together with the
	# goodbye, so read before looking at that. Any message may end the connection.
	while _socket and _socket.get_available_packet_count() > 0:
		_hear(_socket.get_packet())
	if _socket and state == WebSocketPeer.STATE_CLOSED:
		_on_lost()
	if _socket == null or state != WebSocketPeer.STATE_OPEN and my_id >= 0:
		return
	if my_id < 0:
		_waiting += delta
		if _waiting > CONNECT_TIME:
			_hang_up()
			_on_lost()
		return
	_report_in -= delta
	if _report_in <= 0.0:
		_report_in = maxf(_report_in + 1.0 / REPORTS_PER_SECOND, 0.0)
		_send_report()
	_ping_in -= delta
	if _ping_in <= 0.0:
		_pings += 1
		_ping_in = FIRST_PING_EVERY if _pings < FIRST_PINGS else PING_EVERY
		_send_ping()


func _on_lost() -> void:
	_socket = null
	if status == Status.TOGETHER:
		_trying_for = 0.0
		_retry_gap = 1.0
		_forget_others()
		_set_status(Status.RECONNECTING)
	notices.ask()  # to know whether it is the server
	_retry_in = _retry_gap
	_retry_gap = minf(_retry_gap * 1.6, 8.0)


func _is_server_away() -> bool:
	return notices.server == Notices.Server.DOWN or notices.server == Notices.Server.OFFLINE


## What to tell the player when there is no connection.
func _trouble(otherwise: String) -> String:
	match notices.server:
		Notices.Server.DOWN:
			return MAINTENANCE
		Notices.Server.OFFLINE:
			return OFFLINE
	return otherwise


func _give_up(why: String) -> void:
	leave()
	message = why
	changed.emit()


func _packet(kind: int) -> StreamPeerBuffer:
	var out := StreamPeerBuffer.new()
	out.put_u8(kind)
	return out


func _say_hello() -> void:
	var out := _packet(1)
	out.put_u8(VERSION)
	out.put_u64(_session)
	out.put_data(OtterName.my_key())
	_socket.send(out.data_array)


func _send_report() -> void:
	var state := player.get_state()
	state.time = sea_time()
	var out := _packet(2)
	state.write(out)
	_socket.send(out.data_array)


func _send_ping() -> void:
	var out := _packet(3)
	out.put_double(_clock())
	_socket.send(out.data_array)


## Ask for an otter's paw, or accept when it asked first.
func send_ask(id: int) -> void:
	if status == Status.TOGETHER:
		var out := _packet(4)
		out.put_u8(id)
		_socket.send(out.data_array)


## Tell the others what the player's otter looks like now.
func send_look() -> void:
	if status == Status.TOGETHER:
		var out := _packet(6)
		out.put_data(player.get_look().to_bytes())
		_socket.send(out.data_array)


func send_let_go() -> void:
	if status == Status.TOGETHER:
		_socket.send(_packet(5).data_array)


## Ask who has held paws with the most otters; board_came tells when it is here.
func ask_board(period: Period) -> void:
	if status == Status.TOGETHER and my_id >= 0:
		var out := _packet(7)
		out.put_u8(period)
		_socket.send(out.data_array)


## What the others call the otter with that number in the sea; "" if not known.
func name_of(id: int) -> String:
	return OtterName.say(my_name if id == my_id else names.get(id, Vector2i.ZERO))


func _hear(packet: PackedByteArray) -> void:
	var from := StreamPeerBuffer.new()
	from.data_array = packet
	match from.get_u8():
		129:
			_on_welcome(from)
		130:
			_remove_other(from.get_u8())
		131:
			while from.get_available_bytes() > OtterState.SIZE:
				var id := from.get_u8()
				var state := OtterState.read(from)
				if id != my_id:
					_other(id).report(state)
		132:
			var sent := from.get_double()
			_on_clock_sample(_clock() - sent, from.get_double())
		133:
			_on_refused(from.get_u8())
		134:
			var asker := from.get_u8()
			var other := from.get_u8()
			paws.on_news(asker, other, from.get_u8() as PawLinks.News)
		135:
			while from.get_available_bytes() > 2:
				var id := from.get_u8()
				var look: PackedByteArray = from.get_data(from.get_u8())[1]
				_looks[id] = OtterLook.from_bytes(look)
				if others.has(id):
					others[id].wear(_looks[id])
		136:
			_on_board(from)
		137:
			while from.get_available_bytes() >= 6:
				var id := from.get_u8()
				var number := from.get_u32()
				names[id] = Vector2i(number, from.get_u8())
			changed.emit()


func _on_welcome(from: StreamPeerBuffer) -> void:
	my_id = from.get_u8()
	_offset = from.get_double() - _clock()
	var number := from.get_u32()
	my_name = Vector2i(number, from.get_u8())
	_best_offset = _offset
	_samples.clear()
	_pings = 0
	_ping_in = 0.0
	_report_in = 0.0
	ocean.wave_clock = sea_time()
	message = ""
	_set_status(Status.TOGETHER)
	send_look()


func _on_board(from: StreamPeerBuffer) -> void:
	var period := from.get_u8()
	var board := {"rank": from.get_u32(), "friends": from.get_u16(), "top": []}
	while from.get_available_bytes() >= 11:
		var rank := from.get_u32()
		var number := from.get_u32()
		var word := from.get_u8()
		board["top"].append({"rank": rank, "name": Vector2i(number, word), "friends": from.get_u16()})
	boards[period] = board
	board_came.emit(period)


func _on_refused(reason: int) -> void:
	_give_up(REFUSALS.get(reason, MAINTENANCE))


func _on_clock_sample(round_trip: float, server_time: float) -> void:
	var offset := server_time + round_trip * 0.5 - _clock()
	if _samples.is_empty():
		_sample_base = offset  # Vector2 is only 32-bit, so keep differences
	_samples.append(Vector2(round_trip, offset - _sample_base))
	if _samples.size() > 10:
		_samples.pop_front()
	var best := _samples[0]
	for sample in _samples:
		if sample.x <= best.x:
			best = sample
	_best_offset = _sample_base + best.y


func _keep_time(delta: float) -> void:
	if absf(_best_offset - _offset) > CLOCK_JUMP:
		_offset = _best_offset
	else:
		_offset = move_toward(_offset, _best_offset, CLOCK_SLEW * delta)
	ocean.wave_clock = sea_time() - delta  # the ocean adds this frame itself


func _other(id: int) -> RemoteOtter:
	if others.has(id):
		return others[id]
	var otter := REMOTE_OTTER.instantiate() as RemoteOtter
	var usual: Array = RemoteOtter.LOOKS[id % RemoteOtter.LOOKS.size()]
	otter.wear(_looks.get(id, OtterLook.new(usual[0], usual[1])))
	(otter.get_node("Model") as OtterModel).fur_shells = fur_shells
	otter.online = self
	otter.ocean = ocean
	add_child(otter)
	others[id] = otter
	_on_others_changed()
	return otter


func _remove_other(id: int) -> void:
	paws.forget(id)
	_looks.erase(id)
	names.erase(id)
	if others.has(id):
		others[id].queue_free()
		others.erase(id)
		_on_others_changed()


func _forget_others() -> void:
	paws.forget_all()  # needs to know which otter was the player
	my_id = -1
	for id: int in others.keys():
		others[id].queue_free()
	others.clear()
	_looks.clear()
	names.clear()
	_on_others_changed()


func _on_others_changed() -> void:
	update_neighbours()
	changed.emit()


## Everyone's wild otters would be somewhere else, and holding their paws would
## count for nothing on the board, so together there are only players.
func _watch_company() -> void:
	var together := is_together()
	if together and not pod.away:
		pod.away = true
		pod.hide_all()
	elif not together:
		pod.away = false


## The player keeps clear of everyone but the otter it holds paws with.
func update_neighbours() -> void:
	player.neighbours.assign(others.values())
	if player.bond:
		player.neighbours.erase(player.bond.partner)


## The player's own otter or another one; null until it has been heard of.
func get_otter(id: int) -> SeaOtter:
	return player if id == my_id else others.get(id)
