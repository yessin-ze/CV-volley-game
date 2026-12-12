extends Node2D

const CritVFX = preload("res://crit_vfx.gd")
const BOT_SKINS: Array = [
	["res://sprites/bot_moon1.png", "res://sprites/bot_moon2.png"],
	["res://sprites/bot_mars.png", "res://sprites/bot_mars.png"],
	["res://sprites/bot_noosphere1.png", "res://sprites/bot_noosphere2.png"]
	
]

const LevelMusicScript = preload("res://level_music.gd")
var level_music: AudioStreamPlayer = null
# Per level: [move_speed_scale, reaction_delay_sec, tracking_error_px,
#             block_chance, spike_miss_chance, double_block_chance]
const BOT_DIFFICULTY: Array = [
	[0.82, 0.18, 20.0, 0.55, 0.13, 0.30],  # Moon
	[0.92, 0.13, 14.0, 0.62, 0.08, 0.40],  # Mars
	[1.00, 0.08,  8.0, 0.70, 0.04, 0.55],  # Noosphere
]
var _default_bot_stats: Dictionary = {}   # bot node -> its Inspector values (Earth)
var _default_double_block: float = 0.25

func _capture_default_bot_stats() -> void:
	_default_double_block = bot_double_block_chance
	for c in [bot1, bot2]:
		if c:
			_default_bot_stats[c] = [c.bot_move_speed_scale, c.bot_reaction_delay_sec,
					c.bot_tracking_error_px, c.bot_block_chance, c.bot_spike_miss_chance]

func _apply_bot_difficulty() -> void:
	var row: Array = []
	if _level_index >= 0 and game_mode == GameMode.VS_BOTS and not BOT_DIFFICULTY.is_empty():
		row = BOT_DIFFICULTY[mini(_level_index, BOT_DIFFICULTY.size() - 1)]
	for c in [bot1, bot2]:
		if not c:
			continue
		var s: Array = row if not row.is_empty() else _default_bot_stats.get(c, [])
		if s.size() < 5:
			continue
		c.bot_move_speed_scale = s[0]
		c.bot_reaction_delay_sec = s[1]
		c.bot_tracking_error_px = s[2]
		c.bot_block_chance = s[3]
		c.bot_spike_miss_chance = s[4]
	bot_double_block_chance = row[5] if not row.is_empty() else _default_double_block

enum MatchState {
	MAIN_MENU,
	CAMERA_TRANSITION,
	MATCH_INTRO,
	SERVING,
	RALLY,
	POINT_SCORED,
	MATCH_OVER,
	TUTORIAL
}


enum GameMode {
	VS_BOTS,
	LOCAL_4P
}

signal score_changed(left_score: int, right_score: int, scoring_side: String)
signal match_won(winner_side: String, left_score: int, right_score: int)
signal match_restarted

@export var alien_extra_hold_sec: float = 1.0  # extra time in space for the encounter
@export var win_score: int = 1
@export var start_on_main_menu: bool = true
@export var default_game_mode: GameMode = GameMode.VS_BOTS
@export var menu_camera_y: float = -572.0
@export var court_camera_y: float = 0.0
@export var camera_drop_duration: float = 1.05
@export var show_intro_scoreboard: bool = true
@export var initial_server: String = "LEFT" # "LEFT" or "RIGHT"
@export var post_hit_ground_delay: float = 0.45
@export var pre_serve_delay: float = 0.35

@export var space_camera_y: float = -1740.0
@export var space_rise_sec: float = 1.3
@export var space_hold_sec: float = 2.2    # total time up in space
@export var space_reveal_sec: float = 1.0  # fade-in of the new backgrounds (keep <= hold)
@export var space_fall_sec: float = 1.4

@export_group("Crit & Double Sync")
@export var sync_window_ms: int = 400
@export var crit_speed_multiplier: float = 2.0
@export var crit_hitstop_sec: float = 0.35
@export var post_contact_grace_ms: int = 200
@export var bot_double_block_chance: float = 0.25
@export var crit_slowmo_time_scale: float = 0.15
@export var crit_slowmo_duration_sec: float = 0.75
@export var crit_time_restore_sec: float = 0.15
@export var crit_camera_zoom: Vector2 = Vector2(1.45, 1.45)
@export var crit_bg_dim_color: Color = Color(0.32, 0.34, 0.45, 1.0)
@export var crit_letterbox_height: float = 95.0
@export var crit_shake_strength: float = 18.0
@export var clash_shake_strength: float = 12.0

