extends Node2D
class_name ComboMeter

enum Tier {
	NONE = 0,
	F = 1,
	E = 2,
	D = 3,
	C = 4,
	B = 5,
	A = 6,
	S = 7
}

@export var side: String = "LEFT" # "LEFT" or "RIGHT"
@export var base_scale: Vector2 = Vector2(4.5, 4.5)
@export var flash_duration: float = 0.08
@export var pop_duration: float = 0.28
@export var fade_out_duration: float = 0.25

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

var current_tier: int = Tier.NONE
var _active_tween: Tween = null
var _rank_up_id: int = 0

func _ready() -> void:
	scale = base_scale
	reset_immediate()

func reset_immediate() -> void:
	_rank_up_id += 1
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null
	current_tier = Tier.NONE
	visible = false
	modulate = Color.WHITE
	scale = base_scale
	if anim:
		anim.stop()

func reset_meter(smooth: bool = true) -> void:
	_rank_up_id += 1
	if not visible or current_tier == Tier.NONE:
		reset_immediate()
		return

	current_tier = Tier.NONE

	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()

	if not smooth:
		reset_immediate()
		return

	var my_id: int = _rank_up_id
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(self, "modulate:a", 0.0, fade_out_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "scale", base_scale * 0.7, fade_out_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await _active_tween.finished
	if my_id == _rank_up_id:
		reset_immediate()

func add_tier() -> void:
	var next_tier: int = clampi(current_tier + 1, Tier.F, Tier.S)
	set_tier(next_tier)

func set_tier(tier: int) -> void:
	_rank_up_id += 1
	var my_id: int = _rank_up_id

	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()

	var is_re_spike_at_s: bool = (current_tier == Tier.S and tier == Tier.S and visible)
	current_tier = tier

	visible = true
	modulate = Color.WHITE

	# Pop animation
	var pop_multiplier: float = 1.45 if tier == Tier.S else 1.35
	if is_re_spike_at_s:
		pop_multiplier = 1.25

	scale = base_scale * pop_multiplier
	_active_tween = create_tween()
	_active_tween.tween_property(self, "scale", base_scale, pop_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	match tier:
		Tier.F:
			_play_flash_and_settle("tier_f_flash", "tier_f", my_id)
		Tier.E:
			_play_flash_and_settle("tier_e_flash", "tier_e", my_id)
		Tier.D:
			_play_flash_and_settle("tier_d_flash", "tier_d", my_id)
		Tier.C:
			_play_flash_and_settle("tier_c_flash", "tier_c", my_id)
		Tier.B:
			_play_flash_and_settle("tier_b_flash", "tier_b", my_id)
		Tier.A:
			_play_flash_and_settle("tier_a_flash", "tier_a", my_id)
		Tier.S:
			if is_re_spike_at_s:
				if anim and anim.animation != "tier_s_loop":
					anim.play("tier_s_loop")
			else:
				_play_s_sequence(my_id)

func _play_flash_and_settle(flash_anim: String, final_anim: String, my_id: int) -> void:
	if not anim:
		return
	anim.play(flash_anim)
	await get_tree().create_timer(flash_duration).timeout
	if my_id != _rank_up_id:
		return
	anim.play(final_anim)

func _play_s_sequence(my_id: int) -> void:
	if not anim:
		return
	Sfx.play("sreached")
	# 1. White flash
	anim.play("tier_s_flash")
	await get_tree().create_timer(flash_duration).timeout
	if my_id != _rank_up_id:
		return

	# 2. Fire ignition intro
	anim.play("tier_s_intro")
	await anim.animation_finished
	if my_id != _rank_up_id:
		return

	# 3. Continuous fire loop
	anim.play("tier_s_loop")
