class_name FriendBoard
extends PanelContainer
## While playing together: who has held paws with the most different otters in
## the last 24 hours, the last 7 days or ever, and where this otter stands.
## Top right, see-through, and folds away to its title. The server keeps the
## count (see Online.ask_board); the same otter again counts once.

const FILE := "user://board.cfg"
const WIDTH := 250.0
const MARGIN := 16.0
## Seconds between two looks at the board while it is open.
const ASK_EVERY := 20.0
const FONT := 14
const INK := Color(1.0, 1.0, 1.0, 0.92)
const DIM := Color(1.0, 1.0, 1.0, 0.6)
const MINE := Color(1.0, 0.85, 0.45)
const OUTLINE := Color(0.02, 0.08, 0.15, 0.6)
const PERIODS: Array[String] = ["일간", "주간", "전체"]

@export var online: Online
@export var minimap: Minimap
@export var menu: GameMenu

var folded: bool = false
var period: Online.Period = Online.Period.DAY

var _ask_in: float = 0.0
var _title: Button
var _body: VBoxContainer
var _tabs: Array[Button] = []
var _rows: GridContainer
var _hint: Label
## What the rows were made from; they are made again only when that changes.
var _shown: String = ""
var _open_icon: ImageTexture
var _folded_icon: ImageTexture


func _ready() -> void:
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		folded = file.get_value("board", "folded", false) == true
		var kept: Variant = file.get_value("board", "period", Online.Period.DAY)
		if kept is int and kept >= 0 and kept < PERIODS.size():
			period = kept
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", _box(Color(0.03, 0.08, 0.14, 0.42), 10.0, 8.0))
	_open_icon = _arrow(true)
	_folded_icon = _arrow(false)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	_title = Button.new()
	_title.text = "손잡은 친구"
	_title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.focus_mode = Control.FOCUS_NONE
	_title.flat = true
	_title.add_theme_font_size_override("font_size", 15)
	_title.add_theme_color_override("font_color", INK)
	_title.add_theme_color_override("font_hover_color", Color.WHITE)
	_title.add_theme_color_override("font_pressed_color", Color.WHITE)
	_title.add_theme_color_override("icon_normal_color", INK)
	_title.add_theme_constant_override("h_separation", 8)
	_title.pressed.connect(Sounds.click)
	_title.pressed.connect(func() -> void: _fold(not folded))
	column.add_child(_title)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	column.add_child(_body)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	_body.add_child(tabs)
	for i in PERIODS.size():
		var tab := Button.new()
		tab.text = PERIODS[i]
		tab.focus_mode = Control.FOCUS_NONE
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 13)
		tab.pressed.connect(Sounds.click)
		tab.pressed.connect(_choose.bind(i))
		tabs.add_child(tab)
		_tabs.append(tab)
	_rows = GridContainer.new()
	_rows.columns = 3
	_rows.add_theme_constant_override("h_separation", 8)
	_rows.add_theme_constant_override("v_separation", 3)
	_body.add_child(_rows)
	_hint = _label("", DIM, 13)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS
	_body.add_child(_hint)
	online.board_came.connect(_on_board_came)
	_fold(folded)
	_choose(period)


func _process(delta: float) -> void:
	visible = online.is_together() and online.my_id >= 0 and not GameMenu.is_open and not minimap.large
	if not visible:
		_ask_in = 0.0  # look again as soon as it is back
		return
	if not folded:
		_ask_in -= delta
		if _ask_in <= 0.0:
			_ask_in = ASK_EVERY
			online.ask_board(period)
		_show_board()
	custom_minimum_size.x = 0.0 if folded else WIDTH
	reset_size()
	var view := get_viewport_rect().size
	var safe := Device.safe_margins(get_viewport())
	if TouchControls.active:
		# The map is in this corner with buttons; beside it.
		position = Vector2(minimap.position.x - size.x - 10.0, minimap.position.y)
	else:
		position = Vector2(view.x - size.x - MARGIN - safe.z, MARGIN + safe.y)
	var top := menu.get_top_rect().grow(6.0)
	if top.intersects(get_global_rect()):
		position.y = top.end.y


func _fold(fold: bool) -> void:
	folded = fold
	_body.visible = not fold
	_title.icon = _folded_icon if fold else _open_icon
	_ask_in = 0.0
	_keep()


func _choose(which: int) -> void:
	period = which as Online.Period
	for i in _tabs.size():
		var chosen := i == which
		var fill := Color(0.14, 0.36, 0.52, 0.85) if chosen else Color(0.10, 0.20, 0.30, 0.45)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			_tabs[i].add_theme_stylebox_override(state, _box(fill.lightened(0.1 if state == "hover" else 0.0), 6.0, 3.0))
		_tabs[i].add_theme_color_override("font_color", INK if chosen else DIM)
	_ask_in = 0.0
	_keep()


func _keep() -> void:
	var file := ConfigFile.new()
	file.set_value("board", "folded", folded)
	file.set_value("board", "period", period)
	file.save(FILE)


func _on_board_came(which: int) -> void:
	if which == period:
		_show_board()


## Make the rows again, if what they show has changed.
func _show_board() -> void:
	var board: Dictionary = online.boards.get(period, {})
	var shown := "%s|%s|%s|%s" % [period, board, online.my_name, TranslationServer.get_locale()]
	if shown == _shown:
		return
	_shown = shown
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var me := OtterName.say(online.my_name)
	if board.is_empty():
		_hint.text = "…"
		return
	var top: Array = board["top"]
	var mine_shown := false
	for place: Dictionary in top:
		var mine: bool = place["name"] == online.my_name
		mine_shown = mine_shown or mine
		var name := OtterName.say(place["name"])
		_row(place["rank"], tr("나") + " · " + name if mine else name, place["friends"], mine)
	if not mine_shown:
		_row(board["rank"], tr("나") + " · " + me, board["friends"], true)
	if top.is_empty():
		_hint.text = "아직 손잡은 해달이 없어요"
	elif board["rank"] == 0:
		_hint.text = "손을 잡으면 순위에 올라요"
	else:
		_hint.text = ""
	_hint.visible = _hint.text != ""


func _row(rank: int, name: String, friends: int, mine: bool) -> void:
	var ink := MINE if mine else INK
	var place := _label(tr("{rank}위").format({"rank": rank}) if rank > 0 else "–", ink, FONT)
	place.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	place.custom_minimum_size.x = 34.0
	_rows.add_child(place)
	var who := _label(name, ink, FONT)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rows.add_child(who)
	var count := _label(str(friends) if rank > 0 else "", ink, FONT)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rows.add_child(count)


func _label(text: String, ink: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", ink)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("outline_size", 3)
	return label


static func _box(color: Color, radius: float, padding: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(roundi(radius))
	box.set_content_margin_all(padding)
	box.content_margin_left = padding + 4.0
	box.content_margin_right = padding + 4.0
	return box


## A small triangle: pointing down while open, right while folded.
static func _arrow(down: bool) -> ImageTexture:
	var side := 10
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			var a := Vector2(x + 0.5, y + 0.5) / side
			var inside := (
				a.y > 0.2 and a.y < 0.75 and absf(a.x - 0.5) < (0.75 - a.y) * 0.9
				if down
				else a.x > 0.25 and a.x < 0.8 and absf(a.y - 0.5) < (0.8 - a.x) * 0.9
			)
			image.set_pixel(x, y, Color.WHITE if inside else Color(1, 1, 1, 0))
	return ImageTexture.create_from_image(image)
