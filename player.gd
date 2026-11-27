extends CharacterBody2D

@export var is_bot: bool = false # True = autonomous AI (auto-moves, blocks, spikes, receives)
@export var ball: Area2D # Drag the Ball node from your Scene Tree here!
@export var is_left_team: bool = true # True = Left (-X), False = Right (+X)
@export var is_in_front: bool = false # True = Front Zone, False = Back Zone

# Multi-Player & Teammate Setup
@export var player_id: int = 1 # 1, 2, 3, or 4
@export var teammate: CharacterBody2D = null # Partner player reference
@export var split_marker: Marker2D = null # Visual marker defining the split boundary between front & back zones

# Customizable input action names
@export var input_receive: String = "btn_receive"
@export var input_block: String = "btn_block"
@export var input_spike: String = "btn_spike"

# Rotation config
@export var swap_only_on_spike: bool = true # True = swap only on spike over net; False = swap on every hit
@export var swap_move_speed: float = 260.0 # Speed when jogging to switch court squares
var is_swapping: bool = false

@export var move_speed: float = 240.0
@export var jump_height: float = 150.0 # How high he jumps on Block/Spike
@export var jump_up_time: float = 0.45 # Rise duration
@export var jump_down_time: float = 0.55 # Fall duration
@export var jump_peak_hang_time: float = 0.15 # Brief pause at peak for hit window
@export var max_receive_hold_time: float = 2.0 # Max seconds to hold receive stance

# Personal space & zone buffer
@export var min_teammate_distance: float = 30.0 # Minimum personal space between teammates (no crowding when idle)
@export var zone_margin: float = 0.0 # Strict zero deadzone between front & back zones
@export var follow_live_ball: bool = false # False = sprint directly to predicted landing spot

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D
@onready var hitbox: Area2D = $Hitbox

var ground_y: float = 0.0
var target_x: float = 0.0
var current_action: String = "" # "", "receive", "block", "spike"
var action_buffered: String = ""
var input_enabled: bool = true
var ready_check_active: bool = false
var _initial_is_in_front: bool = false
var _active_jump_tween: Tween = null

# Ball tracking inside hitbox
var current_ball: Area2D = null
var has_hit_current_ball: bool = false

# Can be set by Python UDP backend when player holds the body pose
var is_holding_receive_pose: bool = false
var is_holding_block_pose: bool = false

# Court positions & strict half-court zone boundaries (divided by split_marker)
var back_court_x: float = -365.0
var front_court_x: float = -100.0
var zone_min_x: float = -480.0
var zone_max_x: float = -289.0
var home_x: float = -365.0

func _ready() -> void:
	ground_y = position.y
	_initial_is_in_front = is_in_front
	
	# Auto-flip sprite for right (red) team so they face the net
	if not is_left_team and anim:
		anim.flip_h = true
	
	# Auto-configure default inputs based on player_id if using default name
	if player_id == 2 and input_receive == "btn_receive":
		input_receive = "p2_receive"
		input_block = "p2_block"
		input_spike = "p2_spike"
	elif player_id == 3 and input_receive == "btn_receive":
		input_receive = "p3_receive"
		input_block = "p3_block"
		input_spike = "p3_spike"
	elif player_id == 4 and input_receive == "btn_receive":
		input_receive = "p4_receive"
		input_block = "p4_block"
		input_spike = "p4_spike"
		
	# Find split marker and teammate dynamically
	find_split_marker()
	find_teammate()
	
	# Auto-find the Ball node in the scene if not set in Inspector
	find_ball()

	# Initialize court positions and strict zone boundaries
	update_zone_boundaries()
	target_x = home_x
	
	if hitbox:
		hitbox.area_entered.connect(_on_hitbox_area_entered)
		hitbox.area_exited.connect(_on_hitbox_area_exited)

