class_name GameMenu
extends Control
## The questions at the start: whether to swim alone or together with everyone
## else who is playing and, the first time only, before that what the player's
## otter looks like and where on Earth to begin. Those two are kept, and only
## starting all over in the settings asks them again. Announcements from the
## server come before any of this. Works with fingers and mouse.
##
## Labels and buttons translate plain texts by themselves; whatever is put
## together here goes through tr() first.

const WIDTH := 330.0
## For announcements and the many choices of how things are drawn.
const WIDE := 460.0
const CHOICE_LABEL := 140.0
## Share of the screen's height that announcements may take before they scroll.
const NOTICES_HEIGHT := 0.56
## A tap meant for what was there before must not count as having read them.
const NOTICES_HOLD := 0.6
## Everything here is laid out for a screen this high, like a phone's, and is
## drawn larger on higher ones.
const PLAIN_HEIGHT := 540.0
## From this much larger on there is room to put the windows in the middle.
const ROOMY := 1.15

## Seconds between two notes of where the otter is; also done when the game is
## left, but not every way of ending it tells the game.
const KEEP_PLACE_EVERY := 5.0
const TROUBLE := Color(1.0, 0.78, 0.6)

## Room for the names before the volume sliders.
const VOLUME_LABEL := 110.0

enum Settings { CLOSED, ALL, LANGUAGE, QUALITY, SOUND, RESET }

## True while the window is up; the other controls make room for it.
static var is_open: bool = false
## How much larger than on a phone everything in the windows is.
static var unit: float = 1.0

@export var online: Online
@export var camera: OrbitCamera
@export var quality: Quality
## Shown once the game has really started.
@export var hidden_at_start: Array[Control] = []

## Nothing has been chosen yet.
var _starting: bool = true
var _joining: bool = false
## Choosing what the otter looks like, and whether that was never done before.
var _dressing: bool = false
var _first_time: bool = false
## Choosing where to begin.
var _placing: bool = false
## The player has a place by now, so it is worth keeping.
var _place_known: bool = false
var _keep_place_in: float = KEEP_PLACE_EVERY
var _settings: Settings = Settings.CLOSED
var _place: Label
var _map: StartMap
var _top: HBoxContainer
var _top_button: Button
var _settings_button: Button
var _window: PanelContainer
var _rows: VBoxContainer
## What the window shows now. It is only rebuilt when that changes: a button
## replaced while it is being pressed would lose the press.
var _shown: String = ""
var _company: Label
## Opened only to read the announcements.
var _reading: bool = false
var _news_button: Button
var _news: VBoxContainer
var _news_scroll: ScrollContainer
## Under the button for playing together.
var _together_hint: Label
## The size of the screen that everything was last fitted to.
var _fitted := Vector2.ZERO


func _ready() -> void:
	Language.load_mine()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top = HBoxContainer.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top)
	_top_button = make_button("", _on_top_button)
	_top.add_child(_top_button)
	_news_button = make_button("새 공지", _read_notices)
	_top.add_child(_news_button)
	_settings_button = make_button("설정", _open_settings, true)
	_top.add_child(_settings_button)
	_window = PanelContainer.new()
	add_child(_window)
	_rows = VBoxContainer.new()
	_window.add_child(_rows)
	_fit()
	online.changed.connect(_on_online_changed)
	online.notices.changed.connect(_refresh)
	var look := OtterLook.load_mine()
	_first_time = look == null
	online.player.wear(look if look else OtterLook.new())
	if _first_time:
		online.player.get_look().save_mine()  # asked once, whatever becomes of it


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE
	]:
		_keep_place()


## Where the buttons at the top are, for others to keep clear of them.
func get_top_rect() -> Rect2:
	return _top.get_global_rect()


## Put the windows in the middle of the screen; there is room for that.
func is_roomy() -> bool:
	return unit >= ROOMY and size.x >= (Wardrobe.WIDE + 60.0) * unit


