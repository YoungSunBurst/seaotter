class_name ForageEffects
extends Node3D
## Water drops, bubbles and shell chips thrown up while foraging.

## Diving in and coming out are silent for now, at the player's wish; the
## sound is kept. Small things dropped in still plop.
const BODY_SPLASH_HEARD := false

var ocean: Ocean
## Air rising from an otter below.
var bubbling: bool = false:
	set(value):
		bubbling = value
		_bubbles.emitting = value
		if value:
			_gurgle.play(randf() * _gurgle.stream.get_length())
		else:
			_gurgle.stop()

var _drops: CPUParticles3D
var _bubbles: CPUParticles3D
var _chips: CPUParticles3D
var _gurgle: AudioStreamPlayer3D


func _init() -> void:
	_gurgle = AudioStreamPlayer3D.new()
	_gurgle.bus = Sounds.BUSES[Sounds.Kind.EFFECTS]
	_gurgle.stream = preload("res://assets/sounds/bubbles.wav")
	_gurgle.volume_db = -6.0
	_gurgle.unit_size = Sounds.NEAR
	_gurgle.max_distance = Sounds.FAR
	add_child(_gurgle)
	var water := _material(Color(0.88, 0.95, 1.0, 0.8), 0.1)
	_drops = _particles(0.009, water, 0.9)
	_drops.one_shot = true
	_drops.explosiveness = 0.85
	_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_drops.emission_sphere_radius = 0.16
	_drops.direction = Vector3.UP
	_drops.spread = 50.0
	_drops.gravity = Vector3.DOWN * 9.8
	_drops.scale_amount_min = 0.4
	_drops.scale_amount_max = 1.5

	_bubbles = _particles(0.02, _material(Color(0.9, 0.97, 1.0, 0.55), 0.05), 1.1)
	_bubbles.amount = 26
	_bubbles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_bubbles.emission_sphere_radius = 0.2
	_bubbles.direction = Vector3.UP
	_bubbles.spread = 20.0
	_bubbles.initial_velocity_min = 0.03
	_bubbles.initial_velocity_max = 0.1
	_bubbles.gravity = Vector3.ZERO
	_bubbles.scale_amount_min = 0.3
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.2))
	grow.add_point(Vector2(0.85, 1.0))
	grow.add_point(Vector2(1.0, 0.0))
	_bubbles.scale_amount_curve = grow

	_chips = _particles(0.0045, _material(Color(0.90, 0.82, 0.70), 0.6), 0.6)
	_chips.one_shot = true
	_chips.explosiveness = 1.0
	_chips.direction = Vector3.UP
	_chips.spread = 65.0
	_chips.initial_velocity_min = 0.4
	_chips.initial_velocity_max = 1.1
	_chips.gravity = Vector3.DOWN * 6.0
	_chips.scale_amount_min = 0.4


## Something breaks the surface near a world point. strength 0..1.
func splash(at: Vector3, strength: float) -> void:
	if ocean:
		at.y = ocean.get_height(at.x, at.z)
		for i in ceili(strength * 5.0):
			var angle := TAU * i / 5.0
			ocean.add_foam(at + Vector3(sin(angle), 0.0, cos(angle)) * 0.22 * strength, strength)
	# A body going in or out, or something small dropped.
	if strength <= 0.7:
		Sounds.play_at(self, at, &"plop", lerpf(0.5, 1.0, strength))
	elif BODY_SPLASH_HEARD:
		Sounds.play_at(self, at, &"splash", lerpf(0.5, 1.0, strength))
	_drops.global_position = at
	_drops.amount = ceili(90.0 * strength)
	_drops.initial_velocity_min = 0.6 + 0.6 * strength
	_drops.initial_velocity_max = 1.2 + 1.9 * strength
	_drops.restart()


## Bits of shell fly off at a world point.
func chip(at: Vector3, count: int) -> void:
	_chips.global_position = at
	_chips.amount = count
	_chips.restart()


func _particles(radius: float, material: Material, lifetime: float) -> CPUParticles3D:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 8
	ball.rings = 4
	ball.material = material
	var particles := CPUParticles3D.new()
	particles.mesh = ball
	particles.lifetime = lifetime
	particles.emitting = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	return particles


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
