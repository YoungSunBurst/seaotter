class_name OtterLook
extends RefCounted
## What an otter looks like, as chosen by its player. Kept on this device and
## sent to the other players.

enum Size { FUR, BODY, TAIL, HEAD, EYES, EARS, NOSE, WHISKERS }
enum Part { BODY, FACE, PAWS, EYES, NOSE, WHISKERS }
## The colours sent first, in this order; the whiskers came later, so theirs
## is sent at the end.
const FIRST_PARTS: Array[Part] = [Part.BODY, Part.FACE, Part.PAWS, Part.EYES, Part.NOSE]
## How the fur lies: as usual, combed toward the tail, every which way, or in
## wet spikes.
enum FurStyle { PLAIN, COMBED, FLUFFY, SPIKY }

const FILE := "user://my_otter.cfg"
## Smallest and largest each thing gets, relative to a plain sea otter.
const RANGES: Dictionary[Size, Vector2] = {
	Size.FUR: Vector2(0.35, 1.8),
	Size.BODY: Vector2(0.82, 1.28),
	Size.TAIL: Vector2(0.6, 1.5),
	Size.HEAD: Vector2(0.82, 1.28),
	Size.EYES: Vector2(0.7, 1.6),
	Size.EARS: Vector2(0.5, 2.0),
	Size.NOSE: Vector2(0.6, 1.6),
	Size.WHISKERS: Vector2(0.3, 2.4),
}
const PLAIN: Dictionary[Part, Color] = {
	Part.BODY: Color(0.25, 0.17, 0.11),
	Part.FACE: Color(0.70, 0.62, 0.50),
	Part.PAWS: Color(0.11, 0.08, 0.06),
	Part.EYES: Color(0.02, 0.015, 0.01),
	Part.NOSE: Color(0.03, 0.03, 0.03),
	Part.WHISKERS: Color(0.92, 0.9, 0.84),
}

## -1 = smallest, 0 = plain, 1 = largest.
var sizes: Dictionary[Size, float] = {}
var colors: Dictionary[Part, Color] = {}
var fur_style: FurStyle = FurStyle.PLAIN
## How many hairs: -1 = few, 0 = plain, 1 = many.
var fur_amount: float = 0.0
## Which way the whiskers point: -1 = drooping, 0 = plain, 1 = swept up.
var whisker_lift: float = 0.0


func _init(body: Color = PLAIN[Part.BODY], face: Color = PLAIN[Part.FACE]) -> void:
	for size: Size in RANGES:
		sizes[size] = 0.0
	colors = PLAIN.duplicate()
	colors[Part.BODY] = body
	colors[Part.FACE] = face


## How many times as large as on a plain otter.
func factor(size: Size) -> float:
	var ends := RANGES[size]
	return lerpf(1.0, ends.y if sizes[size] > 0.0 else ends.x, absf(sizes[size]))


## Hairs per area, as a share of a plain otter's, along each direction.
func fur_density() -> float:
	return lerpf(1.0, 1.7 if fur_amount > 0.0 else 0.55, absf(fur_amount))


## The look kept on this device, or null if none has been chosen yet.
static func load_mine() -> OtterLook:
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return null
	var look := OtterLook.new()
	for size: Size in look.sizes:
		var kept: Variant = file.get_value("sizes", _key(Size, size), 0.0)
		look.sizes[size] = clampf(kept, -1.0, 1.0) if kept is float else 0.0
	for part: Part in look.colors:
		var kept: Variant = file.get_value("colors", _key(Part, part), PLAIN[part])
		look.colors[part] = kept if kept is Color else PLAIN[part]
	var style: Variant = file.get_value("fur", "style", 0)
	if style is int and style >= 0 and style < FurStyle.size():
		look.fur_style = style
	var amount: Variant = file.get_value("fur", "amount", 0.0)
	look.fur_amount = clampf(amount, -1.0, 1.0) if amount is float else 0.0
	var lift: Variant = file.get_value("whiskers", "lift", 0.0)
	look.whisker_lift = clampf(lift, -1.0, 1.0) if lift is float else 0.0
	return look


func save_mine() -> void:
	var file := ConfigFile.new()
	for size: Size in sizes:
		file.set_value("sizes", _key(Size, size), sizes[size])
	for part: Part in colors:
		file.set_value("colors", _key(Part, part), colors[part])
	file.set_value("fur", "style", fur_style)
	file.set_value("fur", "amount", fur_amount)
	file.set_value("whiskers", "lift", whisker_lift)
	var error := file.save(FILE)
	if error != OK:
		push_error("could not keep the look: %s" % error_string(error))


static func _key(names: Dictionary, value: int) -> String:
	return (names.find_key(value) as String).to_lower()


## For the other players. New things go at the end: older games leave them out
## and newer ones fill in what is missing.
func to_bytes() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	for size: Size in RANGES:
		out.put_8(roundi(sizes[size] * 100.0))
	for part in FIRST_PARTS:
		_put_color(out, colors[part])
	out.put_u8(fur_style)
	out.put_8(roundi(fur_amount * 100.0))
	_put_color(out, colors[Part.WHISKERS])
	out.put_8(roundi(whisker_lift * 100.0))
	return out.data_array


static func from_bytes(bytes: PackedByteArray) -> OtterLook:
	var look := OtterLook.new()
	var from := StreamPeerBuffer.new()
	from.data_array = bytes
	for size: Size in RANGES:
		if from.get_available_bytes() >= 1:
			look.sizes[size] = clampf(from.get_8() / 100.0, -1.0, 1.0)
	for part in FIRST_PARTS:
		if from.get_available_bytes() >= 3:
			look.colors[part] = Color8(from.get_u8(), from.get_u8(), from.get_u8())
	if from.get_available_bytes() >= 2:
		var style := from.get_u8()
		look.fur_style = style if style < FurStyle.size() else FurStyle.PLAIN
		look.fur_amount = clampf(from.get_8() / 100.0, -1.0, 1.0)
	if from.get_available_bytes() >= 4:
		look.colors[Part.WHISKERS] = Color8(from.get_u8(), from.get_u8(), from.get_u8())
		look.whisker_lift = clampf(from.get_8() / 100.0, -1.0, 1.0)
	return look


static func _put_color(out: StreamPeerBuffer, color: Color) -> void:
	for value: int in [color.r8, color.g8, color.b8]:
		out.put_u8(value)
