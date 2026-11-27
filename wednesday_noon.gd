extends Node2D

enum MatchState {
	MAIN_MENU,
	CAMERA_TRANSITION,
	MATCH_INTRO,
	SERVING,
	RALLY,
	POINT_SCORED,
	MATCH_OVER
}

enum GameMode {
	VS_BOTS,
	LOCAL_4P
}

signal score_changed(left_score: int, right_score: int, scoring_side: String)
signal match_won(winner_side: String, left_score: int, right_score: int)
signal match_restarted

@export var win_score: int = 12
@export var start_on_main_menu: bool = true
@export var default_game_mode: GameMode = GameMode.VS_BOTS
@export var menu_camera_y: float = -572.0
@export var court_camera_y: float = 0.0
@export var camera_drop_duration: float = 1.05
@export var show_intro_scoreboard: bool = true
@export var initial_server: String = "LEFT" # "LEFT" or "RIGHT"
@export var post_hit_ground_delay: float = 0.45
@export var pre_serve_delay: float = 0.35

@onready var camera: Camera2D = $Camera2D
@onready var main_menu: Node2D = $MainMenu
@onready var player1: CharacterBody2D = $Player1
@onready var player2: CharacterBody2D = $Player2
@onready var bot1: CharacterBody2D = $bot
@onready var bot2: CharacterBody2D = $bot2
@onready var ball: Area2D = $Ball
@onready var scoreboard_drones: Node2D = $ScoreboardDrones
@onready var serve_drone: Node2D = $ServeDrone
@onready var combo_meter_left: Node2D = $ComboMeterLeft
@onready var combo_meter_right: Node2D = $ComboMeterRight
@onready var match_over_ui: CanvasLayer = $MatchOverUI
@onready var winner_label: Label = $MatchOverUI/Overlay/Panel/VBox/WinnerLabel
@onready var sub_label: Label = $MatchOverUI/Overlay/Panel/VBox/SubLabel
@onready var rematch_button: Button = $MatchOverUI/Overlay/Panel/VBox/RematchButton
@onready var main_menu_button: Button = $MatchOverUI/Overlay/Panel/VBox/MainMenuButton
@onready var controls_hud: CanvasLayer = $ControlsHUD
@onready var right_controls_label: Label = $ControlsHUD/BottomBar/HBox/RightControls
@onready var ready_prompt_label: Label = get_node_or_null("ControlsHUD/ReadyPrompt")
@onready var pause_menu: CanvasLayer = get_node_or_null("PauseMenu")
@onready var udp_controller: Node = get_node_or_null("UDPController") if get_node_or_null("UDPController") else get_node_or_null("CVInputManager")

var match_state: MatchState = MatchState.MAIN_MENU
var game_mode: GameMode = GameMode.VS_BOTS
var left_score: int = 0
var right_score: int = 0
var current_server: String = "LEFT"
var _match_generation: int = 0
var _is_restarting: bool = false
var _camera_tween: Tween = null

func _ready() -> void:
	if ball:
		if ball.has_signal("ball_hit_ground") and not ball.ball_hit_ground.is_connected(_on_ball_hit_ground):
			ball.ball_hit_ground.connect(_on_ball_hit_ground)
		if ball.has_signal("ball_hit_by_team") and not ball.ball_hit_by_team.is_connected(_on_ball_hit_by_team):
			ball.ball_hit_by_team.connect(_on_ball_hit_by_team)

	if rematch_button and not rematch_button.pressed.is_connected(restart_match):
		rematch_button.pressed.connect(restart_match)
	if main_menu_button and not main_menu_button.pressed.is_connected(return_to_main_menu):
		main_menu_button.pressed.connect(return_to_main_menu)

	if main_menu and main_menu.has_signal("play_requested") and not main_menu.play_requested.is_connected(_on_main_menu_play_requested):
		main_menu.play_requested.connect(_on_main_menu_play_requested)

	if pause_menu:
		if pause_menu.has_signal("resume_requested") and not pause_menu.resume_requested.is_connected(resume_game):
			pause_menu.resume_requested.connect(resume_game)
		if pause_menu.has_signal("restart_requested") and not pause_menu.restart_requested.is_connected(_on_pause_restart_requested):
			pause_menu.restart_requested.connect(_on_pause_restart_requested)
		if pause_menu.has_signal("main_menu_requested") and not pause_menu.main_menu_requested.is_connected(_on_pause_main_menu_requested):
			pause_menu.main_menu_requested.connect(_on_pause_main_menu_requested)
		if pause_menu.has_method("close_menu"):
			pause_menu.close_menu()

	if match_over_ui:
		match_over_ui.visible = false
	if controls_hud:
		controls_hud.visible = false
	if ready_prompt_label:
		ready_prompt_label.visible = false

	if not udp_controller:
		udp_controller = get_node_or_null("UDPController")
	if not udp_controller:
		udp_controller = get_node_or_null("CVInputManager")

	apply_game_mode(default_game_mode)

	if start_on_main_menu and main_menu:
		enter_main_menu(true)
	else:
		if camera:
			camera.position.y = court_camera_y
		if main_menu and main_menu.has_method("set_interactive"):
			main_menu.set_interactive(false)
		if controls_hud:
			controls_hud.visible = true
		var mode_str := "4p" if default_game_mode == GameMode.LOCAL_4P else "vs_bots"
		if udp_controller and udp_controller.has_method("spawn_python_process"):
			udp_controller.spawn_python_process(mode_str)
		start_new_match()