## Size everything for the screen.
func _fit() -> void:
	unit = maxf(size.y / PLAIN_HEIGHT, 1.0)
	_fitted = size
	_window.add_theme_stylebox_override("panel", make_box(Color(0.03, 0.08, 0.14, 0.90), 16.0))
	_rows.add_theme_constant_override("separation", roundi(10.0 * unit))
	for button: Button in [_top_button, _news_button, _settings_button]:
		_style_button(button, button == _settings_button)
	_rebuild()


func _process(delta: float) -> void:
	_keep_place_in -= delta
	if _keep_place_in <= 0.0:
		_keep_place()
	if size != _fitted:
		_fit()
	var safe := Device.safe_margins(get_viewport())
	_top.reset_size()
	_top.position = Vector2((size.x - _top.size.x) * 0.5, safe.y + 12.0)
	# Not while its paws are busy or it is out of sight.
	_settings_button.disabled = online.player.is_foraging() or online.player.holding_paws
	if _shown == "placing":
		# As large as the screen allows, with room for the lines around it.
		var width := minf(size.x * 0.74, (size.y - 210.0 * unit) / StartMap.get_aspect())
		_map.custom_minimum_size = Vector2(width, width * StartMap.get_aspect())
	elif _shown.begins_with("notices"):
		_news_scroll.custom_minimum_size.y = minf(
			_news.get_combined_minimum_size().y, size.y * NOTICES_HEIGHT
		)
	_window.reset_size()
	_window.position = (size - _window.size) * 0.5
	if _shown == "placing":
		var place := online.player.get_lat_lon()
		_place.text = "%s · %s" % [
			tr(WorldGeo.ocean_name(place.x, place.y)), WorldGeo.format_lat_lon(place.x, place.y)
		]
	elif _dressing and is_roomy():
		_window.position.y = size.y - safe.w - 14.0 * unit - _window.size.y
		camera.covered = Vector2(0.0, 1.0 - _window.position.y / size.y)
	elif _dressing:
		_window.position.x = size.x - safe.z - 12.0 - _window.size.x
		camera.covered = Vector2(1.0 - _window.position.x / size.x, 0.0)
	elif _starting and not is_roomy() and not _shown.begins_with("notices"):
		# Beside the otter, not on top of it.
		_window.position.x += minf(size.x * 0.24, _window.position.x - safe.z - 12.0)


## Keys are not for the otter while the window is up. Escape steps back out of
## what is open, and where there is nothing to step back from it opens the
## settings; it never ends the game (in a browser that would leave it stopped).
func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if not is_open:
		if event.is_action_pressed("ui_cancel"):
			_open_settings()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if _dressing:
			_on_dressed()
		elif _settings == Settings.ALL:
			_close_settings()
		elif _settings != Settings.CLOSED:
			_turn_to(Settings.ALL)
		elif _shown.begins_with("notices") and not _starting:
			_set_open(false)  # still unread
		elif _placing or online.status == Online.Status.OFF:
			_open_settings()  # over the choice, which comes back after
		elif _joining:
			_cancel()
		else:
			_set_open(false)
	get_viewport().set_input_as_handled()


## Put the questions at the start, those that were not answered before.
func ask() -> void:
	var place := MyPlace.load_mine()
	if place:
		online.player.resume_at(place)
		camera.snap_behind()
		_place_known = true
	if _first_time:
		dress()
	elif place:
		_on_place_chosen()
	else:
		choose_place()


func _keep_place() -> void:
	_keep_place_in = KEEP_PLACE_EVERY
	if _place_known:
		MyPlace.new(online.player.get_lat_lon(), online.player.get_heading()).save_mine()


func _open_settings() -> void:
	_settings = Settings.ALL
	_set_open(true)


func _close_settings() -> void:
	_settings = Settings.CLOSED
	# Back to swimming, or to the choice that is still to be made.
	_set_open(_starting or online.message != "")


func _turn_to(page: Settings) -> void:
	_settings = page
	_refresh()


