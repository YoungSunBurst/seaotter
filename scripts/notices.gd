class_name Notices
extends Node
## Announcements from the server, and whether the server is up at all. Both come
## from one small request, which also works for who plays alone.
##
## The number of the latest announcement the player has read stays on the device;
## everything newer is unread, however much that has become.

signal changed

## OFFLINE: this device has no network, so it says nothing about the server.
enum Server { UNKNOWN, UP, DOWN, OFFLINE }

const SAVED := "user://notices.cfg"
const ASK_EVERY := 600.0
## While the player is waiting for the server to come back.
const ASK_EVERY_WAITING := 15.0
const TIME := 6.0
const MOST_BYTES := 512 * 1024
## The numbers are minutes, 202612171432.
const FIRST_POSSIBLE := 202600000000


class Notice:
	var id: int
	var title: String
	var text: String

	func date() -> String:
		@warning_ignore("integer_division")
		var day := id / 10000
		@warning_ignore("integer_division")
		return TranslationServer.translate("%d년 %d월 %d일") % [day / 10000, day / 100 % 100, day % 100]


var server: Server = Server.UNKNOWN
## Newest first.
var unread: Array[Notice] = []
## The player is looking at whether the server is up.
var waiting: bool = false

var _url: String = ""
var _request: HTTPRequest
var _busy: bool = false
var _since: float = 0.0
var _read_up_to: int = 0


func _ready() -> void:
	var saved := ConfigFile.new()
	if saved.load(SAVED) == OK:
		_read_up_to = int(saved.get_value("notices", "read_up_to", 0))
	_request = HTTPRequest.new()
	_request.timeout = TIME
	_request.body_size_limit = MOST_BYTES
	_request.request_completed.connect(_on_answer)
	add_child(_request)


func _process(delta: float) -> void:
	_since += delta
	var trouble := server == Server.DOWN or server == Server.OFFLINE
	if _since > (ASK_EVERY_WAITING if waiting and trouble else ASK_EVERY):
		ask()


func _notification(what: int) -> void:
	# Phones keep a game for days without starting it anew.
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		ask()


## Where to ask; "" for nowhere.
func use_address(url: String) -> void:
	if url == _url:
		return
	_url = url
	_request.cancel_request()
	_busy = false
	server = Server.UNKNOWN
	unread.clear()
	changed.emit()
	ask()


## Look for news now, unless that is being done already.
func ask() -> void:
	_since = 0.0
	if _url == "" or _busy:
		return
	_busy = true
	if _request.request(_url) != OK:
		_busy = false
		_set_server(Server.DOWN)


## The player has read all that is unread now.
func confirm() -> void:
	for notice in unread:
		_read_up_to = maxi(_read_up_to, notice.id)
	unread.clear()
	var saved := ConfigFile.new()
	saved.set_value("notices", "read_up_to", _read_up_to)
	saved.save(SAVED)
	changed.emit()


func _on_answer(
	result: int, code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	_busy = false
	_since = 0.0
	if result != HTTPRequest.RESULT_SUCCESS or code >= 500:
		# Cloudflare answers for a server that is away, with 5xx.
		var offline := result == HTTPRequest.RESULT_CANT_RESOLVE or not _has_network()
		_set_server(Server.OFFLINE if offline else Server.DOWN)
		return
	if code == 200:
		_take(body.get_string_from_utf8())
	server = Server.UP
	changed.emit()


func _set_server(to: Server) -> void:
	server = to
	changed.emit()


func _take(json: String) -> void:
	var parser := JSON.new()
	if parser.parse(json) != OK or not parser.data is Dictionary:
		return
	var told: Variant = (parser.data as Dictionary).get("notices")
	if not told is Array:
		return
	unread.clear()
	for item: Variant in told:
		if not item is Dictionary or not item.get("id") is float:
			continue
		var notice := Notice.new()
		notice.id = int(item["id"])
		notice.title = str(item.get("title", ""))
		notice.text = str(item.get("text", ""))
		if notice.id > maxi(_read_up_to, FIRST_POSSIBLE):
			unread.append(notice)
	unread.sort_custom(func(a: Notice, b: Notice) -> bool: return a.id > b.id)


## Whether this device has any address that others could reach it from.
static func _has_network() -> bool:
	for address in IP.get_local_addresses():
		var local := (
			address.begins_with("127.") or address.begins_with("169.254.")
			or address.to_lower().begins_with("fe80") or address in ["::1", "0:0:0:0:0:0:0:1"]
		)
		if not local:
			return true
	return false