func apply_game_mode(mode: GameMode) -> void:
	game_mode = mode
	var bots_enabled: bool = (mode == GameMode.VS_BOTS)
	if bot1:
		bot1.is_bot = bots_enabled
		bot1.input_receive = "p3_receive"
		bot1.input_block = "p3_block"
		bot1.input_spike = "p3_spike"
	if bot2:
		bot2.is_bot = bots_enabled
		bot2.input_receive = "p4_receive"
		bot2.input_block = "p4_block"
		bot2.input_spike = "p4_spike"

	if right_controls_label:
		if mode == GameMode.LOCAL_4P:
			right_controls_label.text = "P3 (RED): J Rec / K Blk / L Spk   |   P4 (ORG): ← Rec / ↓ Blk / → Spk"
		else:
			right_controls_label.text = "RED TEAM: AI BOTS"

	if sub_label:
		if mode == GameMode.LOCAL_4P:
			sub_label.text = "2V2 (4 PLAYERS)  •  FIRST TO %d" % win_score
		else:
			sub_label.text = "2V2 VS BOTS  •  FIRST TO %d" % win_score

func _unhandled_input(event: InputEvent) -> void:
	if match_state == MatchState.MAIN_MENU:
		if event.is_action_pressed("ui_accept"):
			var modal_open: bool = main_menu != null and main_menu.has_method("has_open_modal") and main_menu.has_open_modal()
			if not modal_open:
				_on_main_menu_play_requested("vs_bots")
		return

	if match_state == MatchState.CAMERA_TRANSITION:
		return

	if match_state == MatchState.MATCH_OVER:
		if event.is_action_pressed("ui_accept"):
			restart_match()
		return

	if event.is_action_pressed("ui_cancel"):
		if not get_tree().paused:
			get_viewport().set_input_as_handled()
			pause_game()
		return

	if match_state == MatchState.SERVING or match_state == MatchState.RALLY:
		if event.is_action_pressed("ui_accept"): # Spacebar
			# Swap Blue team zones (and Bots in VS_BOTS mode)
			if player1:
				player1.trigger_team_swap("manual")
			if game_mode == GameMode.VS_BOTS and bot1 and bot1.has_method("trigger_team_swap"):
				bot1.trigger_team_swap("manual")

		# In 4-Player mode, Right Shift swaps Red team zones independently
		if event is InputEventKey and event.pressed and not event.echo:
			if game_mode == GameMode.LOCAL_4P and event.keycode == KEY_SHIFT and event.location == KEY_LOCATION_RIGHT:
				if bot1 and bot1.has_method("trigger_team_swap"):
					bot1.trigger_team_swap("manual")
			elif event.keycode == KEY_B:
				# Debug shortcut: Press 'B' to re-toss serve to current server
				_begin_serve(current_server, _match_generation)

func pause_game() -> void:
	if match_state == MatchState.MAIN_MENU or match_state == MatchState.CAMERA_TRANSITION or match_state == MatchState.MATCH_OVER:
		return
	if get_tree().paused:
		return
	get_tree().paused = true
	if pause_menu and pause_menu.has_method("open_menu"):
		pause_menu.open_menu()

func resume_game() -> void:
	if get_tree().paused:
		get_tree().paused = false
	if pause_menu and pause_menu.has_method("close_menu"):
		pause_menu.close_menu()

func _on_pause_restart_requested() -> void:
	resume_game()
	restart_match()