func _speak(code: String) -> void:
	Language.choose(code)
	_rebuild()


func _draw_as(levels: Dictionary[Quality.Option, int]) -> void:
	quality.choose(levels)
	_rebuild()


## A new otter in a new place, with a new name.
func _reset() -> void:
	_settings = Settings.CLOSED
	_starting = true
	_place_known = false
	MyPlace.forget()
	var plain := OtterLook.new()
	plain.save_mine()
	online.player.wear(plain)
	online.leave()
	OtterName.new_key()
	dress()


func choose_place() -> void:
	_placing = true
	_set_open(true)


func _on_place_chosen() -> void:
	_placing = false
	_place_known = true
	_keep_place()
	# Without a server there is only swimming alone.
	if online.is_available():
		_set_open(true)
	else:
		play_alone()


func _begin_at(lat_lon: Vector2) -> void:
	online.player.start_at(lat_lon)
	camera.snap_behind()


## Let the player change what the otter looks like.
func dress() -> void:
	_dressing = true
	_set_open(true)


func _on_dressed() -> void:
	online.player.get_look().save_mine()
	online.send_look()
	_first_time = false
	_stop_dressing()
	# On with the start, or with what happened meanwhile.
	if _starting and not _place_known:
		choose_place()
	else:
		_set_open(_starting or online.message != "")


func _stop_dressing() -> void:
	_dressing = false
	_show_dressing(OrbitCamera.Dressing.NO)


func _show_dressing(view: OrbitCamera.Dressing) -> void:
	camera.dressing = view
	online.player.show_face = view == OrbitCamera.Dressing.FACE


func play_alone() -> void:
	_stop_dressing()
	_placing = false
	_joining = false
	_starting = false
	online.leave()
	_set_open(false)


func play_together() -> void:
	_stop_dressing()
	_placing = false
	_joining = true
	_set_open(true)
	online.join()


func _cancel() -> void:
	_joining = false
	online.leave()


func _on_top_button() -> void:
	if online.status == Online.Status.OFF:
		play_together()
	else:
		_set_open(true)


func _on_online_changed() -> void:
	if online.status == Online.Status.TOGETHER and _joining:
		_joining = false
		_starting = false
		is_open = false
	elif online.status == Online.Status.OFF and online.message != "":
		_joining = false
		is_open = true  # it did not work out, so the player has to choose again
	_refresh()


func _set_open(open: bool) -> void:
	is_open = open
	_reading = _reading and open
	_refresh()


func _refresh() -> void:
	for control in hidden_at_start:
		control.visible = not (_starting and is_open)
	_top_button.text = _summary()
	_top_button.visible = online.is_available()
	_news_button.visible = not online.notices.unread.is_empty()
	_top.visible = not is_open
	_window.visible = is_open
	var wanted := _page() if is_open else ""
	if wanted != _shown:
		_shown = wanted
		_build()
	if _shown == "together":
		_company.text = _describe_company()
	online.notices.waiting = _shown.begins_with("choice")
	if online.notices.waiting:
		_show_together_hint()


## The same page again, after what it shows has changed.
func _rebuild() -> void:
	_shown = ""
	_refresh()


func _page() -> String:
	if _dressing:
		return "dressing"
	if _joining:
		return "joining"
	if _settings != Settings.CLOSED:
		return "settings %d" % _settings
	if not online.notices.unread.is_empty():
		return "notices %d" % online.notices.unread[0].id
	if _placing:
		return "placing"
	if online.status == Online.Status.OFF:
		return "choice " + online.message
	return "together"


