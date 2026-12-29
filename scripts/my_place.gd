class_name MyPlace
extends RefCounted
## Where on Earth the player's otter was last, to go on from there next time.

const FILE := "user://my_place.cfg"
## Written here first: the game may be closed in the middle of it.
const DRAFT := "user://my_place.tmp"

var lat_lon: Vector2
## Where the head points, clockwise from north, in radians.
var heading: float


func _init(at: Vector2, towards: float) -> void:
	lat_lon = at
	heading = towards


## Null when there is none yet, or nothing sensible.
static func load_mine() -> MyPlace:
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return null
	var at: Variant = file.get_value("place", "lat_lon", null)
	var towards: Variant = file.get_value("place", "heading", 0.0)
	if not at is Vector2 or not (at as Vector2).is_finite():
		return null
	if absf(at.x) > 90.0 or absf(at.y) > 180.0:
		return null
	return MyPlace.new(at, towards if towards is float and is_finite(towards) else 0.0)


func save_mine() -> void:
	var file := ConfigFile.new()
	file.set_value("place", "lat_lon", lat_lon)
	file.set_value("place", "heading", heading)
	var error := file.save(DRAFT)
	if error == OK:
		error = DirAccess.rename_absolute(DRAFT, FILE)
	if error != OK:
		push_error("could not keep the place: %s" % error_string(error))


static func forget() -> void:
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)
