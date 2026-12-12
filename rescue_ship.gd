extends Sprite2D
## The alien's ship returns, tractor-beams the astronaut aboard, hops for joy and
## flies off with him. Call rescue(astronaut_node); it returns the total duration (s).
## Attach to a Sprite2D child of "Background" named "RescueShip".
## Set Texture = alien_ship.png (empty dome) and
## texture_with_astronaut = ufo_with_astronaut.png in the Inspector.

@export var texture_with_astronaut: Texture2D
@export var view_half_width: float = 512.0
@export var margin: float = 140.0
@export var hover_height: float = 90.0     # how far above the astronaut it hovers
@export var approach_time: float = 1.3
@export var lift_time: float = 1.1
@export var exit_time: float = 1.5
@export var hop_height: float = 16.0
@export var bob_amount: float = 4.0

var anchor: Vector2 = Vector2.ZERO   # logical position (bob and hop are added on top)
var hop: float = 0.0

var _tex_empty: Texture2D = null
var _target: Node2D = null
var _astro_scale: Vector2 = Vector2.ONE
var _astro_rot: float = 0.0
var _start: Vector2 = Vector2.ZERO
var _dir: float = 1.0
var _t: float = 0.0
var _beaming: bool = false
var _beam: Polygon2D = null
var _tween: Tween = null
var _lift_tween: Tween = null


func _ready() -> void:
	_tex_empty = texture
	visible = false
	set_process(false)
	_beam = Polygon2D.new()
	_beam.color = Color(1.0, 0.95, 0.55, 0.35)
	_beam.show_behind_parent = true
	_beam.visible = false
	add_child(_beam)


func rescue(target: Node2D) -> float:
	if not target:
		return 0.0
	stop()
	_target = target
	_astro_scale = target.scale
	_astro_rot = target.rotation
	texture = _tex_empty
	# arrive from the side farthest from the astronaut
	_dir = 1.0 if target.global_position.x > 0.0 else -1.0
	_start = Vector2(-(view_half_width + margin) * _dir, target.global_position.y - hover_height)
	anchor = _start
	hop = 0.0
	rotation = 0.0
	_t = 0.0
	visible = true
	Sfx.play("ufo")
	set_process(true)

	_tween = create_tween()
	_tween.tween_method(_approach, 0.0, 1.0, approach_time)          # 1. fly in, tracking him
	_tween.tween_callback(_start_beam)                                # 2. tractor beam
	_tween.tween_interval(lift_time)
	_tween.tween_callback(_finish_boarding)
	for i in 2:                                                       # 3. happy hops
		_tween.tween_property(self, "hop", -hop_height, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		_tween.tween_property(self, "hop", 0.0, 0.18).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.tween_property(self, "anchor:x", (view_half_width + margin) * _dir, exit_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)      # 4. fly away together
	_tween.tween_callback(_end_flight)
	return approach_time + lift_time + 0.72 + exit_time


func _approach(t: float) -> void:
	if not _target or not is_instance_valid(_target):
		return
	var hover: Vector2 = _target.global_position + Vector2(0.0, -hover_height)
	anchor = _start.lerp(hover, 1.0 - pow(1.0 - t, 3.0))


func _start_beam() -> void:
	Sfx.play("suck")
	if not _target or not is_instance_valid(_target):
		return
	_target.set_process(false)   # the astronaut stops drifting: caught by the beam
	_beaming = true
	_beam.visible = true
	_lift_tween = create_tween().set_parallel(true)
	_lift_tween.tween_property(_target, "global_position", anchor + Vector2(0.0, 6.0), lift_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_lift_tween.tween_property(_target, "scale", _astro_scale * 0.25, lift_time)
	_lift_tween.tween_property(_target, "rotation", _astro_rot + TAU * 1.5, lift_time)


func _finish_boarding() -> void:
	_beaming = false
	_beam.visible = false
	if _target and is_instance_valid(_target):
		_target.visible = false
		_target.scale = _astro_scale
		_target.rotation = _astro_rot
	if texture_with_astronaut:
		texture = texture_with_astronaut


func _end_flight() -> void:
	visible = false
	set_process(false)


func stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if _lift_tween and _lift_tween.is_valid():
		_lift_tween.kill()
	_tween = null
	_lift_tween = null
	_beaming = false
	if _beam:
		_beam.visible = false
	visible = false
	set_process(false)


## Brings the astronaut back (call when returning to the main menu).
func reset() -> void:
	stop()
	texture = _tex_empty
	if _target and is_instance_valid(_target):
		_target.visible = true
		_target.scale = _astro_scale
		_target.rotation = _astro_rot
		_target.set_process(true)


func _process(delta: float) -> void:
	_t += delta
	global_position = anchor + Vector2(0.0, sin(_t * 5.0) * bob_amount + hop)
	if _beaming and _beam and _target and is_instance_valid(_target):
		var b: Vector2 = to_local(_target.global_position)
		_beam.polygon = PackedVector2Array([
			Vector2(-3.0, 5.0), Vector2(3.0, 5.0),
			Vector2(b.x + 8.0, b.y), Vector2(b.x - 8.0, b.y)])