func _build() -> void:
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	var wide := _shown.begins_with("notices") or _settings == Settings.QUALITY
	_rows.custom_minimum_size.x = (WIDE if wide else WIDTH) * unit
	if _shown == "":
		return
	if _dressing:
		var wardrobe := Wardrobe.new(online.player, is_roomy())
		wardrobe.turned_to.connect(_show_dressing)
		wardrobe.done.connect(_on_dressed)
		_rows.add_child(wardrobe)
	elif _settings != Settings.CLOSED:
		_build_settings()
	elif _shown.begins_with("notices"):
		_build_notices()
	elif _shown == "placing":
		_build_place()
	elif _joining:
		_text("바다를 찾고 있어요…", 18)
		_rows.add_child(make_button("그만두기", _cancel, true))
	elif online.status == Online.Status.OFF:
		_build_choice()
	else:
		_build_together_page()


func _summary() -> String:
	match online.status:
		Online.Status.OFF:
			return "함께 하기"
		Online.Status.CONNECTING:
			return "연결하는 중…"
		Online.Status.RECONNECTING:
			return "다시 연결하는 중…"
	var count := online.player_count()
	return tr("함께 %d명") % count if count > 1 else "바다에 혼자 있어요"


func _build_place() -> void:
	_text("어디서 시작할까요?", 22)
	_map = StartMap.new(online.player)
	_rows.add_child(_map)
	var hint := _text("지도를 눌러 고르세요. 육지를 누르면 가까운 바닷가로 가요", 14)
	_map.picked.connect(func(lat_lon: Vector2, from_land: bool) -> void:
		_begin_at(lat_lon)
		hint.text = "육지라서 가장 가까운 바닷가로 옮겼어요" if from_land else "여기서 시작해요"
	)
	_place = _text("", 15)
	_place.add_theme_color_override("font_color", Color(1.0, 0.85, 0.65))
	var below := HBoxContainer.new()
	var anywhere := make_button("아무 데나", func() -> void:
		_begin_at(online.player.pick_random_place())
	, true)
	for button: Button in [anywhere, make_button("여기서 시작하기", _on_place_chosen)]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		below.add_child(button)
	_rows.add_child(below)


func _read_notices() -> void:
	_reading = true
	_set_open(true)


## Everything that the player has not read yet, newest first.
func _build_notices() -> void:
	var notices := online.notices.unread
	Sounds.play(&"chime", 0.8)
	_text("공지사항" if notices.size() == 1 else tr("새 공지 %d개") % notices.size(), 22)
	_news_scroll = ScrollContainer.new()
	_news_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows.add_child(_news_scroll)
	_news = VBoxContainer.new()
	_news.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_news.add_theme_constant_override("separation", roundi(10.0 * unit))
	_news_scroll.add_child(_news)
	for notice in notices:
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS  # dragging it scrolls
		card.add_theme_stylebox_override("panel", make_box(Color(0.10, 0.20, 0.30, 0.60), 9.0))
		var lines := VBoxContainer.new()
		lines.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_child(lines)
		_text(notice.title, 17, lines)
		var date := _text(notice.date(), 13, lines)
		date.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.6))
		if notice.text != "":
			_text(notice.text, 15, lines)
		for label: Label in lines.get_children():
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_news.add_child(card)
	var done := make_button("확인했어요", _on_notices_read)
	done.disabled = true
	get_tree().create_timer(NOTICES_HOLD).timeout.connect(done.set.bind("disabled", false))
	_rows.add_child(done)


func _on_notices_read() -> void:
	var only_reading := _reading
	online.notices.confirm()
	if only_reading:
		_set_open(false)


func _show_together_hint() -> void:
	var away := online.notices.server == Notices.Server.DOWN and online.message == ""
	_set_line(
		_together_hint,
		"지금은 서버 점검 중이에요" if away else "지금 있는 곳에서 다른 사람들과 같은 바다를 헤엄쳐요"
	)
	if away:
		_together_hint.add_theme_color_override("font_color", TROUBLE)
	else:
		_together_hint.remove_theme_color_override("font_color")


func _build_choice() -> void:
	_text("어떻게 헤엄칠까요?", 22)
	if online.message != "":
		_text(online.message, 15).add_theme_color_override("font_color", TROUBLE)
	_big_button("혼자 하기", "야생 해달들과 조용히 떠다녀요", play_alone)
	_together_hint = _big_button("함께 하기", "", play_together)
	_rows.add_child(make_button("설정", _open_settings, true))