@onready var camera: Camera2D = $Camera2D
@onready var background: Sprite2D = get_node_or_null("Background")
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
@onready var impact_frames: CanvasLayer = get_node_or_null("ImpactFrames")
@onready var letterbox_layer: CanvasLayer = get_node_or_null("LetterboxLayer")
@onready var letterbox_top: ColorRect = get_node_or_null("LetterboxLayer/TopBar")
@onready var letterbox_bottom: ColorRect = get_node_or_null("LetterboxLayer/BottomBar")
@onready var udp_controller: Node = get_node_or_null("UDPController") if get_node_or_null("UDPController") else get_node_or_null("CVInputManager")


var _bot_default_atlas: Dictionary = {}
var match_state: MatchState = MatchState.MAIN_MENU
var game_mode: GameMode = GameMode.VS_BOTS
var left_score: int = 0
var right_score: int = 0
var current_server: String = "LEFT"
var _match_generation: int = 0
var _is_restarting: bool = false
var _camera_tween: Tween = null
var _last_spike_ms: Dictionary = {1: -1, 2: -1, 3: -1, 4: -1}
var _last_block_ms: Dictionary = {1: -1, 2: -1, 3: -1, 4: -1}
var _last_normal_spike_contact_ms: int = -1
var _last_normal_spike_side: String = ""
var _last_normal_spike_rally_id: int = -1
var _crit_cinematic_id: int = 0
var _crit_cinematic_active: bool = false
var _shake_strength: float = 0.0
var _shake_decay: float = 48.0
var _time_restore_tween: Tween = null
var _bg_dim_tween: Tween = null
var _letterbox_tween: Tween = null
const TUTORIAL_CV_MODE := "2p"  # all 4 slots can join; change if the booth has fewer cameras
var tutorial: TutorialController = null
var _tutorial_prompt: String = ""
var _tutorial_progress: String = ""
var _tutorial_skip_button: Button = null
# Each entry = the nodes (children of Background) revealed for that level, bottom to top
const LEVEL_NODE_NAMES:Array = [
	["MoonBackground", "MoonTransition"],
	["MarsBackground", "MarsTransition"],
	["NoosphereBackground", "NoosphereTransition"]]
var _level_index: int = -1
var _reveal_tween: Tween = null

func _process(delta: float) -> void:
	if _shake_strength > 0.1 and camera and is_instance_valid(camera):
		camera.offset = Vector2(
			randf_range(-_shake_strength, _shake_strength),
			randf_range(-_shake_strength, _shake_strength)
		)
		var unscaled_delta: float = delta / maxf(Engine.time_scale, 0.05)
		_shake_strength = maxf(0.0, _shake_strength - _shake_decay * unscaled_delta)
		if _shake_strength <= 0.1:
			_shake_strength = 0.0
			camera.offset = Vector2.ZERO

func trigger_screen_shake(strength: float) -> void:
	_shake_strength = maxf(_shake_strength, strength)

func _exit_tree() -> void:
	Engine.time_scale = 1.0

func _ready() -> void:
	Sfx.attach(ball, _get_all_characters(), serve_drone)
	score_changed.connect(func(_l, _r, _s) -> void: Sfx.play("scored"))
	level_music = LevelMusicScript.new()	
	add_child(level_music)
	level_music.play_level(-1)
	_capture_default_bot_skins()
	var t := TutorialController.new()
	add_child(t)
	t.prompt_changed.connect(func(txt, hint): print("PROMPT: ", txt, " hint=", hint))
	t.progress_changed.connect(func(d, n): print("PROGRESS ", d, "/", n))
	t.finished.connect(func(s): print("TUTORIAL DONE skipped=", s))
	t.start([$Player1, $Player2, $bot, $bot2])
	for p in [$Player1, $Player2, $bot, $bot2]:
		p.action_started.connect(func(id, a): print("ACTION ", id, " ", a))
		p.ball_contacted.connect(func(id, t): print("CONTACT ", id, " ", t))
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
	_reset_letterbox_immediate()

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
	if match_state == MatchState.TUTORIAL:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			skip_tutorial()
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
			elif event.keycode == KEY_S:
				# Debug shortcut: Press 'S' to jump to S rank for testing
				if not combo_meter_left:
					combo_meter_left = get_node_or_null("ComboMeterLeft")
				if combo_meter_left and combo_meter_left.has_method("set_tier"):
					combo_meter_left.set_tier(ComboMeter.Tier.S)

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
	_cancel_crit_cinematic()
	_set_menu_ui_visible(true)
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
	_reset_letterbox_immediate()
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
	reset_sync_tracking()

	if instant or not camera:
		if camera:
			camera.position.y = menu_camera_y
		_reset_level()     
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
		_reset_level()  
		match_state = MatchState.MAIN_MENU
		if main_menu and main_menu.has_method("set_interactive"):
			main_menu.set_interactive(true)
