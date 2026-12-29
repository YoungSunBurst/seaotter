class_name SwimHint
extends Label
## Control hints in the corner, replaced by a note when the coast is reached.

const CONTROLS := "W/S, ↑/↓: 앞뒤로    A/D, ←/→: 회전    Shift: 빨리    드래그: 둘러보기    M: 해류 지도"
const TOUCH_CONTROLS := "화면을 밀어 둘러보기    두 손가락으로 확대"
## Buttons speak for themselves, so the touch hint goes away after a while.
const TOUCH_HINT_TIME := 10.0
const SHORE := "해안에 거의 다 왔어요. 여기서 더 가까이 갈 수는 없어요."
## Keep the shore note up briefly so it does not flicker along a coast.
const SHORE_HOLD := 1.5

@export var otter: SeaOtter

var _shore_left: float = 0.0
var _touch_hint_left: float = TOUCH_HINT_TIME


func _process(delta: float) -> void:
	_shore_left = SHORE_HOLD if otter.at_shore else maxf(_shore_left - delta, 0.0)
	if _shore_left > 0.0:
		text = SHORE
	elif TouchControls.active:
		_touch_hint_left -= delta
		text = TOUCH_CONTROLS if _touch_hint_left > 0.0 else ""
	else:
		text = CONTROLS
	visible = text != ""
