class_name Wardrobe
extends VBoxContainer
## Where the player decides what the otter looks like: sizes on sliders, colours
## to pick from. Every change shows on the otter at once, and is kept at once:
## a phone may close the game at any moment.

## Another page is open now.
signal turned_to(view: OrbitCamera.Dressing)
signal done

# All of these grow with GameMenu.unit.
const WIDTH := 384.0
## With room to spare, sizes and colours stand side by side.
const WIDE := 690.0
const ROW_HEIGHT := 38.0
const ROW_GAP := 6.0
const COLUMN_GAP := 28.0
const LABEL_WIDTH := 84.0
const SWATCH := 30.0
const KNOB := 26.0

const SIZE_NAMES: Dictionary[OtterLook.Size, String] = {
	OtterLook.Size.FUR: "털 길이",
	OtterLook.Size.BODY: "몸통 크기",
	OtterLook.Size.TAIL: "꼬리 크기",
	OtterLook.Size.HEAD: "얼굴 크기",
	OtterLook.Size.EYES: "눈 크기",
	OtterLook.Size.EARS: "귀 크기",
	OtterLook.Size.NOSE: "코 크기",
	OtterLook.Size.WHISKERS: "코수염 길이",
}
const STYLE_NAMES: Dictionary[OtterLook.FurStyle, String] = {
	OtterLook.FurStyle.PLAIN: "기본",
	OtterLook.FurStyle.COMBED: "빗질",
	OtterLook.FurStyle.FLUFFY: "부스스",
	OtterLook.FurStyle.SPIKY: "뾰족",
}
const PART_NAMES: Dictionary[OtterLook.Part, String] = {
	OtterLook.Part.BODY: "몸 털",
	OtterLook.Part.FACE: "얼굴 털",
	OtterLook.Part.PAWS: "손발 털",
	OtterLook.Part.EYES: "눈",
	OtterLook.Part.NOSE: "코",
	OtterLook.Part.WHISKERS: "코수염 색",
}
## To pick from besides the plain colour, which always comes first. Only colours
## that real sea otters have.
const COLORS: Dictionary[OtterLook.Part, Array] = {
	OtterLook.Part.BODY: [
		Color(0.13, 0.095, 0.075), Color(0.19, 0.125, 0.085), Color(0.30, 0.165, 0.095),
		Color(0.34, 0.24, 0.155), Color(0.43, 0.32, 0.21), Color(0.29, 0.25, 0.21),
	],
	OtterLook.Part.FACE: [
		Color(0.83, 0.78, 0.69), Color(0.77, 0.67, 0.51), Color(0.60, 0.50, 0.38),
		Color(0.60, 0.57, 0.52), Color(0.46, 0.36, 0.26), Color(0.35, 0.26, 0.185),
	],
	OtterLook.Part.PAWS: [
		Color(0.06, 0.05, 0.045), Color(0.17, 0.115, 0.08), Color(0.24, 0.165, 0.11),
		Color(0.20, 0.18, 0.16),
	],
	OtterLook.Part.EYES: [Color(0.10, 0.05, 0.025), Color(0.20, 0.105, 0.05)],
	OtterLook.Part.NOSE: [Color(0.10, 0.065, 0.05), Color(0.15, 0.14, 0.14)],
	# White to pale grey and tan, darker in some young ones.
	OtterLook.Part.WHISKERS: [
		Color(0.97, 0.97, 0.95), Color(0.74, 0.74, 0.72), Color(0.82, 0.72, 0.56),
		Color(0.50, 0.42, 0.33), Color(0.22, 0.18, 0.15),
	],
}


class Page:
	var title: String
	var view: OrbitCamera.Dressing
	var sizes: Array[OtterLook.Size]
	var parts: Array[OtterLook.Part]
	## How many hairs, and how they lie.
	var fur: bool
	## Which way the whiskers point.
	var whiskers: bool

	func _init(
		name: String, shows: OrbitCamera.Dressing, with_sizes: Array[OtterLook.Size],
		with_parts: Array[OtterLook.Part], with_fur: bool = false, with_whiskers: bool = false
	) -> void:
		title = name
		view = shows
		sizes = with_sizes
		parts = with_parts
		fur = with_fur
		whiskers = with_whiskers