func start_tutorial() -> void:
	_cancel_crit_cinematic()
	_match_generation += 1
	var gen: int = _match_generation
	match_state = MatchState.TUTORIAL

	if ball and ball.has_method("reset_hidden"):
		ball.reset_hidden()
	_set_all_players_input(false)
	_reset_all_players_for_match()
	reset_sync_tracking()

	if ready_prompt_label:
		ready_prompt_label.visible = true
	_make_tutorial_skip_button()

	tutorial = TutorialController.new()
	add_child(tutorial)
	tutorial.prompt_changed.connect(_on_tutorial_prompt)
	tutorial.progress_changed.connect(_on_tutorial_progress)
	tutorial.finished.connect(_on_tutorial_finished.bind(gen))
	tutorial.start(_get_all_characters())

func _on_tutorial_prompt(text: String, _is_hint: bool) -> void:
	_tutorial_prompt = text
	_refresh_tutorial_label()

func _on_tutorial_progress(done: int, total: int) -> void:
	_tutorial_progress = "(%d/%d)" % [done, total]
	_refresh_tutorial_label()

func _refresh_tutorial_label() -> void:
	if ready_prompt_label:
		ready_prompt_label.text = "%s  %s" % [_tutorial_prompt, _tutorial_progress]

func _on_tutorial_finished(_was_skipped: bool, gen: int) -> void:
	if gen != _match_generation or match_state != MatchState.TUTORIAL:
		return
	return_to_main_menu()

func skip_tutorial() -> void:
	if match_state == MatchState.TUTORIAL and tutorial:
		tutorial.skip()  # emits finished -> _on_tutorial_finished -> menu

func _stop_tutorial() -> void:
	if tutorial and is_instance_valid(tutorial):
		tutorial.stop()  # restores is_bot on every player
		tutorial.queue_free()
	tutorial = null
	if _tutorial_skip_button and is_instance_valid(_tutorial_skip_button):
		_tutorial_skip_button.queue_free()
	_tutorial_skip_button = null
	_tutorial_prompt = ""
	_tutorial_progress = ""
	if ready_prompt_label:
		ready_prompt_label.visible = false

func _make_tutorial_skip_button() -> void:
	if not controls_hud:
		return
	var b := Button.new()
	b.text = "SKIP  [ESC]"
	b.focus_mode = Control.FOCUS_NONE  # so Space/Enter can't trigger it by accident
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.offset_left = -150.0
	b.offset_right = -14.0
	b.offset_top = 14.0
	b.offset_bottom = 46.0
	b.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(skip_tutorial)
	controls_hud.add_child(b)
	_tutorial_skip_button = b

func _on_main_menu_play_requested(mode_name: String = "vs_bots") -> void:
	if match_state != MatchState.MAIN_MENU:
		return

	var is_tutorial: bool = (mode_name == "tutorial")
	if is_tutorial:
		apply_game_mode(GameMode.LOCAL_4P)
		mode_name = TUTORIAL_CV_MODE
	elif mode_name == "4p":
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
	if is_tutorial:
		start_tutorial()
	else:
		start_new_match()
func return_to_main_menu() -> void:
	if match_state == MatchState.MAIN_MENU or match_state == MatchState.CAMERA_TRANSITION:
		return

	_cancel_crit_cinematic()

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
	_reset_letterbox_immediate()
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
	_reset_letterbox_immediate()

	return gen == _match_generation and match_state == MatchState.MATCH_INTRO

func start_new_match() -> void:
	_cancel_crit_cinematic()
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
	reset_sync_tracking()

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
	_cancel_crit_cinematic()
	reset_sync_tracking()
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

func _normalize_team_id(team_id: Variant) -> String:
	if typeof(team_id) == TYPE_INT:
		return "LEFT" if int(team_id) == 0 else "RIGHT"
	var s: String = str(team_id).strip_edges().to_upper()
	if s == "LEFT" or s == "0":
		return "LEFT"
	if s == "RIGHT" or s == "1":
		return "RIGHT"
	return s

func _get_team_player_ids(team_id: String) -> Array[int]:
	if team_id == "LEFT":
		return [1, 2]
	return [3, 4]

func _get_player_by_id(pid: int) -> CharacterBody2D:
	for character in _get_all_characters():
		if "player_id" in character and character.player_id == pid:
			return character
	return null

func _get_team_meter(team_id: String) -> Node2D:
	if team_id == "LEFT":
		if not combo_meter_left:
			combo_meter_left = get_node_or_null("ComboMeterLeft")
		return combo_meter_left
	if not combo_meter_right:
		combo_meter_right = get_node_or_null("ComboMeterRight")
	return combo_meter_right

