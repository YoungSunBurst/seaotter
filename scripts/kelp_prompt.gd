class_name KelpPrompt
extends Label
## Tells the player how to wrap up in kelp, and how to get out of it again.

const TEXTS: Dictionary[KelpWrap.Stage, String] = {
	KelpWrap.Stage.IDLE: "R: 미역 감고 쉬기",
	KelpWrap.Stage.DIVING: "미역을 찾으러 잠수!",
	KelpWrap.Stage.BELOW: "미역을 찾고 있어요…",
	KelpWrap.Stage.SURFACING: "미역을 가져왔어요",
	KelpWrap.Stage.WRAPPING: "데굴데굴… 미역을 감고 있어요",
	KelpWrap.Stage.WRAPPED: "미역을 감고 쉬는 중이에요. 물살에 떠밀리지 않아요",
	KelpWrap.Stage.UNWRAPPING: "미역을 풀고 있어요",
}
const UNWIND_KEYS := "R 또는 이동: 미역 풀기"

@export var otter: SeaOtter


func _process(_delta: float) -> void:
	var kelp := otter.kelp
	if kelp == null or otter.is_foraging():
		text = ""
	elif kelp.stage == KelpWrap.Stage.IDLE:
		text = tr(TEXTS[kelp.stage]) if not TouchControls.active and kelp.can_start() else ""
	elif kelp.stage == KelpWrap.Stage.WRAPPED and not TouchControls.active:
		text = tr(TEXTS[kelp.stage]) + "    " + tr(UNWIND_KEYS)
	else:
		text = tr(TEXTS[kelp.stage])
	visible = text != ""