func _on_pause_main_menu_requested() -> void:
	resume_game()
	return_to_main_menu()

func _kill_camera_tween() -> void:
	if _camera_tween and _camera_tween.is_valid():
		_camera_tween.kill()
	_camera_tween = null

func enter_main_menu(instant: bool = false) -> void:
	resume_game()
	_match_generation += 1
	var gen: int = _match_generation
	_is_restarting = false
	_kill_camera_tween()

	if udp_controller and udp_controller.has_method("kill_python_process"):
		udp_controller.kill_python_process()

	if match_over_ui:
		match_over_ui.visible = false
	if controls_hud:
		controls_hud.visible = false
	if ready_prompt_label:
		ready_prompt_label.visible = false
	if ball and ball.has_method("reset_hidden"):
		ball.reset_hidden()
	if serve_drone and serve_drone.has_method("cancel"):
		serve_drone.cancel()
	if scoreboard_drones and scoreboard_drones.has_method("hide_immediately"):
		scoreboard_drones.hide_immediately()
	if combo_meter_left and combo_meter_left.has_method("reset_immediate"):
		combo_meter_left.reset_immediate()
	if combo_meter_right and combo_meter_right.has_method("reset_immediate"):
		combo_meter_right.reset_immediate()

	_set_all_players_input(false)
	_reset_all_players_for_match()

	if instant or not camera:
		if camera:
			camera.position.y = menu_camera_y
		match_state = MatchState.MAIN_MENU
		if main_menu and main_menu.has_method("set_interactive"):
			main_menu.set_interactive(true)
	else:
		match_state = MatchState.CAMERA_TRANSITION
		if main_menu and main_menu.has_method("set_interactive"):
			main_menu.set_interactive(false)
		_camera_tween = create_tween()
		_camera_tween.tween_property(camera, "position:y", menu_camera_y, camera_drop_duration * 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		await _camera_tween.finished
		if gen != _match_generation:
			return
		match_state = MatchState.MAIN_MENU
		if main_menu and main_menu.has_method("set_interactive"):
			main_menu.set_interactive(true)

func _on_main_menu_play_requested(mode_name: String = "vs_bots") -> void:
	if match_state != MatchState.MAIN_MENU:
		return

	if mode_name == "4p":
		apply_game_mode(GameMode.LOCAL_4P)
	else:
		apply_game_mode(GameMode.VS_BOTS)

	# Launch Python CV process for selected game mode (1 cam for vs_bots, 2 cams for 4p)
	if udp_controller and udp_controller.has_method("spawn_python_process"):
		udp_controller.spawn_python_process(mode_name)

	_match_generation += 1
	var gen: int = _match_generation
	match_state = MatchState.CAMERA_TRANSITION
	if main_menu and main_menu.has_method("set_interactive"):
		main_menu.set_interactive(false)

	if camera:
		_kill_camera_tween()
		_camera_tween = create_tween()
		_camera_tween.tween_property(camera, "position:y", court_camera_y, camera_drop_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		await _camera_tween.finished
		if gen != _match_generation:
			return

	if controls_hud:
		controls_hud.visible = true
	start_new_match()

func return_to_main_menu() -> void:
	if match_state == MatchState.MAIN_MENU or match_state == MatchState.CAMERA_TRANSITION:
		return

	if udp_controller and udp_controller.has_method("kill_python_process"):
		udp_controller.kill_python_process()

	_match_generation += 1
	var gen: int = _match_generation
	_is_restarting = false

	if match_over_ui:
		match_over_ui.visible = false
	if controls_hud:
		controls_hud.visible = false
	if ready_prompt_label:
		ready_prompt_label.visible = false
	if ball and ball.has_method("reset_hidden"):
		ball.reset_hidden()
	if serve_drone and serve_drone.has_method("cancel"):
		serve_drone.cancel()
	if combo_meter_left and combo_meter_left.has_method("reset_immediate"):
		combo_meter_left.reset_immediate()
	if combo_meter_right and combo_meter_right.has_method("reset_immediate"):
		combo_meter_right.reset_immediate()
	_set_all_players_input(false)

	if scoreboard_drones and scoreboard_drones.visible and scoreboard_drones.has_method("fly_away"):
		await scoreboard_drones.fly_away()
		if gen != _match_generation:
			return

	enter_main_menu(false)

func _get_all_characters() -> Array[CharacterBody2D]:
	var list: Array[CharacterBody2D] = []
	for child in get_children():
		if child is CharacterBody2D:
			list.append(child)
	return list

func _set_all_players_input(enabled: bool) -> void:
	for character in _get_all_characters():
		if character.has_method("set_input_enabled"):
			character.set_input_enabled(enabled)

func _reset_all_players_for_point() -> void:
	for character in _get_all_characters():
		if character.has_method("reset_for_point"):
			character.reset_for_point()

func _reset_all_players_for_match() -> void:
	for character in _get_all_characters():
		if character.has_method("reset_for_match"):
			character.reset_for_match()

func _set_all_players_ready_check(active: bool) -> void:
	for character in _get_all_characters():
		if character.has_method("set_ready_check_active"):
			character.set_ready_check_active(active)

func _wait_for_all_players_receive_stance(gen: int) -> bool:
	_set_all_players_ready_check(true)
	if ready_prompt_label:
		ready_prompt_label.visible = true

	while gen == _match_generation and match_state == MatchState.MATCH_INTRO:
		var human_count: int = 0
		var ready_count: int = 0
		for character in _get_all_characters():
			if "is_bot" in character and character.is_bot:
				continue
			human_count += 1
			if character.has_method("is_in_receive_stance") and character.is_in_receive_stance():
				ready_count += 1

		if ready_prompt_label:
			ready_prompt_label.text = "HOLD RECEIVE STANCE TO START!  (%d/%d READY)" % [ready_count, human_count]

		if human_count == 0 or ready_count == human_count:
			break

		await get_tree().process_frame

	_set_all_players_ready_check(false)
	if ready_prompt_label:
		ready_prompt_label.visible = false

	return gen == _match_generation and match_state == MatchState.MATCH_INTRO

func start_new_match() -> void:
	_match_generation += 1
	var gen: int = _match_generation
	_is_restarting = false

	match_state = MatchState.MATCH_INTRO
	left_score = 0
	right_score = 0
	current_server = initial_server

	if match_over_ui:
		match_over_ui.visible = false

	if ball and ball.has_method("reset_hidden"):
		ball.reset_hidden()
	if serve_drone and serve_drone.has_method("cancel"):
		serve_drone.cancel()
	if combo_meter_left and combo_meter_left.has_method("reset_immediate"):
		combo_meter_left.reset_immediate()
	if combo_meter_right and combo_meter_right.has_method("reset_immediate"):
		combo_meter_right.reset_immediate()

	_set_all_players_input(false)
	_reset_all_players_for_match()

	if show_intro_scoreboard and scoreboard_drones and scoreboard_drones.has_method("show_score"):
		await get_tree().create_timer(0.3).timeout
		if gen != _match_generation:
			return
		await scoreboard_drones.show_score(0, 0, "", false)
		if gen != _match_generation:
			return
	else:
		await get_tree().create_timer(0.6).timeout
		if gen != _match_generation:
			return

	var all_ready: bool = await _wait_for_all_players_receive_stance(gen)
	if not all_ready:
		return

	_begin_serve(current_server, gen)

func _begin_serve(serving_side: String, gen: int) -> void:
	if gen != _match_generation:
		return
	match_state = MatchState.SERVING
	current_server = serving_side
	_set_all_players_input(false)
	var released: bool = await serve_ball(serving_side)
	if not released or gen != _match_generation or match_state != MatchState.SERVING:
		return
	_set_all_players_input(true)

func get_back_player(side: String = "LEFT") -> CharacterBody2D:
	if side == "RIGHT":
		if bot1 and not bot1.is_in_front:
			return bot1
		if bot2 and not bot2.is_in_front:
			return bot2
		return bot2 if bot2 else bot1
	else:
		if player1 and not player1.is_in_front:
			return player1
		if player2 and not player2.is_in_front:
			return player2
		return player1 if player1 else player2

func serve_ball(serving_side: String = "LEFT") -> bool:
	# Reset the one-touch rule on serve for all players & bots
	for character in _get_all_characters():
		if character.has_method("reset_touch_rule"):
			character.reset_touch_rule()

	var target_player: CharacterBody2D = get_back_player(serving_side)
	if not ball or not target_player:
		return false

	var target_x: float = target_player.home_x if "home_x" in target_player else target_player.position.x
	var ground_lvl: float = target_player.ground_y if "ground_y" in target_player else target_player.position.y
	# Mirror release point depending on which team is serving
	var spawn_offset_x: float = -60.0 if serving_side == "LEFT" else 60.0
	var release_pos := Vector2(target_x + spawn_offset_x, -80.0)
	var target_pos := Vector2(target_x, ground_lvl - 15.0)

	if serve_drone and serve_drone.has_method("deliver_serve"):
		return await serve_drone.deliver_serve(ball, serving_side, release_pos, target_pos, 1.6)

	# Fallback if ServeDrone node is removed
	ball.global_position = release_pos
	ball.launch_to(target_pos, 1.6, false, "serve", "SERVE")
	return true

func _on_ball_hit_by_team(hitter_side: String, shot_type: String) -> void:
	if match_state == MatchState.SERVING and (hitter_side == "LEFT" or hitter_side == "RIGHT"):
		match_state = MatchState.RALLY

	if shot_type == "spike":
		if not combo_meter_left:
			combo_meter_left = get_node_or_null("ComboMeterLeft")
		if not combo_meter_right:
			combo_meter_right = get_node_or_null("ComboMeterRight")
		if hitter_side == "LEFT" and combo_meter_left and combo_meter_left.has_method("add_tier"):
			combo_meter_left.add_tier()
		elif hitter_side == "RIGHT" and combo_meter_right and combo_meter_right.has_method("add_tier"):
			combo_meter_right.add_tier()

func _on_ball_hit_ground(_landing_x: float, side: String) -> void:
	if match_state != MatchState.RALLY and match_state != MatchState.SERVING:
		return

	match_state = MatchState.POINT_SCORED
	var gen: int = _match_generation

	if combo_meter_left and combo_meter_left.has_method("reset_meter"):
		combo_meter_left.reset_meter(true)
	if combo_meter_right and combo_meter_right.has_method("reset_meter"):
		combo_meter_right.reset_meter(true)

	var scoring_side: String = ""
	var next_server: String = ""
	if side == "LEFT":
		# Ball hit Left floor -> Right team scores, Left team (loser) serves next
		right_score += 1
		scoring_side = "RIGHT"
		next_server = "LEFT"
	else:
		# Ball hit Right floor -> Left team scores, Right team (loser) serves next
		left_score += 1
		scoring_side = "LEFT"
		next_server = "RIGHT"

	score_changed.emit(left_score, right_score, scoring_side)

	# Pause player/bot actions while they jog back to home spots
	_set_all_players_input(false)
	_reset_all_players_for_point()

	var is_match_over: bool = (left_score >= win_score) or (right_score >= win_score)

	# Let the ball's ground impact animation play briefly before hiding
	await get_tree().create_timer(post_hit_ground_delay).timeout
	if gen != _match_generation:
		return

	if ball and ball.has_method("reset_hidden"):
		ball.reset_hidden()
	if serve_drone and serve_drone.has_method("cancel"):
		serve_drone.cancel()
	if combo_meter_left and combo_meter_left.has_method("reset_immediate"):
		combo_meter_left.reset_immediate()
	if combo_meter_right and combo_meter_right.has_method("reset_immediate"):
		combo_meter_right.reset_immediate()

	# Drop the 2-drone scoreboard to reveal the updated score
	if scoreboard_drones and scoreboard_drones.has_method("show_score"):
		await scoreboard_drones.show_score(left_score, right_score, scoring_side, is_match_over)
		if gen != _match_generation:
			return

	if is_match_over:
		_enter_match_over(scoring_side)
	else:
		await get_tree().create_timer(pre_serve_delay).timeout
		if gen != _match_generation:
			return
		_begin_serve(next_server, gen)

func _enter_match_over(winner_side: String) -> void:
	match_state = MatchState.MATCH_OVER
	match_won.emit(winner_side, left_score, right_score)

	if winner_label:
		if winner_side == "LEFT":
			winner_label.text = "BLUE TEAM WINS!"
			winner_label.add_theme_color_override("font_color", Color(0.58, 0.54, 1.0, 1.0))
		else:
			winner_label.text = "RED TEAM WINS!"
			winner_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.25, 1.0))

	if match_over_ui:
		match_over_ui.visible = true

func restart_match() -> void:
	if _is_restarting:
		return
	_is_restarting = true

	if match_over_ui:
		match_over_ui.visible = false

	if scoreboard_drones and scoreboard_drones.visible and scoreboard_drones.has_method("fly_away"):
		await scoreboard_drones.fly_away()

	match_restarted.emit()
	start_new_match()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if udp_controller and udp_controller.has_method("kill_python_process"):
			udp_controller.kill_python_process()