func find_split_marker() -> Marker2D:
	if split_marker and is_instance_valid(split_marker):
		return split_marker
		
	var parent_node = get_parent()
	if parent_node:
		var candidates: Array[String] = []
		if not is_left_team:
			candidates = [
				"spliter_redside",
				"spliter_red_side",
				"spiter_redside",
				"spiter_red_side",
				"spiter red side",
				"spliter red side",
				"splitmarker_red",
				"split_marker_red",
				"splitmarker_right",
				"split_marker_right"
			]
		else:
			candidates = [
				"spitermaker",
				"splitmarker",
				"split_marker",
				"spiter_marker",
				"splitmarker_left",
				"split_marker_left"
			]
		candidates.append_array(["spitermaker", "splitmarker", "split_marker", "Marker2D"])
		
		for candidate in candidates:
			var m = parent_node.find_child(candidate, true, false)
			if m and m is Marker2D:
				split_marker = m
				return split_marker
				
		for child in parent_node.get_children():
			if child is Marker2D:
				var n = child.name.to_lower()
				if not is_left_team and ("red" in n or "right" in n):
					split_marker = child
					return split_marker
				elif is_left_team and ("blue" in n or "left" in n or "spiter" in n or "split" in n):
					split_marker = child
					return split_marker

	if get_tree() and get_tree().current_scene:
		if not is_left_team:
			for candidate in ["spliter_redside", "spiter_redside", "spiter red side"]:
				var m = get_tree().current_scene.find_child(candidate, true, false)
				if m and m is Marker2D:
					split_marker = m
					return split_marker
		else:
			for candidate in ["spitermaker", "splitmarker", "split_marker"]:
				var m = get_tree().current_scene.find_child(candidate, true, false)
				if m and m is Marker2D:
					split_marker = m
					return split_marker
				
	return null

func find_teammate() -> CharacterBody2D:
	if teammate and is_instance_valid(teammate):
		return teammate
	var parent_node = get_parent()
	if parent_node:
		for child in parent_node.get_children():
			if child is CharacterBody2D and child != self:
				if ("is_left_team" in child) and child.is_left_team == is_left_team:
					teammate = child
					return teammate
	return null

func find_ball() -> Area2D:
	if not ball or not is_instance_valid(ball):
		var parent_node = get_parent()
		if parent_node:
			var b = parent_node.find_child("Ball", true, false)
			if b and b is Area2D:
				ball = b
		if not ball and get_tree() and get_tree().current_scene:
			var b = get_tree().current_scene.find_child("Ball", true, false)
			if b and b is Area2D:
				ball = b
				
	if ball and is_instance_valid(ball):
		_connect_ball_signals()
		return ball
	return null

func _connect_ball_signals() -> void:
	if not ball or not is_instance_valid(ball):
		return
	if ball.has_signal("shot_launched") and not ball.shot_launched.is_connected(_on_ball_shot_launched):
		ball.shot_launched.connect(_on_ball_shot_launched)
	if ball.has_signal("ball_served") and not ball.ball_served.is_connected(reset_touch_rule):
		ball.ball_served.connect(reset_touch_rule)
	if ball.has_signal("ball_hit_ground") and not ball.ball_hit_ground.is_connected(_on_ball_hit_ground):
		ball.ball_hit_ground.connect(_on_ball_hit_ground)
	if ball.has_signal("ball_hit_by_team") and not ball.ball_hit_by_team.is_connected(_on_ball_hit_by_team):
		ball.ball_hit_by_team.connect(_on_ball_hit_by_team)

func _on_ball_shot_launched(shot_type: String) -> void:
	if shot_type == "serve":
		reset_touch_rule()

func _on_ball_hit_ground(_landing_x: float, _side: String) -> void:
	reset_touch_rule()

func _on_ball_hit_by_team(hitter_side: String, _shot_type: String) -> void:
	var my_side = "LEFT" if is_left_team else "RIGHT"
	# Reset touch rule whenever the opponent team hits the ball or on serve
	if hitter_side != my_side:
		reset_touch_rule()

func reset_touch_rule() -> void:
	has_hit_current_ball = false
	current_ball = null
	current_action = ""

func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if enabled:
		ready_check_active = false
	elif not ready_check_active:
		is_holding_receive_pose = false

func set_ready_check_active(active: bool) -> void:
	ready_check_active = active
	if not active:
		is_holding_receive_pose = false

func is_in_receive_stance() -> bool:
	if is_bot:
		return true
	return is_receive_input_held()

func reset_for_point() -> void:
	is_swapping = false
	z_index = 0
	has_hit_current_ball = false
	current_ball = null
	is_holding_receive_pose = false
	target_x = home_x

func reset_for_match() -> void:
	if _active_jump_tween and _active_jump_tween.is_valid():
		_active_jump_tween.kill()
	_active_jump_tween = null
	is_in_front = _initial_is_in_front
	update_zone_boundaries()
	is_swapping = false
	z_index = 0
	current_action = ""
	has_hit_current_ball = false
	current_ball = null
	ready_check_active = false
	is_holding_receive_pose = false
	position = Vector2(home_x, ground_y)
	target_x = home_x
	if anim and anim.sprite_frames and anim.sprite_frames.has_animation("idle"):
		anim.play("idle")