func reset_sync_tracking() -> void:
	for pid in [1, 2, 3, 4]:
		_last_spike_ms[pid] = -1
		_last_block_ms[pid] = -1
	_last_normal_spike_contact_ms = -1
	_last_normal_spike_side = ""
	_last_normal_spike_rally_id = -1

func is_crit_meter_full(team_id: Variant) -> bool:
	var side: String = _normalize_team_id(team_id)
	var meter: Node2D = _get_team_meter(side)
	if not meter or not ("current_tier" in meter):
		return false
	return meter.current_tier >= ComboMeter.Tier.S

func consume_crit_meter(team_id: Variant) -> void:
	var side: String = _normalize_team_id(team_id)
	var meter: Node2D = _get_team_meter(side)
	if meter and meter.has_method("reset_meter"):
		meter.reset_meter(true)

func is_double_spike_ready(team_id: Variant) -> bool:
	var side: String = _normalize_team_id(team_id)
	if not is_crit_meter_full(side):
		return false
	var ids: Array[int] = _get_team_player_ids(side)
	var p_a: CharacterBody2D = _get_player_by_id(ids[0])
	var p_b: CharacterBody2D = _get_player_by_id(ids[1])
	if p_a and p_b and ("current_action" in p_a) and ("current_action" in p_b):
		if p_a.current_action == "spike" and p_b.current_action == "spike":
			return true
	var t1: int = int(_last_spike_ms.get(ids[0], -1))
	var t2: int = int(_last_spike_ms.get(ids[1], -1))
	if t1 < 0 or t2 < 0:
		return false
	var now_ms: int = Time.get_ticks_msec()
	if abs(t1 - t2) > sync_window_ms:
		return false
	return (now_ms - maxi(t1, t2)) <= sync_window_ms

func is_double_block_active(team_id: Variant) -> bool:
	var side: String = _normalize_team_id(team_id)
	var ids: Array[int] = _get_team_player_ids(side)
	var p_a: CharacterBody2D = _get_player_by_id(ids[0])
	var p_b: CharacterBody2D = _get_player_by_id(ids[1])
	if p_a and p_b and ("current_action" in p_a) and ("current_action" in p_b):
		if p_a.current_action == "block" and p_b.current_action == "block":
			return true
	var t1: int = int(_last_block_ms.get(ids[0], -1))
	var t2: int = int(_last_block_ms.get(ids[1], -1))
	if t1 < 0 or t2 < 0:
		return false
	var now_ms: int = Time.get_ticks_msec()
	if abs(t1 - t2) > sync_window_ms:
		return false
	return (now_ms - maxi(t1, t2)) <= sync_window_ms

func record_normal_spike_contact(team_id: String, rally_id_val: int) -> void:
	_last_normal_spike_contact_ms = Time.get_ticks_msec()
	_last_normal_spike_side = _normalize_team_id(team_id)
	_last_normal_spike_rally_id = rally_id_val

func register_player_action(player_id: int, action_name: String, allow_bot_echo: bool = true) -> void:
	var now_ms: int = Time.get_ticks_msec()
	var team_id: String = "LEFT" if (player_id == 1 or player_id == 2) else "RIGHT"

	if action_name == "spike":
		_last_spike_ms[player_id] = now_ms

		# 2v2 vs. Bots: if human spikes while crit meter is full, bot teammate echoes spike registration
		if allow_bot_echo:
			var actor: CharacterBody2D = _get_player_by_id(player_id)
			if actor and not ("is_bot" in actor and actor.is_bot) and is_crit_meter_full(team_id):
				if actor.has_method("find_teammate"):
					actor.find_teammate()
				var mate: CharacterBody2D = actor.teammate if ("teammate" in actor) else null
				if mate and is_instance_valid(mate) and ("is_bot" in mate) and mate.is_bot and ("player_id" in mate):
					_last_spike_ms[mate.player_id] = now_ms

		# Post-contact grace window: retroactively ignite ball if teammate spikes within post_contact_grace_ms
		if ball and is_instance_valid(ball) and ("is_active" in ball) and ball.is_active:
			if not ("is_crit_shot" in ball and ball.is_crit_shot):
				if ("last_shot_type" in ball) and ball.last_shot_type == "spike" and ("last_hitter_side" in ball) and ball.last_hitter_side == team_id:
					if ("rally_id" in ball) and ball.rally_id == _last_normal_spike_rally_id and _last_normal_spike_side == team_id:
						if _last_normal_spike_contact_ms > 0 and (now_ms - _last_normal_spike_contact_ms) <= post_contact_grace_ms:
							if is_double_spike_ready(team_id):
								consume_crit_meter(team_id)
								_last_normal_spike_contact_ms = -1
								var mate_actor: CharacterBody2D = _get_player_by_id(player_id)
								var spiker_node: CharacterBody2D = null
								if mate_actor:
									if mate_actor.has_method("find_teammate"):
										mate_actor.find_teammate()
									spiker_node = mate_actor.teammate if ("teammate" in mate_actor) else null
								perform_crit_cinematic(team_id, spiker_node, ball, true, Vector2.ZERO)

	elif action_name == "block":
		_last_block_ms[player_id] = now_ms

