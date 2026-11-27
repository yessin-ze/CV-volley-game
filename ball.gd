extends Area2D

@export var ball_gravity: float = 500.0
@export var ground_y: float = 186.0 # Set this to your court floor Y coordinate

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

var velocity: Vector2 = Vector2.ZERO
var target_landing_x: float = 0.0
var is_crit_spike: bool = false
var is_spiked: bool = false
var last_shot_type: String = "" # "", "receive", "block", "spike"
var is_active: bool = false
var last_hitter_side: String = "" # "LEFT", "RIGHT", or "SERVE"
var rally_id: int = 0

signal ball_hit_ground(landing_x: float, side: String)
signal shot_launched(shot_type: String)
signal ball_served
signal ball_hit_by_team(side: String, shot_type: String)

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
		last_shot_type = ""
		last_hitter_side = ""
		velocity = Vector2.ZERO
		rally_id += 1
		var court_side = "LEFT" if position.x < 0 else "RIGHT"
		ball_hit_ground.emit(position.x, court_side)
		
		# Play landing hit animation
		if anim:
			if is_crit_spike and anim.sprite_frames.has_animation("crit ball hit "):
				anim.play("crit ball hit ")
			elif anim.sprite_frames.has_animation("ball hit"):
				anim.play("ball hit")

func reset_hidden() -> void:
	is_active = false
	is_spiked = false
	is_crit_spike = false
	last_shot_type = ""
	last_hitter_side = ""
	velocity = Vector2.ZERO
	rally_id += 1
	visible = false
	if anim:
		anim.rotation = 0.0

func prepare_for_carry() -> void:
	is_active = false
	is_spiked = false
	is_crit_spike = false
	last_shot_type = ""
	last_hitter_side = ""
	velocity = Vector2.ZERO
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
	visible = true
	is_active = true
	is_crit_spike = crit
	is_spiked = (shot_type == "spike")
	last_shot_type = shot_type
	target_landing_x = target_pos.x
	if shot_type == "serve" and anim:
		anim.rotation = 0.0
	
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
		if is_crit_spike and anim.sprite_frames.has_animation("crit ball spin"):
			anim.play("crit ball spin")
		elif anim.sprite_frames.has_animation("ball spin"):
			anim.play("ball spin")
	
	# Kinematics formula to guarantee the ball lands at target_pos in exact flight_time:
	var displacement = target_pos - global_position
	velocity.x = displacement.x / flight_time
	velocity.y = (displacement.y - 0.5 * ball_gravity * flight_time * flight_time) / flight_time