## A button for one way to play, a line about it written inside under the
## name. Returns that line.
func _big_button(title: String, about: String, action: Callable) -> Label:
	var stack := MarginContainer.new()  # the button behind, the words on top
	_rows.add_child(stack)
	var button := make_button("", action)
	stack.add_child(button)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, roundi(14.0 * unit))
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, roundi(10.0 * unit))
	stack.add_child(margin)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", roundi(4.0 * unit))
	margin.add_child(words)
	_text(title, 18, words)
	var line := _text("", 14, words)
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	line.clip_text = true
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_set_line(line, about)
	return line


## Put the words on one line, made smaller if they would not fit.
func _set_line(line: Label, words: String) -> void:
	line.text = words
	var room := _rows.custom_minimum_size.x - 28.0 * unit
	var font := line.get_theme_font("font")
	var font_size := roundi(14.0 * unit)
	while font_size > roundi(11.0 * unit):
		var wide := font.get_string_size(line.atr(words), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if wide <= room:
			break
		font_size -= 1
	line.add_theme_font_size_override("font_size", font_size)


func _build_settings() -> void:
	match _settings:
		Settings.ALL:
			_text("설정", 22)
			_text("해달의 모습과 위치는 저절로 저장돼요", 14)
			_rows.add_child(make_button("언어", _turn_to.bind(Settings.LANGUAGE)))
			_rows.add_child(make_button("성능", _turn_to.bind(Settings.QUALITY)))
			_rows.add_child(make_button("소리", _turn_to.bind(Settings.SOUND)))
			_rows.add_child(make_button("초기화", _turn_to.bind(Settings.RESET)))
			_rows.add_child(make_button("닫기", _close_settings, true))
			_rows.add_child(_make_weather_credit())
		Settings.LANGUAGE:
			_text("언어", 22)
			for code in Language.NAMES:
				var mine := code == Language.current()
				_rows.add_child(make_button(Language.NAMES[code], _speak.bind(code), not mine))
			_rows.add_child(make_button("뒤로", _turn_to.bind(Settings.ALL), true))
		Settings.QUALITY:
			_build_quality()
		Settings.SOUND:
			_text("소리", 22)
			for kind: Sounds.Kind in Sounds.Kind.values():
				_rows.add_child(_make_volume(kind))
			_rows.add_child(make_button("뒤로", _turn_to.bind(Settings.ALL), true))
		Settings.RESET:
			_text("정말 초기화할까요?", 22)
			_text("지금의 해달 모습과 위치, 이름이 지워져요.\n처음부터 다시 고르고, 새 이름을 받아요.", 15)
			# Not where the button that led here was.
			_rows.add_child(make_button("그대로 두기", _turn_to.bind(Settings.ALL)))
			_rows.add_child(make_button("초기화하기", _reset, true))


## Everything at once on top, each thing by itself below.
func _build_quality() -> void:
	_text("성능", 22)
	var names: Array[String] = ["추천", "가볍게", "곱게"]
	var wanted: Array[Dictionary] = [
		Quality.recommended(), Quality.all_at(0), Quality.all_at(2)
	]
	_add_choice("", names, wanted)
	for option: Quality.Option in Quality.Option.values():
		names.assign(Quality.LEVELS[option])
		wanted.clear()
		for level in names.size():
			var levels: Dictionary[Quality.Option, int] = {option: level}
			wanted.append(levels)
		_add_choice(Quality.NAMES[option], names, wanted)
	_rows.add_child(make_button("뒤로", _turn_to.bind(Settings.ALL), true))


## A row of buttons, one for each way to draw things; what is in use stands out.
func _add_choice(text: String, names: Array[String], wanted: Array[Dictionary]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(5.0 * unit))
	if text != "":
		var label := _text(text, 15, row)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.custom_minimum_size.x = CHOICE_LABEL * unit
	for i in names.size():
		var levels: Dictionary[Quality.Option, int] = wanted[i]
		var button := make_button(names[i], _draw_as.bind(levels), not quality.is_set_to(levels))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.x = 1.0  # all alike, however long the words
		button.clip_text = true
		if text != "":
			button.add_theme_font_size_override("font_size", roundi(14.0 * unit))
			for state in ["normal", "hover", "pressed"]:
				var box := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
				box.set_content_margin_all(5.0 * unit)
				button.add_theme_stylebox_override(state, box)
		row.add_child(button)
	_rows.add_child(row)


func _build_together_page() -> void:
	_company = _text("", 18)
	_rows.add_child(make_button("계속 헤엄치기", _set_open.bind(false)))
	_rows.add_child(make_button("혼자 하기로 바꾸기", play_alone, true))


func _describe_company() -> String:
	if online.status == Online.Status.RECONNECTING:
		if online.notices.server == Notices.Server.DOWN:
			return "지금은 서버 점검 중이에요.\n다시 열리면 저절로 이어져요."
		return "다시 연결하는 중…"
	var count := online.player_count()
	return tr("지금 %d명이 함께 있어요") % count if count > 1 else "지금은 바다에 혼자 있어요"


func _text(text: String, font_size: int, into: Container = _rows) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", roundi(font_size * unit))
	into.add_child(label)
	return label


## How loud one kind of sound is; at each change something of that kind is
## heard, so the player knows how loud it now is. The background goes on by
## itself.
func _make_volume(kind: Sounds.Kind) -> HBoxContainer:
	var names: Dictionary[Sounds.Kind, String] = {
		Sounds.Kind.ALL: "전체", Sounds.Kind.EFFECTS: "효과음", Sounds.Kind.BACKGROUND: "배경 소리",
	}
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12.0 * unit))
	var label := _text(names[kind], 17, row)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = VOLUME_LABEL * unit
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.1
	slider.value = Sounds.volumes[kind]
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.y = 36.0 * unit
	Wardrobe.style_slider(slider)
	slider.value_changed.connect(func(value: float) -> void:
		Sounds.set_volume(kind, value)
		match kind:
			Sounds.Kind.ALL:
				Sounds.click()
			Sounds.Kind.EFFECTS:
				Sounds.play(&"plop", 0.8, Sounds.Kind.EFFECTS)
	)
	row.add_child(slider)
	return row