func get_split_distance() -> float:
	find_split_marker()
	if split_marker and is_instance_valid(split_marker):
		return abs(split_marker.global_position.x)
	return 259.0 if not is_left_team else 254.0 # Default fallback (259 for red side, 254 for blue side)

func update_zone_boundaries() -> void:
	var split_dist = get_split_distance()
	var overlap_reach: float = 20.0 # Reach buffer allowing hitboxes to comfortably defend the split line
	
	if is_left_team:
		front_court_x = -100.0
		back_court_x = -365.0
		if is_in_front:
			# Front Zone: from split line (with reach buffer) to near the net (-25.0)
			zone_min_x = -split_dist - overlap_reach
			zone_max_x = -25.0
			home_x = front_court_x
		else:
			# Back Zone: from back wall (-500.0) up to split line (with reach buffer)
			zone_min_x = -500.0
			zone_max_x = -split_dist + overlap_reach
			home_x = back_court_x
	else:
		front_court_x = 100.0
		back_court_x = 365.0
		if is_in_front:
			zone_min_x = 25.0
			zone_max_x = split_dist + overlap_reach
			home_x = front_court_x
		else:
			zone_min_x = split_dist - overlap_reach
			zone_max_x = 500.0
			home_x = back_court_x

func _process(delta: float) -> void:
	# Keep teammate references connected
	if not teammate:
		find_teammate()
	if not ball:
		find_ball()

	# 1. UPDATE TARGET_X
	if is_swapping:
		# If the ball is active and landing on our side, prioritize intercepting it!
		var ball_active = ball and is_instance_valid(ball) and ("is_active" in ball) and ball.is_active
		var ball_on_our_side = ball_active and ((ball.target_landing_x < 0.0) if is_left_team else (ball.target_landing_x > 0.0))
		if ball_on_our_side:
			is_swapping = false
			z_index = 0
			update_ball_tracking()
		else:
			target_x = home_x
	else:
		# Normal ball tracking within assigned zone
		update_ball_tracking()

	# 2. READ PLAYER INPUTS OR PROCESS BOT AI
	if input_enabled:
		if is_bot:
			_process_bot_ai()
		else:
			if Input.is_action_just_pressed(input_receive) or (player_id == 1 and Input.is_action_just_pressed("btn_pass")):
				do_action("receive")
			elif Input.is_action_just_pressed(input_block):
				do_action("block")
			elif Input.is_action_just_pressed(input_spike):
				do_action("spike")

	# 3. HORIZONTAL MOVEMENT
	if is_swapping:
		# SMOOTH WALKING TO NEW SQUARE (NO TELEPORTING, NO CLAMPING UNTIL ARRIVED)
		var dist_to_target = abs(position.x - target_x)
		if dist_to_target > 4.0:
			var dir = sign(target_x - position.x)
			position.x += dir * swap_move_speed * delta
			if current_action == "":
				anim.play("run")
			# 2.5D visual depth: Front player walks in front of Back player when crossing
			z_index = 2 if is_in_front else 1
		else:
			position.x = target_x
			is_swapping = false
			z_index = 0
			if current_action == "":
				anim.play("idle")
	else:
		# NORMAL AUTO-MOVE HORIZONTALLY TOWARD TARGET_X
		if abs(position.x - target_x) > 4.0:
			var dir = sign(target_x - position.x)
			var new_x = position.x + dir * move_speed * delta
			new_x = clamp(new_x, zone_min_x, zone_max_x)
			position.x = new_x
			if current_action == "":
				anim.play("run")
		else:
			position.x = target_x
			if current_action == "":
				if ready_check_active and not is_bot and is_receive_input_held():
					if anim.sprite_frames.has_animation("receive"):
						anim.play("receive")
					elif anim.sprite_frames.has_animation("hold block"):
						anim.play("hold block")
				else:
					anim.play("idle")

