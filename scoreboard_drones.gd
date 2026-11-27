extends Node2D

signal presentation_finished

@export var hidden_y: float = -370.0
@export var visible_y: float = -155.0
@export var drop_duration: float = 0.55
@export var pre_tick_delay: float = 0.35
@export var hold_duration: float = 1.4
@export var intro_hold_duration: float = 0.85
@export var exit_duration: float = 0.45
@export var hover_amplitude: float = 4.0
@export var hover_speed: float = 4.5

const DIGITS_TEXTURE: Texture2D = preload("res://sprites/score_digits.png")
const LEFT_FLASH_COLOR := Color(0.62, 0.56, 1.0, 1.0)
const RIGHT_FLASH_COLOR := Color(1.0, 0.52, 0.26, 1.0)

@onready var board_root: Node2D = $BoardRoot
@onready var drone_board: AnimatedSprite2D = $BoardRoot/DroneBoard
@onready var left_digits: Node2D = $BoardRoot/LeftDigits
@onready var left_tens: Sprite2D = $BoardRoot/LeftDigits/Tens
@onready var left_ones: Sprite2D = $BoardRoot/LeftDigits/Ones
@onready var right_digits: Node2D = $BoardRoot/RightDigits
@onready var right_tens: Sprite2D = $BoardRoot/RightDigits/Tens
@onready var right_ones: Sprite2D = $BoardRoot/RightDigits/Ones

var _digit_atlases: Array[AtlasTexture] = []
var _is_hovering: bool = false
var _hover_time: float = 0.0
var _presentation_id: int = 0
var _active_move_tween: Tween = null
var _active_pop_tween: Tween = null

func _ready() -> void:
	_build_digit_atlases()
	hide_immediately()
	set_scores(0, 0)
	if drone_board and drone_board.sprite_frames and drone_board.sprite_frames.has_animation("hover"):
		drone_board.play("hover")

func _process(delta: float) -> void:
	if _is_hovering and board_root:
		_hover_time += delta
		board_root.position.y = sin(_hover_time * hover_speed) * hover_amplitude

func _build_digit_atlases() -> void:
	_digit_atlases.clear()
	for d in range(10):
		var atlas := AtlasTexture.new()
		atlas.atlas = DIGITS_TEXTURE
		atlas.region = Rect2(d * 3, 0, 3, 5)
		_digit_atlases.append(atlas)

func set_scores(left_score: int, right_score: int) -> void:
	_apply_side_score(left_score, left_tens, left_ones)
	_apply_side_score(right_score, right_tens, right_ones)

func _apply_side_score(score: int, tens_sprite: Sprite2D, ones_sprite: Sprite2D) -> void:
	if _digit_atlases.size() < 10:
		_build_digit_atlases()
	var clamped: int = clampi(score, 0, 99)
	if clamped < 10:
		tens_sprite.visible = false
		ones_sprite.visible = true
		ones_sprite.texture = _digit_atlases[clamped]
		ones_sprite.position = Vector2.ZERO
	else:
		var tens_val: int = clamped / 10
		var ones_val: int = clamped % 10
		tens_sprite.visible = true
		ones_sprite.visible = true
		tens_sprite.texture = _digit_atlases[tens_val]
		ones_sprite.texture = _digit_atlases[ones_val]
		tens_sprite.position = Vector2(-2.0, 0.0)
		ones_sprite.position = Vector2(2.0, 0.0)

func _kill_tweens() -> void:
	if _active_move_tween and _active_move_tween.is_valid():
		_active_move_tween.kill()
	_active_move_tween = null
	if _active_pop_tween and _active_pop_tween.is_valid():
		_active_pop_tween.kill()
	_active_pop_tween = null

func hide_immediately() -> void:
	_presentation_id += 1
	_kill_tweens()
	_is_hovering = false
	_hover_time = 0.0
	position.y = hidden_y
	if board_root:
		board_root.position = Vector2.ZERO
	_reset_digit_visuals()
	visible = false

func _reset_digit_visuals() -> void:
	if left_digits:
		left_digits.scale = Vector2.ONE
		left_digits.modulate = Color.WHITE
	if right_digits:
		right_digits.scale = Vector2.ONE
		right_digits.modulate = Color.WHITE

func _play_score_pop(target_group: Node2D, flash_color: Color) -> void:
	if not target_group:
		return
	if _active_pop_tween and _active_pop_tween.is_valid():
		_active_pop_tween.kill()
	target_group.scale = Vector2(1.5, 1.5)
	target_group.modulate = flash_color
	_active_pop_tween = create_tween().set_parallel(true)
	_active_pop_tween.tween_property(target_group, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_pop_tween.tween_property(target_group, "modulate", Color.WHITE, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func show_score(left_score: int, right_score: int, scoring_side: String = "", stay_visible: bool = false) -> void:
	_presentation_id += 1
	var my_id: int = _presentation_id
	_kill_tweens()
	_reset_digit_visuals()

	# Display pre-increment score as drones descend so the point tick is clearly animated
	var initial_left: int = left_score
	var initial_right: int = right_score
	if scoring_side == "LEFT":
		initial_left = maxi(0, left_score - 1)
	elif scoring_side == "RIGHT":
		initial_right = maxi(0, right_score - 1)
	set_scores(initial_left, initial_right)

	visible = true
	position.y = hidden_y
	if board_root:
		board_root.position = Vector2.ZERO
	_hover_time = 0.0
	_is_hovering = true

	# 1. Descend into view
	_active_move_tween = create_tween()
	_active_move_tween.tween_property(self, "position:y", visible_y, drop_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await _active_move_tween.finished
	if my_id != _presentation_id:
		return

	# 2. Tick the scoring side up with a pop & color flash
	if scoring_side == "LEFT" or scoring_side == "RIGHT":
		await get_tree().create_timer(pre_tick_delay).timeout
		if my_id != _presentation_id:
			return
		set_scores(left_score, right_score)
		if scoring_side == "LEFT":
			_play_score_pop(left_digits, LEFT_FLASH_COLOR)
		else:
			_play_score_pop(right_digits, RIGHT_FLASH_COLOR)

	# 3. Hold on screen so players can read the score
	var wait_time: float = hold_duration if scoring_side != "" else intro_hold_duration
	if not stay_visible:
		await get_tree().create_timer(wait_time).timeout
		if my_id != _presentation_id:
			return

		# 4. Fly back up off-screen
		_active_move_tween = create_tween()
		_active_move_tween.tween_property(self, "position:y", hidden_y, exit_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		await _active_move_tween.finished
		if my_id != _presentation_id:
			return

		_is_hovering = false
		if board_root:
			board_root.position = Vector2.ZERO
		visible = false

	presentation_finished.emit()

func fly_away() -> void:
	if not visible:
		return
	_presentation_id += 1
	var my_id: int = _presentation_id
	_kill_tweens()

	_active_move_tween = create_tween()
	_active_move_tween.tween_property(self, "position:y", hidden_y, exit_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await _active_move_tween.finished
	if my_id != _presentation_id:
		return

	_is_hovering = false
	if board_root:
		board_root.position = Vector2.ZERO
	visible = false
