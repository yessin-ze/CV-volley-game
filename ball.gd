extends Area2D

const CritVFX = preload("res://crit_vfx.gd")

@export var ball_gravity: float = 500.0
@export var ground_y: float = 186.0 # Set this to your court floor Y coordinate

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

var velocity: Vector2 = Vector2.ZERO
var target_landing_x: float = 0.0
var is_crit_spike: bool = false
var is_crit_shot: bool = false
var is_spiked: bool = false
var last_shot_type: String = "" # "", "receive", "block", "spike"
var is_active: bool = false
var last_hitter_side: String = "" # "LEFT", "RIGHT", or "SERVE"
var rally_id: int = 0
var _base_scale: Vector2 = Vector2.ONE
var _hitstop_id: int = 0
var _vfx_tween: Tween = null
var _crit_trail: CPUParticles2D = null

signal ball_hit_ground(landing_x: float, side: String)
signal shot_launched(shot_type: String)
signal ball_served
signal ball_hit_by_team(side: String, shot_type: String)

func _ready() -> void:
	_base_scale = scale
	_crit_trail = CritVFX.create_crit_trail()
	add_child(_crit_trail)

func _physics_process(delta: float) -> void:
	if not is_active:
		return
		
	# Apply gravity and move
	velocity.y += ball_gravity * delta
	position += velocity * delta
	
	# Rotate the sprite based on horizontal speed
	if anim:
		anim.rotation += velocity.x * 0.01 * delta
	
	# Check if ball hit the floor
	if position.y >= ground_y:
		position.y = ground_y
		is_active = false
		is_spiked = false
		var was_crit: bool = is_crit_shot or is_crit_spike
		is_crit_shot = false
		is_crit_spike = false
		last_shot_type = ""
		last_hitter_side = ""
		velocity = Vector2.ZERO
		rally_id += 1
		_hitstop_id += 1
		_reset_vfx()
		var court_side = "LEFT" if position.x < 0 else "RIGHT"
		ball_hit_ground.emit(position.x, court_side)
		
		# Play landing hit animation
		if anim:
			if was_crit and anim.sprite_frames.has_animation("crit ball hit "):
				anim.play("crit ball hit ")
			elif anim.sprite_frames.has_animation("ball hit"):
				anim.play("ball hit")

func _reset_vfx() -> void:
	if _vfx_tween and _vfx_tween.is_valid():
		_vfx_tween.kill()
	_vfx_tween = null
	modulate = Color.WHITE
	if _base_scale != Vector2.ZERO:
		scale = _base_scale
	if _crit_trail:
		_crit_trail.emitting = false

func reset_hidden() -> void:
	is_active = false
	is_spiked = false
	is_crit_spike = false
	is_crit_shot = false
	last_shot_type = ""
	last_hitter_side = ""
	velocity = Vector2.ZERO
	rally_id += 1
	_hitstop_id += 1
	_reset_vfx()
	visible = false
	if anim:
		anim.rotation = 0.0

func prepare_for_carry() -> void:
	is_active = false
	is_spiked = false
	is_crit_spike = false
	is_crit_shot = false
	last_shot_type = ""
	last_hitter_side = ""
	velocity = Vector2.ZERO
	_hitstop_id += 1
	_reset_vfx()
	visible = true
	if anim:
		anim.rotation = 0.0
		if anim.sprite_frames and anim.sprite_frames.has_animation("ball spin"):
			anim.animation = "ball spin"
			anim.frame = 0
			anim.stop()