func update_ball_tracking() -> void:
	if not ball or not is_instance_valid(ball) or not ("is_active" in ball) or not ball.is_active:
		target_x = home_x
		return

	var landing_x: float = ball.target_landing_x
	var ball_on_our_side: bool = (landing_x < 0.0) if is_left_team else (landing_x > 0.0)

	# If ball is landing on the opponent's side, return to home position
	if not ball_on_our_side:
		target_x = home_x
		return

	# Opponent hit safety check: If opponent hit the ball, touch rule is always reset
	var my_side = "LEFT" if is_left_team else "RIGHT"
	if ("last_hitter_side" in ball) and ball.last_hitter_side != "" and ball.last_hitter_side != my_side:
		has_hit_current_ball = false

	# Exact half-court partition: ZERO dead zones, every ball is 100% claimed by either Front or Back
	var split_dist = get_split_distance()
	var ball_in_my_zone: bool = false
	if is_left_team:
		ball_in_my_zone = (landing_x >= -split_dist) if is_in_front else (landing_x < -split_dist)
	else:
		ball_in_my_zone = (landing_x <= split_dist) if is_in_front else (landing_x > split_dist)

	if ball_in_my_zone:
		# If this player just touched the ball on our side, stay at home spot to let teammate play it
		if has_hit_current_ball:
			target_x = home_x
			return

		var target_ball_x: float = landing_x
		if follow_live_ball:
			var is_on_our_side: bool = (ball.global_position.x < 0.0) if is_left_team else (ball.global_position.x > 0.0)
			if is_on_our_side:
				target_ball_x = ball.global_position.x
			else:
				target_ball_x = landing_x

		# Strictly clamp within this player's zone boundaries
		target_x = clamp(target_ball_x, zone_min_x, zone_max_x)
	else:
		# Ball is in teammate's zone -> return to home spot
		target_x = home_x

		# Enforce gentle personal space buffer only when idle/returning to home
		if teammate and is_instance_valid(teammate):
			if is_left_team:
				if is_in_front:
					target_x = max(target_x, teammate.position.x + min_teammate_distance)
				else:
					target_x = min(target_x, teammate.position.x - min_teammate_distance)
			else:
				if is_in_front:
					target_x = min(target_x, teammate.position.x - min_teammate_distance)
				else:
					target_x = max(target_x, teammate.position.x + min_teammate_distance)
			target_x = clamp(target_x, zone_min_x, zone_max_x)

func _on_hitbox_area_entered(area: Area2D) -> void:
	if area.has_method("launch_to"):
		current_ball = area
		if not input_enabled:
			return
		# When a new ball enters the hitbox, we are ready to hit it
		if current_action != "":
			apply_hit_to_ball()
		elif is_bot:
			_process_bot_ai()

func _on_hitbox_area_exited(area: Area2D) -> void:
	if area == current_ball:
		current_ball = null

func _process_bot_ai() -> void:
	if current_action != "" or has_hit_current_ball:
		return
		
	if not ball or not is_instance_valid(ball) or not ("is_active" in ball) or not ball.is_active:
		return

	# If the ball is inside our hitbox right now:
	if current_ball:
		if is_in_front:
			# Front bot:
			if ("is_spiked" in current_ball) and current_ball.is_spiked:
				do_action("block")
			elif ("last_shot_type" in current_ball) and (current_ball.last_shot_type == "receive" or current_ball.last_shot_type == "block"):
				do_action("spike")
			else:
				do_action("spike")
		else:
			# Back bot:
			do_action("receive")
		return

	# Front bot preemptive jump for aerial ball (spiking a setup or blocking a spike):
	if is_in_front:
		var dist_x = abs(position.x - ball.global_position.x)
		var is_coming_to_zone = ball.target_landing_x >= (zone_min_x - 30.0) and ball.target_landing_x <= (zone_max_x + 30.0)
		if is_coming_to_zone and dist_x < 50.0:
			# Check if ball is in descending aerial arc within jump reach
			if ball.velocity.y > 0 and ball.global_position.y < (ground_y - 25.0):
				if ("is_spiked" in ball) and ball.is_spiked:
					do_action("block")
				elif ("last_shot_type" in ball) and (ball.last_shot_type == "receive" or ball.last_shot_type == "block"):
					do_action("spike")

func is_receive_input_held() -> bool:
	if is_bot:
		return false
	return is_holding_receive_pose or Input.is_action_pressed(input_receive) or (player_id == 1 and Input.is_action_pressed("btn_pass"))