func _cancel_crit_cinematic() -> void:
	_crit_cinematic_id += 1
	_crit_cinematic_active = false
	if _time_restore_tween and _time_restore_tween.is_valid():
		_time_restore_tween.kill()
	_time_restore_tween = null
	if _bg_dim_tween and _bg_dim_tween.is_valid():
		_bg_dim_tween.kill()
	_bg_dim_tween = null
	if background and is_instance_valid(background):
		background.modulate = Color.WHITE
	_reset_letterbox_immediate()
	Engine.time_scale = 1.0
	_shake_strength = 0.0
	if impact_frames and impact_frames.has_method("clear_immediate"):
		impact_frames.clear_immediate()
	if camera and is_instance_valid(camera):
		camera.offset = Vector2.ZERO
		if match_state != MatchState.MAIN_MENU and match_state != MatchState.CAMERA_TRANSITION:
			camera.zoom = Vector2.ONE
			camera.position = Vector2(0.0, court_camera_y)
	for character in _get_all_characters():
		if "is_in_crit_cinematic" in character:
			character.is_in_crit_cinematic = false

func _reset_letterbox_immediate() -> void:
	if _letterbox_tween and _letterbox_tween.is_valid():
		_letterbox_tween.kill()
	_letterbox_tween = null
	if letterbox_top and is_instance_valid(letterbox_top):
		letterbox_top.offset_top = 0.0
		letterbox_top.offset_bottom = 0.0
	if letterbox_bottom and is_instance_valid(letterbox_bottom):
		letterbox_bottom.offset_top = 0.0
		letterbox_bottom.offset_bottom = 0.0
	if letterbox_layer and is_instance_valid(letterbox_layer):
		letterbox_layer.visible = false