var _otter: SeaOtter
var _look: OtterLook
var _pages: Array[Page] = [
	Page.new(
		"몸", OrbitCamera.Dressing.WHOLE,
		[OtterLook.Size.BODY, OtterLook.Size.TAIL],
		[OtterLook.Part.BODY, OtterLook.Part.PAWS]
	),
	Page.new("털", OrbitCamera.Dressing.WHOLE, [OtterLook.Size.FUR], [], true),
	Page.new(
		"얼굴", OrbitCamera.Dressing.FACE,
		[OtterLook.Size.HEAD, OtterLook.Size.EARS],
		[OtterLook.Part.FACE]
	),
	Page.new(
		"수염", OrbitCamera.Dressing.FACE,
		[OtterLook.Size.WHISKERS], [OtterLook.Part.WHISKERS], false, true
	),
	Page.new(
		"눈과 코", OrbitCamera.Dressing.FACE,
		[OtterLook.Size.EYES, OtterLook.Size.NOSE],
		[OtterLook.Part.EYES, OtterLook.Part.NOSE]
	),
]
var _open: int = 0
var _wide: bool
## For the sizes and the colours; one and the same unless wide.
var _columns: Array[VBoxContainer] = []


func _init(otter: SeaOtter, wide: bool) -> void:
	_otter = otter
	_wide = wide
	_look = otter.get_look()