# Call this whenever a player hits RECEIVE, BLOCK, or SPIKE!
# flight_time controls how fast the ball gets there:
#   - High Receive/Pass: flight_time = 1.7s
#   - Block Deflection: flight_time = 1.35s
#   - Normal Spike: flight_time = 0.9s
#   - Crit Spike: flight_time = 0.45s
func launch_to(target_pos: Vector2, flight_time: float, crit: bool = false, shot_type: String = "", hitter_side: String = "") -> void:
	if crit: Sfx.play("crit")
	visible = true
	is_active = true
	is_crit_spike = crit
	is_crit_shot = crit
	is_spiked = (shot_type == "spike")
	last_shot_type = shot_type
	target_landing_x = target_pos.x
	if shot_type == "serve" and anim:
		anim.rotation = 0.0
	if not crit:
		_reset_vfx()
	elif _crit_trail:
		_crit_trail.emitting = true
	
	if hitter_side == "":
		if shot_type == "serve":
			hitter_side = "SERVE"
		else:
			hitter_side = "LEFT" if global_position.x < 0 else "RIGHT"
	last_hitter_side = hitter_side
	
	shot_launched.emit(shot_type)
	ball_hit_by_team.emit(hitter_side, shot_type)
	if shot_type == "serve":
		ball_served.emit()
	
	# Play spinning animation
	if anim:
		if is_crit_shot and anim.sprite_frames.has_animation("crit ball spin"):
			anim.play("crit ball spin")
		elif anim.sprite_frames.has_animation("ball spin"):
			anim.play("ball spin")
	
	# Kinematics formula to guarantee the ball lands at target_pos in exact flight_time:
	var displacement = target_pos - global_position
	velocity.x = displacement.x / flight_time
	velocity.y = (displacement.y - 0.5 * ball_gravity * flight_time * flight_time) / flight_time

func play_crit_charge_vfx(duration: float = 0.75) -> void:
	is_crit_shot = true
	is_crit_spike = true
	is_spiked = true
	if _crit_trail:
		_crit_trail.emitting = true
	if anim and anim.sprite_frames and anim.sprite_frames.has_animation("crit ball spin"):
		anim.play("crit ball spin")
	if _vfx_tween and _vfx_tween.is_valid():
		_vfx_tween.kill()
	modulate = Color(2.4, 1.5, 0.5, 1.0)
	scale = _base_scale * 1.35
	_vfx_tween = create_tween().set_parallel(true)
	_vfx_tween.set_ignore_time_scale(true)
	_vfx_tween.tween_property(self, "scale", _base_scale * 1.55, maxf(duration, 0.05)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func trigger_crit_hitstop(hitstop_sec: float = 0.35) -> void:
	_hitstop_id += 1
	var my_id: int = _hitstop_id
	var saved_velocity: Vector2 = velocity
	var saved_rally_id: int = rally_id

	is_active = false
	velocity = Vector2.ZERO

	# Placeholder VFX: bright golden-orange flash + scale punch during hit-stop
	if _vfx_tween and _vfx_tween.is_valid():
		_vfx_tween.kill()
	modulate = Color(2.2, 1.4, 0.5, 1.0)
	scale = _base_scale * 1.4
	_vfx_tween = create_tween().set_parallel(true)
	_vfx_tween.tween_property(self, "scale", _base_scale * 1.15, maxf(hitstop_sec, 0.05)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vfx_tween.tween_property(self, "modulate", Color(1.35, 1.05, 0.9, 1.0), maxf(hitstop_sec, 0.05)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	if hitstop_sec > 0.0 and get_tree():
		await get_tree().create_timer(hitstop_sec).timeout

	if my_id != _hitstop_id or rally_id != saved_rally_id or not is_instance_valid(self):
		return

	velocity = saved_velocity
	is_active = true

func ignite_crit_shot(speed_multiplier: float = 2.0, hitstop_sec: float = 0.35) -> void:
	if not is_active and velocity == Vector2.ZERO:
		return
	Sfx.play("crit")
	is_crit_shot = true
	is_crit_spike = true
	is_spiked = true
	if _crit_trail:
		_crit_trail.emitting = true
	velocity *= speed_multiplier
	if anim and anim.sprite_frames and anim.sprite_frames.has_animation("crit ball spin"):
		anim.play("crit ball spin")
	trigger_crit_hitstop(hitstop_sec)

func neutralize_crit() -> void:
	is_crit_shot = false
	is_crit_spike = false
	if _crit_trail:
		_crit_trail.emitting = false
	_hitstop_id += 1
	if _vfx_tween and _vfx_tween.is_valid():
		_vfx_tween.kill()
	# Placeholder VFX: bright cyan/white clash flash on Double Block counter
	modulate = Color(0.7, 2.0, 2.4, 1.0)
	scale = _base_scale * 1.35
	_vfx_tween = create_tween().set_parallel(true)
	_vfx_tween.tween_property(self, "scale", _base_scale, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vfx_tween.tween_property(self, "modulate", Color.WHITE, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if anim and anim.sprite_frames and anim.sprite_frames.has_animation("ball spin"):
		anim.play("ball spin")