func _show_letterbox(duration: float = 0.2) -> void:
	if not letterbox_layer or not letterbox_top or not letterbox_bottom:
		return
	if _letterbox_tween and _letterbox_tween.is_valid():
		_letterbox_tween.kill()
	letterbox_top.offset_bottom = 0.0
	letterbox_bottom.offset_top = 0.0
	letterbox_layer.visible = true
	_letterbox_tween = create_tween().set_parallel(true)
	_letterbox_tween.set_ignore_time_scale(true)
	_letterbox_tween.tween_property(letterbox_top, "offset_bottom", crit_letterbox_height, maxf(duration, 0.05)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_letterbox_tween.tween_property(letterbox_bottom, "offset_top", -crit_letterbox_height, maxf(duration, 0.05)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _hide_letterbox(duration: float = 0.25) -> void:
	if not letterbox_layer or not letterbox_top or not letterbox_bottom:
		return
	if _letterbox_tween and _letterbox_tween.is_valid():
		_letterbox_tween.kill()
	_letterbox_tween = create_tween().set_parallel(true)
	_letterbox_tween.set_ignore_time_scale(true)
	_letterbox_tween.tween_property(letterbox_top, "offset_bottom", 0.0, maxf(duration, 0.05)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_letterbox_tween.tween_property(letterbox_bottom, "offset_top", 0.0, maxf(duration, 0.05)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_letterbox_tween.finished.connect(func():
		if is_instance_valid(letterbox_layer):
			letterbox_layer.visible = false
	)

func on_double_block_clash(clash_pos: Vector2) -> void:
	Sfx.play("critclash")
	# Explosive opposing spark burst + shockwave + 2-frame impact flash + medium camera shake
	CritVFX.spawn_radial_burst(
		self,
		clash_pos,
		Color(0.55, 0.95, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.0),
		34,
		150.0,
		380.0,
		1.0
	)
	CritVFX.spawn_shockwave_ring(self, clash_pos, Color(0.65, 0.95, 1.0, 0.95), 110.0, 0.25)
	trigger_screen_shake(clash_shake_strength)
	if impact_frames and impact_frames.has_method("play_clash_flash"):
		impact_frames.play_clash_flash()

func perform_crit_cinematic(team_id: String, spiker: CharacterBody2D, ball_node: Area2D, is_retroactive: bool = false, target_pos: Vector2 = Vector2.ZERO) -> void:
	if _crit_cinematic_active or not ball_node or not is_instance_valid(ball_node):
		return
	var side: String = _normalize_team_id(team_id)
	_crit_cinematic_id += 1
	var my_id: int = _crit_cinematic_id
	var gen: int = _match_generation
	Sfx.play("critcharge")
	var saved_rally_id: int = ball_node.rally_id if ("rally_id" in ball_node) else 0
	_crit_cinematic_active = true

	if _time_restore_tween and _time_restore_tween.is_valid():
		_time_restore_tween.kill()
	_time_restore_tween = null
	if _bg_dim_tween and _bg_dim_tween.is_valid():
		_bg_dim_tween.kill()
	_bg_dim_tween = null
	if background and is_instance_valid(background):
		background.modulate = Color.WHITE
	_reset_letterbox_immediate()

	var ids: Array[int] = _get_team_player_ids(side)
	if not spiker or not is_instance_valid(spiker):
		spiker = _get_player_by_id(ids[0])
	var mate: CharacterBody2D = null
	if spiker and is_instance_valid(spiker):
		if spiker.has_method("find_teammate"):
			spiker.find_teammate()
		mate = spiker.teammate if ("teammate" in spiker) else null
	if not mate or not is_instance_valid(mate):
		var other_id: int = ids[1] if (spiker and "player_id" in spiker and spiker.player_id == ids[0]) else ids[0]
		mate = _get_player_by_id(other_id)

	var saved_velocity: Vector2 = ball_node.velocity
	ball_node.is_active = false
	ball_node.velocity = Vector2.ZERO
	if ball_node.has_method("play_crit_charge_vfx"):
		ball_node.play_crit_charge_vfx(crit_slowmo_duration_sec)

	# 1. Crit Charge / Ignition Burst at contact point (high speed_scale so particles stay punchy in slow-mo)
	var slow_scale: float = clampf(crit_slowmo_time_scale, 0.05, 1.0)
	CritVFX.spawn_radial_burst(
		self,
		ball_node.global_position,
		Color(1.0, 0.95, 0.45, 1.0),
		Color(1.0, 0.3, 0.05, 0.0),
		28,
		110.0,
		290.0,
		1.0 / slow_scale
	)
	CritVFX.spawn_shockwave_ring(self, ball_node.global_position, Color(1.0, 0.85, 0.3, 0.95), 95.0, 0.35)

	# 2. Slow down time for the cinematic double-spike wind-up, dim the background, & slide in letterbox bars
	Engine.time_scale = slow_scale
	_show_letterbox(minf(crit_slowmo_duration_sec * 0.35, 0.22))
	if background and is_instance_valid(background):
		if _bg_dim_tween and _bg_dim_tween.is_valid():
			_bg_dim_tween.kill()
		_bg_dim_tween = create_tween()
		_bg_dim_tween.set_ignore_time_scale(true)
		_bg_dim_tween.tween_property(background, "modulate", crit_bg_dim_color, minf(crit_slowmo_duration_sec * 0.4, 0.25)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	# 3. Hold spiker airborne at the ball & have teammate jump to join them
	if spiker and is_instance_valid(spiker) and spiker.has_method("start_crit_hold"):
		spiker.start_crit_hold()

	if mate and is_instance_valid(mate) and mate.has_method("start_crit_join"):
		var offset_x: float = -28.0 if side == "LEFT" else 28.0
		var join_x: float = ball_node.global_position.x + offset_x
		if side == "LEFT":
			join_x = clampf(join_x, -460.0, -35.0)
		else:
			join_x = clampf(join_x, 35.0, 460.0)
		var ground_ref: float = mate.ground_y if ("ground_y" in mate) else 179.0
		var join_y: float = minf(ball_node.global_position.y + 12.0, ground_ref - 40.0)
		mate.start_crit_join(Vector2(join_x, join_y), crit_slowmo_duration_sec * 0.65)

	# 4. Zoom Camera2D in toward the spiker & ball using ignore_time_scale
	if camera and is_instance_valid(camera):
		_kill_camera_tween()
		var focus_base: Vector2 = ball_node.global_position
		if spiker and is_instance_valid(spiker):
			focus_base = (spiker.global_position + ball_node.global_position) * 0.5
		var focus_pos := Vector2(clampf(focus_base.x, -210.0, 210.0), clampf(focus_base.y, -90.0, 45.0))
		_camera_tween = create_tween().set_parallel(true)
		_camera_tween.set_ignore_time_scale(true)
		_camera_tween.tween_property(camera, "zoom", crit_camera_zoom, crit_slowmo_duration_sec * 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_camera_tween.tween_property(camera, "position", focus_pos, crit_slowmo_duration_sec * 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 5. Wait in real-time (ignore_time_scale = true) for slow-mo wind-up
	if crit_slowmo_duration_sec > 0.0 and get_tree():
		await get_tree().create_timer(crit_slowmo_duration_sec, false, false, true).timeout

	if my_id != _crit_cinematic_id or gen != _match_generation:
		return

	# 6. Anime-Style Impact Frames right at launch!
	if impact_frames and impact_frames.has_method("play_crit_sequence"):
		await impact_frames.play_crit_sequence()

	if my_id != _crit_cinematic_id or gen != _match_generation:
		return

	# 7. Snappy ramp back to Engine.time_scale = 1.0 + Screen Shake + Camera Zoom-out
	_crit_cinematic_active = false
	if crit_time_restore_sec > 0.0:
		_time_restore_tween = create_tween()
		_time_restore_tween.set_ignore_time_scale(true)
		_time_restore_tween.tween_method(func(val: float): Engine.time_scale = val, Engine.time_scale, 1.0, crit_time_restore_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		Engine.time_scale = 1.0

	trigger_screen_shake(crit_shake_strength)

	if is_instance_valid(ball_node):
		CritVFX.spawn_radial_burst(
			self,
			ball_node.global_position,
			Color(1.0, 1.0, 0.7, 1.0),
			Color(1.0, 0.35, 0.05, 0.0),
			32,
			180.0,
			420.0,
			1.0
		)
		CritVFX.spawn_shockwave_ring(self, ball_node.global_position, Color(1.0, 0.9, 0.45, 0.95), 130.0, 0.28)

	if camera and is_instance_valid(camera):
		_kill_camera_tween()
		_camera_tween = create_tween().set_parallel(true)
		_camera_tween.set_ignore_time_scale(true)
		_camera_tween.tween_property(camera, "zoom", Vector2.ONE, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_camera_tween.tween_property(camera, "position", Vector2(0.0, court_camera_y), 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if background and is_instance_valid(background):
		if _bg_dim_tween and _bg_dim_tween.is_valid():
			_bg_dim_tween.kill()
		_bg_dim_tween = create_tween()
		_bg_dim_tween.set_ignore_time_scale(true)
		_bg_dim_tween.tween_property(background, "modulate", Color.WHITE, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hide_letterbox(0.3)

	if spiker and is_instance_valid(spiker) and spiker.has_method("end_crit_hold"):
		spiker.end_crit_hold()
	if mate and is_instance_valid(mate) and mate.has_method("finish_crit_join"):
		mate.finish_crit_join()

	if not is_instance_valid(ball_node) or (("rally_id" in ball_node) and ball_node.rally_id != saved_rally_id):
		return

	# 8. Both players fire the Crit Shot at 2x speed!
	if is_retroactive:
		ball_node.velocity = saved_velocity
		if ball_node.has_method("ignite_crit_shot"):
			ball_node.ignite_crit_shot(crit_speed_multiplier, 0.0)
	else:
		var launch_target: Vector2 = target_pos
		if launch_target == Vector2.ZERO:
			var tx: float = 280.0 if side == "LEFT" else -280.0
			var gy: float = spiker.ground_y if (spiker and "ground_y" in spiker) else 181.0
			launch_target = Vector2(tx, gy)
		ball_node.launch_to(launch_target, 0.9 / maxf(crit_speed_multiplier, 0.1), true, "spike", side)
		if spiker and is_instance_valid(spiker) and spiker.has_method("trigger_team_swap"):
			spiker.trigger_team_swap("spike")

func _on_ball_hit_by_team(hitter_side: String, _shot_type: String) -> void:
	if match_state == MatchState.SERVING and (hitter_side == "LEFT" or hitter_side == "RIGHT"):
		match_state = MatchState.RALLY

	if hitter_side != "LEFT" and hitter_side != "RIGHT":
		return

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
	_cancel_crit_cinematic()
	reset_sync_tracking()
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

	# Level up: any win in 4P, only a Blue win vs bots
	if game_mode == GameMode.LOCAL_4P or winner_side == "LEFT":
		var gen: int = _match_generation
		await _advance_level_with_space_transition(gen)
		if gen != _match_generation:
			return
	if game_mode == GameMode.VS_BOTS and winner_side != "LEFT":
		Sfx.play("failure")
	else:
		Sfx.play("victory")
	if match_over_ui:
		match_over_ui.visible = true

func restart_match() -> void:
	if _is_restarting:
		
		return
	_is_restarting = true
	_is_restarting = true
	_kill_camera_tween()
	if camera:
		camera.position.y = court_camera_y
	_set_menu_ui_visible(true)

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
func _set_menu_ui_visible(v: bool) -> void:
	if not main_menu:
		return
	for n in ["MenuRoot", "CloudsLayer"]:
		var item := main_menu.get_node_or_null(n) as CanvasItem
		if item:
			item.visible = v
func _get_level_nodes(i: int) -> Array[CanvasItem]:
	var out: Array[CanvasItem] = []
	if not background or i < 0 or i >= LEVEL_NODE_NAMES.size():
		return out
	for n in LEVEL_NODE_NAMES[i]:
		var node := background.get_node_or_null(NodePath(n)) as CanvasItem
		if node:
			out.append(node)
	return out

func _prepare_level_nodes() -> void:
	# Only hide them. Position, scale and layering stay exactly as set in the editor.
	for i in LEVEL_NODE_NAMES.size():
		for node in _get_level_nodes(i):
			node.visible = false
			node.modulate.a = 1.0

func _reset_level() -> void:
	
	_level_index = -1
	if _reveal_tween and _reveal_tween.is_valid():
		_reveal_tween.kill()
	_reveal_tween = null
	_prepare_level_nodes()
	_apply_bot_skins()
	var rescue_node: Node = background.get_node_or_null("RescueShip") if background else null
	if rescue_node and rescue_node.has_method("reset"):
		rescue_node.reset()
	if level_music:
		level_music.play_level(-1)

func _advance_level_with_space_transition(gen: int) -> void:
	var next: int = _level_index + 1
	if next >= LEVEL_NODE_NAMES.size() or not camera:
		return

	# 1. menu UI off, 2. camera flies up to space
	_set_menu_ui_visible(false)
	_kill_camera_tween()
	Sfx.play("woosh")
	_camera_tween = create_tween()
	_camera_tween.tween_property(camera, "position:y", space_camera_y, space_rise_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await _camera_tween.finished
	if gen != _match_generation:
		_set_menu_ui_visible(true)
		return

	# 3. up in space: both moon nodes appear over the old background and old strip
	_level_index = next
	if level_music:
		level_music.play_level(_level_index)
	_apply_bot_skins()
	for node in _get_level_nodes(next):
		node.visible = true
	var hold: float = space_hold_sec
	if next == 1:  # Moon -> Mars: the alien saucer buzzes the astronaut
		var ship: Node = background.get_node_or_null("AlienShip") if background else null
		var astro: Node2D = background.get_node_or_null("Astronaut") if background else null
		if ship and astro and ship.has_method("fly_past"):
			ship.fly_past(astro)
			hold += alien_extra_hold_sec
	elif next == 2:  # Mars -> Noosphere: the alien comes back for the astronaut
		var rescue: Node = background.get_node_or_null("RescueShip") if background else null
		var astro2: Node2D = background.get_node_or_null("Astronaut") if background else null
		if rescue and astro2 and rescue.has_method("rescue"):
			var dur: float = rescue.rescue(astro2)
			hold = maxf(hold, dur + 0.2)
	await get_tree().create_timer(hold).timeout
	if gen != _match_generation:
		_set_menu_ui_visible(true)
		return

	# 4. camera drops onto the new scene
	Sfx.play("woosh")
	_camera_tween = create_tween()
	_camera_tween.tween_property(camera, "position:y", court_camera_y, space_fall_sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await _camera_tween.finished
	_set_menu_ui_visible(true)

func _capture_default_bot_skins() -> void:
	for c in [bot1, bot2]:
		if not c:
			continue
		var sprite: AnimatedSprite2D = c.get_node_or_null("AnimatedSprite2D")
		if not sprite or not sprite.sprite_frames:
			continue
		var frames: SpriteFrames = sprite.sprite_frames
		var names := frames.get_animation_names()
		if names.size() > 0 and frames.get_frame_count(names[0]) > 0:
			var t := frames.get_frame_texture(names[0], 0) as AtlasTexture
			if t:
				_bot_default_atlas[c] = t.atlas

func _set_character_atlas(c: CharacterBody2D, tex: Texture2D) -> void:
	var sprite: AnimatedSprite2D = c.get_node_or_null("AnimatedSprite2D")
	if not sprite or not sprite.sprite_frames:
		return
	var frames: SpriteFrames = sprite.sprite_frames
	for anim_name in frames.get_animation_names():
		for i in frames.get_frame_count(anim_name):
			var t := frames.get_frame_texture(anim_name, i) as AtlasTexture
			if t:
				t.atlas = tex

func _apply_bot_skins() -> void:
	var chars: Array = [bot1, bot2]
	for i in chars.size():
		var c: CharacterBody2D = chars[i]
		if not c:
			continue
		var tex: Texture2D = _bot_default_atlas.get(c, null)
		if _level_index >= 0 and game_mode == GameMode.VS_BOTS and not BOT_SKINS.is_empty():
			var row: Array = BOT_SKINS[mini(_level_index, BOT_SKINS.size() - 1)]
			tex = load(row[i]) as Texture2D
		if tex:
			_set_character_atlas(c, tex)
