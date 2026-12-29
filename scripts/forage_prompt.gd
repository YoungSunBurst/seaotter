class_name ForagePrompt
extends Label
## Tells the player how to dive for clams and what the otter is up to.

const TEXTS: Dictionary[Foraging.Stage, String] = {
	Foraging.Stage.IDLE: "F: 잠수해서 조개 잡기",
	Foraging.Stage.DIVING: "잠수!",
	Foraging.Stage.SEARCHING: "바닷속에서 조개를 찾고 있어요…",
	Foraging.Stage.SURFACING: "작은 조개를 찾았어요!",
	Foraging.Stage.POUNDING: "톡! 톡! 톡!",
	Foraging.Stage.OPENING: "조개가 열렸어요",
	Foraging.Stage.EATING: "한입에 꿀꺽!",
	Foraging.Stage.TIDYING: "잘 먹었습니다",
	Foraging.Stage.CRYING: "조개를 못 찾았어요… ㅠㅠ",
}
## What differs when the clam is a big one.
const BIG_TEXTS: Dictionary[Foraging.Stage, String] = {
	Foraging.Stage.SURFACING: "커다란 조개를 찾았어요!",
	Foraging.Stage.POUNDING: "쿵! 쿵! 쿵!",
	Foraging.Stage.OPENING: "큰 조개가 열렸어요",
	Foraging.Stage.EATING: "냠냠…",
}

@export var otter: SeaOtter


func _process(_delta: float) -> void:
	var foraging := otter.foraging
	if foraging == null or (not foraging.is_busy() and (TouchControls.active or otter.is_in_kelp())):
		text = ""
	elif foraging.empty_handed and foraging.stage == Foraging.Stage.SURFACING:
		text = "어라…? 빈손이에요"
	elif foraging.big and BIG_TEXTS.has(foraging.stage):
		text = BIG_TEXTS[foraging.stage]
	else:
		text = TEXTS[foraging.stage]
	visible = text != ""