func _ready() -> void:
	var unit := GameMenu.unit
	custom_minimum_size.x = (WIDE if _wide else WIDTH) * unit
	add_theme_constant_override("separation", roundi(10.0 * unit))
	var title := Label.new()
	title.text = "내 해달 꾸미기"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", roundi(22.0 * unit))
	add_child(title)

	var tabs := HBoxContainer.new()
	var group := ButtonGroup.new()
	for i in _pages.size():
		var tab := GameMenu.make_button(_pages[i].title, _turn_to.bind(i), true)
		tab.toggle_mode = true
		tab.button_group = group
		tab.button_pressed = i == _open
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(tab)
	add_child(tabs)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", roundi(COLUMN_GAP * unit))
	add_child(columns)
	# The window keeps its size whichever page is open.
	var most_rows := 3 if _wide else 5
	for i in 2 if _wide else 1:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.size_flags_stretch_ratio = 1.0
		column.add_theme_constant_override("separation", roundi(ROW_GAP * unit))
		column.custom_minimum_size = Vector2(
			0.0, (most_rows * (ROW_HEIGHT + ROW_GAP) - ROW_GAP) * unit
		)
		columns.add_child(column)
		_columns.append(column)

	var below := HBoxContainer.new()
	var plain := GameMenu.make_button("처음 모습으로", _back_to_plain, true)
	var ready_button := GameMenu.make_button("다 됐어요", done.emit)
	for button: Button in [plain, ready_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		below.add_child(button)
	add_child(below)
	_turn_to(_open)


func _turn_to(page: int) -> void:
	_open = page
	for column in _columns:
		for row in column.get_children():
			column.remove_child(row)
			row.queue_free()
	for size_ in _pages[page].sizes:
		_add_row(_columns[0], SIZE_NAMES[size_], _slider(size_))
	for part in _pages[page].parts:
		_add_row(_columns[-1], PART_NAMES[part], _swatches(part))
	if _pages[page].whiskers:
		_add_row(_columns[0], "코수염 방향", _value_slider(
			_look.whisker_lift, func(value: float) -> void: _look.whisker_lift = value
		))
	if _pages[page].fur:
		_add_row(_columns[0], "털 숱", _value_slider(
			_look.fur_amount, func(value: float) -> void: _look.fur_amount = value
		))
		_add_row(_columns[-1], "털 결", _styles())
	turned_to.emit(_pages[page].view)


func _back_to_plain() -> void:
	_look = OtterLook.new()
	_otter.wear(_look)
	_look.save_mine()
	_turn_to(_open)


func _add_row(column: VBoxContainer, text: String, what: Control) -> void:
	var unit := GameMenu.unit
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = ROW_HEIGHT * unit
	row.add_theme_constant_override("separation", roundi(10.0 * unit))
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = LABEL_WIDTH * unit
	label.add_theme_font_size_override("font_size", roundi(16.0 * unit))
	row.add_child(label)
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(what)
	column.add_child(row)


func _slider(of: OtterLook.Size) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = -1.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = _look.sizes[of]
	slider.focus_mode = Control.FOCUS_NONE
	slider.scrollable = false
	slider.size_flags_vertical = Control.SIZE_FILL  # easy to hit with a finger
	style_slider(slider)
	slider.value_changed.connect(func(value: float) -> void:
		_look.sizes[of] = value
		_otter.wear(_look)
	)
	slider.drag_ended.connect(func(_changed: bool) -> void: _look.save_mine())
	return slider


## -1..1, 0 in the middle being the plain otter.
func _value_slider(now: float, change: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = -1.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = now
	slider.focus_mode = Control.FOCUS_NONE
	slider.scrollable = false
	slider.size_flags_vertical = Control.SIZE_FILL
	style_slider(slider)
	slider.value_changed.connect(func(value: float) -> void:
		change.call(value)
		_otter.wear(_look)
	)
	slider.drag_ended.connect(func(_changed: bool) -> void: _look.save_mine())
	return slider


## One button for each way the fur can lie, two by two so that the words fit;
## the one in use is lit.
func _styles() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", roundi(4.0 * GameMenu.unit))
	grid.add_theme_constant_override("v_separation", roundi(4.0 * GameMenu.unit))
	var group := ButtonGroup.new()
	for style: OtterLook.FurStyle in STYLE_NAMES:
		var button := GameMenu.make_button(STYLE_NAMES[style], func() -> void:
			_look.fur_style = style
			_otter.wear(_look)
			_look.save_mine()
		, true)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = style == _look.fur_style
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.x = 1.0
		button.clip_text = true
		button.add_theme_font_size_override("font_size", roundi(14.0 * GameMenu.unit))
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var box := button.get_theme_stylebox(state if state != "hover_pressed" else "pressed").duplicate() as StyleBoxFlat
			box.set_content_margin_all(4.0 * GameMenu.unit)
			button.add_theme_stylebox_override(state, box)
		grid.add_child(button)
	return grid


func _swatches(part: OtterLook.Part) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(4.0 * GameMenu.unit))
	var group := ButtonGroup.new()
	for color: Color in [OtterLook.PLAIN[part]] + COLORS[part]:
		var swatch := Button.new()
		swatch.toggle_mode = true
		swatch.button_group = group
		swatch.button_pressed = color.is_equal_approx(_look.colors[part])
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.custom_minimum_size = Vector2(SWATCH, SWATCH) * GameMenu.unit
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for style in ["normal", "hover"]:
			swatch.add_theme_stylebox_override(style, _dot(color, false))
		for style in ["pressed", "hover_pressed"]:
			swatch.add_theme_stylebox_override(style, _dot(color, true))
		swatch.pressed.connect(Sounds.click)
		swatch.pressed.connect(func() -> void:
			_look.colors[part] = color
			_otter.wear(_look)
			_look.save_mine()
		)
		row.add_child(swatch)
	return row


func _dot(color: Color, chosen: bool) -> StyleBoxFlat:
	var dot := StyleBoxFlat.new()
	dot.bg_color = color
	dot.set_corner_radius_all(roundi(SWATCH * 0.5 * GameMenu.unit))
	dot.set_border_width_all(roundi((3.0 if chosen else 1.0) * GameMenu.unit))
	dot.border_color = Color.WHITE if chosen else Color(1.0, 1.0, 1.0, 0.35)
	return dot


## A round knob for fingers on a thin bar, lit up to the knob.
static func style_slider(slider: HSlider) -> void:
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		slider.add_theme_icon_override(icon, _knob())
	slider.add_theme_stylebox_override("slider", _bar(Color(0.35, 0.47, 0.58, 0.7)))
	for area in ["grabber_area", "grabber_area_highlight"]:
		slider.add_theme_stylebox_override(area, _bar(Color(0.45, 0.78, 0.95, 0.9)))


static func _bar(color: Color) -> StyleBoxFlat:
	var bar := StyleBoxFlat.new()
	bar.bg_color = color
	var half := 3.0 * GameMenu.unit
	bar.set_corner_radius_all(roundi(half))
	bar.content_margin_top = half
	bar.content_margin_bottom = half
	return bar


## Round and large enough for a finger.
static func _knob() -> Texture2D:
	var fill := Gradient.new()
	fill.offsets = PackedFloat32Array([0.0, 0.86, 1.0])
	fill.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1.0, 1.0, 1.0, 0.0)])
	var knob := GradientTexture2D.new()
	knob.gradient = fill
	knob.fill = GradientTexture2D.FILL_RADIAL
	knob.fill_from = Vector2(0.5, 0.5)
	knob.fill_to = Vector2(1.0, 0.5)
	knob.width = roundi(KNOB * GameMenu.unit)
	knob.height = knob.width
	return knob
