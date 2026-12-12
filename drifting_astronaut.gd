extends Sprite2D
## Astronaut that drifts slowly around the space area above the menu sky.
## Attach to a Sprite2D that is a child of "Background". Bounds are in GLOBAL
## coordinates and should match what the camera sees at space_camera_y.

@export var bounds: Rect2 = Rect2(-460.0, -1380.0, 920.0, 470.0)
@export var speed_range: Vector2 = Vector2(12.0, 30.0)    # px / second
@export var spin_range: Vector2 = Vector2(-0.4, 0.4)      # radians / second
@export var retarget_sec: Vector2 = Vector2(3.0, 7.0)     # how often it changes course
@export var bob_amount: float = 4.0                       # gentle floating wobble (px)
@export var startle_speed: float = 150.0                  # shove when the alien ship buzzes past
@export var startle_spin: float = 4.5                     # tumble speed (rad/s)

var _vel: Vector2 = Vector2.ZERO
var _target_vel: Vector2 = Vector2.ZERO
var _spin: float = 0.0
var _target_spin: float = 0.0
var _timer: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	randomize()
	global_position = Vector2(
		randf_range(bounds.position.x, bounds.end.x),
		randf_range(bounds.position.y, bounds.end.y))
	rotation = randf() * TAU
	_pick_target()
	_vel = _target_vel
	_spin = _target_spin


func _pick_target() -> void:
	_target_vel = Vector2.from_angle(randf() * TAU) * randf_range(speed_range.x, speed_range.y)
	_target_spin = randf_range(spin_range.x, spin_range.y)
	_timer = randf_range(retarget_sec.x, retarget_sec.y)


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_pick_target()

	var k: float = clampf(delta * 0.6, 0.0, 1.0)   # smooth turns, no sudden jerks
	_vel = _vel.lerp(_target_vel, k)
	_spin = lerpf(_spin, _target_spin, k)

	var p: Vector2 = global_position + _vel * delta
	if p.x < bounds.position.x or p.x > bounds.end.x:
		_vel.x = -_vel.x
		_target_vel.x = -_target_vel.x
		p.x = clampf(p.x, bounds.position.x, bounds.end.x)
	if p.y < bounds.position.y or p.y > bounds.end.y:
		_vel.y = -_vel.y
		_target_vel.y = -_target_vel.y
		p.y = clampf(p.y, bounds.position.y, bounds.end.y)

	global_position = p
	rotation += _spin * delta
	_t += delta
	offset.y = sin(_t * 0.9) * bob_amount


## Called by the alien ship on a near miss: shoves the astronaut and sets it tumbling.
func startle(from_pos: Vector2, ship_dir: float = 1.0) -> void:
	Sfx.play("bonk")
	var away: Vector2 = (global_position - from_pos) + Vector2(ship_dir * 60.0, 0.0)
	if away.length() < 1.0:
		away = Vector2(ship_dir, 1.0)
	away = away.normalized()
	_vel = away * startle_speed
	_target_vel = away * randf_range(speed_range.x, speed_range.y)
	_spin = startle_spin * (1.0 if randf() < 0.5 else -1.0)
	_target_spin = randf_range(spin_range.x, spin_range.y)
	_timer = randf_range(retarget_sec.x, retarget_sec.y)
	var base: Vector2 = scale
	var tw := create_tween()
	tw.tween_property(self, "scale", base * 1.2, 0.08)
	tw.tween_property(self, "scale", base, 0.25)	
