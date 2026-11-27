extends Node2D

signal serve_released

@export var offscreen_x: float = 590.0
@export var enter_duration: float = 0.52
@export var release_pause: float = 0.16
@export var exit_duration: float = 0.48
@export var ball_hold_offset: Vector2 = Vector2(0.0, 30.0)
@export var hover_amplitude: float = 2.5
@export var hover_speed: float = 7.0
@export var fly_tilt_degrees: float = 11.0

@onready var sprite: AnimatedSprite2D = $Sprite

var _delivery_id: int = 0
var _carrying_ball: bool = false
var _carried_ball: Node2D = null
var _is_hovering: bool = false
var _hover_time: float = 0.0
var _active_tween: Tween = null

func _ready() -> void:
	cancel()
	if sprite and sprite.sprite_frames and sprite.sprite_frames.has_animation("hover"):
		sprite.play("hover")

func _process(delta: float) -> void:
	if _is_hovering and sprite:
		_hover_time += delta
		sprite.position.y = sin(_hover_time * hover_speed) * hover_amplitude

	if _carrying_ball and _carried_ball and is_instance_valid(_carried_ball):
		var bob_y: float = sprite.position.y if sprite else 0.0
		_carried_ball.global_position = global_position + ball_hold_offset + Vector2(0.0, bob_y)

func _kill_tween() -> void:
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null

func cancel() -> void:
	_delivery_id += 1
	_kill_tween()
	_carrying_ball = false
	_carried_ball = null
	_is_hovering = false
	_hover_time = 0.0
	rotation = 0.0
	if sprite:
		sprite.position = Vector2.ZERO
	visible = false

func deliver_serve(
	ball_node: Area2D,
	serving_side: String,
	ball_release_pos: Vector2,
	target_pos: Vector2,
	flight_time: float = 1.6
) -> bool:
	_delivery_id += 1
	var my_id: int = _delivery_id
	_kill_tween()

	var is_left: bool = (serving_side == "LEFT")
	var side_sign: float = -1.0 if is_left else 1.0

	# Position the drone so the ball hangs at exact ball_release_pos upon arrival
	var drone_release_pos: Vector2 = ball_release_pos - ball_hold_offset
	var start_pos := Vector2(side_sign * offscreen_x, drone_release_pos.y - 35.0)
	var exit_pos := Vector2(side_sign * offscreen_x, drone_release_pos.y - 75.0)

	# Tilt forward into direction of travel (right for LEFT side, left for RIGHT side)
	var enter_tilt: float = deg_to_rad(fly_tilt_degrees * (-side_sign))
	var exit_tilt: float = deg_to_rad(fly_tilt_degrees * side_sign)

	global_position = start_pos
	rotation = enter_tilt
	if sprite:
		sprite.position = Vector2.ZERO
		sprite.flip_h = not is_left
	_hover_time = 0.0
	_is_hovering = true
	visible = true

	# Attach ball under the drone
	_carried_ball = ball_node
	_carrying_ball = (ball_node != null and is_instance_valid(ball_node))
	if _carrying_ball:
		if ball_node.has_method("prepare_for_carry"):
			ball_node.prepare_for_carry()
		else:
			ball_node.visible = true
			if "is_active" in ball_node:
				ball_node.is_active = false
		ball_node.global_position = global_position + ball_hold_offset

	# 1. Fly in from the side while leveling out
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(self, "global_position", drone_release_pos, enter_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "rotation", 0.0, enter_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await _active_tween.finished
	if my_id != _delivery_id:
		return false

	# 2. Brief anticipation dip before releasing the serve
	_active_tween = create_tween()
	_active_tween.tween_property(self, "global_position:y", drone_release_pos.y - 6.0, release_pause * 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "global_position:y", drone_release_pos.y + 2.0, release_pause * 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await _active_tween.finished
	if my_id != _delivery_id:
		return false

	# 3. Release and launch the ball!
	_carrying_ball = false
	var released_ball := _carried_ball
	_carried_ball = null
	if released_ball and is_instance_valid(released_ball):
		released_ball.global_position = ball_release_pos
		if released_ball.has_method("launch_to"):
			released_ball.launch_to(target_pos, flight_time, false, "serve", "SERVE")

	serve_released.emit()

	# 4. Recoil upward and fly back off-screen asynchronously (does not block the rally)
	_fly_out_async(my_id, drone_release_pos, exit_pos, exit_tilt)
	return true

func _fly_out_async(my_id: int, release_pos: Vector2, exit_pos: Vector2, exit_tilt: float) -> void:
	_active_tween = create_tween()
	_active_tween.tween_property(self, "global_position:y", release_pos.y - 18.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await _active_tween.finished
	if my_id != _delivery_id:
		return

	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(self, "global_position", exit_pos, exit_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_active_tween.tween_property(self, "rotation", exit_tilt, exit_duration * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await _active_tween.finished
	if my_id != _delivery_id:
		return

	_is_hovering = false
	rotation = 0.0
	if sprite:
		sprite.position = Vector2.ZERO
	visible = false
