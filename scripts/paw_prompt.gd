class_name PawPrompt
extends Label
## Tells the player when paws can be held or let go.

@export var pod: OtterPod


func _process(_delta: float) -> void:
	text = pod.get_hint(not TouchControls.active)
	visible = text != ""