## Open-Meteo asks for this wherever its weather is used.
func _make_weather_credit() -> LinkButton:
	var link := LinkButton.new()
	link.text = "날씨 정보: Open-Meteo.com"
	link.uri = "https://open-meteo.com/"
	link.focus_mode = Control.FOCUS_NONE
	link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	link.add_theme_font_size_override("font_size", roundi(12.0 * unit))
	link.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.6))
	return link


static func make_button(text: String, action: Callable, quiet: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE  # arrow keys and space are for swimming
	button.pressed.connect(Sounds.click)
	button.pressed.connect(action)
	_style_button(button, quiet)
	return button


static func _style_button(button: Button, quiet: bool) -> void:
	button.add_theme_font_size_override("font_size", roundi(17.0 * unit))
	var fill := Color(0.10, 0.20, 0.30, 0.60) if quiet else Color(0.14, 0.36, 0.52, 0.90)
	button.add_theme_stylebox_override("normal", make_box(fill, 9.0))
	button.add_theme_stylebox_override("disabled", make_box(Color(fill, fill.a * 0.5), 9.0))
	button.add_theme_stylebox_override("hover", make_box(fill.lightened(0.10), 9.0))
	button.add_theme_stylebox_override("pressed", make_box(fill.lightened(0.25), 9.0))


static func make_box(color: Color, padding: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(roundi(10.0 * unit))
	box.set_content_margin_all(padding * unit)
	box.content_margin_left = (padding + 6.0) * unit
	box.content_margin_right = (padding + 6.0) * unit
	return box
