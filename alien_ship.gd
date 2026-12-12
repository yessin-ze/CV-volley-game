extends Sprite2D
## Alien saucer that buzzes past the astronaut. Call fly_past(astronaut_node).
## Attach to a Sprite2D child of "Background" named "AlienShip".

@export var fly_time: float = 1.9
@export var view_half_width: float = 512.0   # half the screen width
@export var margin: float = 140.0            # how far off-screen it starts / ends
@export var pass_offset_y: float = 22.0      # how close it passes above the astronaut (px)
@export var bump_radius: float = 80.0        # near-miss distance that startles the astronaut
@export var bob_amount: float = 5.0

var _tween: Tween = null
var _target: Node2D = null
var _dir: float = 1.0
var _bumped: bool = false
var _t: float = 0.0
var _base_y: float = 0.0


func _ready() -> void:
	visible = false
	set_process(false)


func fly_past(target: Node2D) -> void:
	if not target:
		return
	stop()
	_target = target
	_bumped = false
	# Come from the side farthest from the astronaut so the approach is visible
	var from_left: bool = target.global_position.x > 0.0
	_dir = 1.0 if from_left else -1.0
	_base_y = target.global_position.y - pass_offset_y
	var x_start: float = -(view_half_width + margin) * _dir
	var x_end: float = (view_half_width + margin) * _dir
	global_position = Vector2(x_start, _base_y)
	rotation = 0.07 * _dir
	visible = true
	Sfx.play("ufo")
	set_process(true)
	_t = 0.0
	_tween = create_tween()
	_tween.tween_property(self, "global_position:x", x_end, fly_time)
	_tween.tween_callback(stop)


func stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	_t += delta
	global_position.y = _base_y + sin(_t * 5.0) * bob_amount
	if _bumped or not _target or not is_instance_valid(_target):
		return
	if global_position.distance_to(_target.global_position) <= bump_radius:
		_bumped = true
		if _target.has_method("startle"):
			_target.startle(global_position, _dir)
		# the ship wobbles too, like it clipped something
		var tw := create_tween()
		tw.tween_property(self, "rotation", -0.22 * _dir, 0.12)
		tw.tween_property(self, "rotation", 0.07 * _dir, 0.35)