func do_action(action_name: String) -> void:
	if not input_enabled or current_action != "":
		return
		
	# Normalize "pass" or "recive" BEFORE calling apply_hit_to_ball()!
	if action_name == "receive" or action_name == "recive" or action_name == "pass":
		current_action = "receive"
	else:
		current_action = action_name
		
	# If the ball is already inside our hitbox when pressing the button, hit it!
	if current_ball:
		apply_hit_to_ball()

	# --- RECEIVE ACTION (HOLDS GROUND BUMP STANCE WHILE BUTTON/POSE IS HELD) ---
	if current_action == "receive":
		if anim.sprite_frames.has_animation("receive"):
			anim.play("receive")
		elif anim.sprite_frames.has_animation("hold block"):
			anim.play("hold block")
			
		var hold_elapsed: float = 0.0
		while input_enabled and (is_receive_input_held() or hold_elapsed < 0.2) and hold_elapsed < max_receive_hold_time:
			await get_tree().process_frame
			hold_elapsed += get_process_delta_time()

	# --- BLOCK ACTION (JUMPS UP AT NET & FALLS DOWN) ---
	elif current_action == "block":
		if anim.sprite_frames.has_animation("block"):
			anim.play("block")
		elif anim.sprite_frames.has_animation("pass"):
			anim.play("pass")
			
		var tween = create_tween()
		_active_jump_tween = tween
		tween.tween_property(self, "position:y", ground_y - jump_height, jump_up_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_interval(jump_peak_hang_time) # Pause at peak for generous hit window
		tween.tween_property(self, "position:y", ground_y, jump_down_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tween.finished
		if _active_jump_tween == tween:
			_active_jump_tween = null

	# --- SPIKE ACTION (JUMPS UP & SMASHES DOWN) ---
	elif current_action == "spike":
		if anim.sprite_frames.has_animation("spike"):
			anim.play("spike")
			
		var tween = create_tween()
		_active_jump_tween = tween
		tween.tween_property(self, "position:y", ground_y - jump_height, jump_up_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_interval(jump_peak_hang_time) # Pause at peak for generous smash window
		tween.tween_property(self, "position:y", ground_y, jump_down_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tween.finished
		if _active_jump_tween == tween:
			_active_jump_tween = null

	current_action = ""

func apply_hit_to_ball() -> void:
	if not input_enabled or not current_ball or has_hit_current_ball:
		return
		
	var ball_to_hit = current_ball
	var hit_type = current_action
	var is_on_left = position.x < 0.0
	var hit_rally_id: int = ball_to_hit.rally_id if "rally_id" in ball_to_hit else 0
	
	# BALANCING RULE: Cannot counter-spike an incoming spike!
	# An incoming spike MUST be intercepted with a BLOCK (X) or a RECEIVE (C).
	if hit_type == "spike" and ("is_spiked" in ball_to_hit) and ball_to_hit.is_spiked:
		has_hit_current_ball = true
		return
		
	has_hit_current_ball = true
	# Reset teammate's hit flag so teammate is ready to hit the next ball!
	find_teammate()
	if teammate and is_instance_valid(teammate):
		teammate.has_hit_current_ball = false
	
	# Mini "Hit-Stop" freeze frame: pause ball for 0.1s for arcade impact weight
	ball_to_hit.is_active = false
	ball_to_hit.velocity = Vector2.ZERO
	await get_tree().create_timer(0.1).timeout
	
	if not is_instance_valid(ball_to_hit) or not input_enabled:
		return
	if ("rally_id" in ball_to_hit) and ball_to_hit.rally_id != hit_rally_id:
		return
		
	var hitter_side: String = "LEFT" if is_left_team else "RIGHT"

	if hit_type == "receive":
		# High, slow setup arc toward the front net teammate (-60 or +60)
		var target_x_pos = -60.0 if is_on_left else 60.0
		var target = Vector2(target_x_pos, ground_y - 60.0)
		ball_to_hit.launch_to(target, 1.7, false, "receive", hitter_side)
		
	elif hit_type == "spike":
		# Fast smash across the net into opponent back court (0.9s normal)
		var target_x_pos = 280.0 if is_on_left else -280.0
		var target = Vector2(target_x_pos, ground_y)
		ball_to_hit.launch_to(target, 0.9, false, "spike", hitter_side)
		
	elif hit_type == "block":
		# Net deflection popping upward on our side to the back teammate (-280 or +280)
		var target_x_pos = -280.0 if is_on_left else 280.0
		var target = Vector2(target_x_pos, ground_y - 40.0)
		ball_to_hit.launch_to(target, 1.35, false, "block", hitter_side)
		
	# Synchronized Teammate Rotation ("Every Shot Switch" or "Spike Only")
	trigger_team_swap(hit_type)

func trigger_team_swap(hit_type: String = "") -> void:
	if swap_only_on_spike and hit_type != "spike" and hit_type != "manual":
		return
		
	start_swap_walk()
	find_teammate()
	if teammate and is_instance_valid(teammate) and teammate.has_method("start_swap_walk"):
		# Ensure teammate swaps to the opposite court spot
		if teammate.is_in_front == is_in_front:
			teammate.start_swap_walk()

func swap_court_spot() -> void:
	start_swap_walk()

func start_swap_walk() -> void:
	is_in_front = !is_in_front
	update_zone_boundaries()
	target_x = home_x
	is_swapping = true
