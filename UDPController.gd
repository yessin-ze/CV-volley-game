class_name UDPController
extends Node2D

## Signal emitted when the Python CV process status changes
signal cv_process_started(pid: int, mode: String)
signal cv_process_stopped()
signal cv_client_connected()
signal cv_client_disconnected()

# ==============================================================================
# UDP Network Settings
# ==============================================================================
@export_group("UDP Network")
@export var udp_port: int = 4242
@export var bind_address: String = "*" # "*" listens on all interfaces (localhost + LAN)
@export var debug_logging: bool = false # Prints pose changes to Godot console for easy testing

# ==============================================================================
# Python Process Management Settings
# ==============================================================================
@export_group("Python Process Management")
@export var auto_manage_python: bool = true
@export var python_script_path: String = "res://CV_for_volley-game/cv_control_test.py"
@export var python_executable_override: String = "" # Custom python binary path (optional)
@export var auto_spawn_on_ready: bool = false

# ==============================================================================
# Player References
# ==============================================================================
# Assign Player 1..4 nodes in Inspector (auto-finds ../Player1, ../Player2, ../bot, ../bot2 if left empty)
@export_group("Players")
@export var player_1: Node
@export var player_2: Node
@export var player_3: Node
@export var player_4: Node

# ==============================================================================
# Internal State
# ==============================================================================
var udp := PacketPeerUDP.new()
var is_cv_connected: bool = false
var _last_packet_time_ms: int = 0
var python_pid: int = -1
var current_mode: String = ""

# Track previous frame's state per player for rising-edge trigger detection
var _prev_states := {
	"P1": "IDLE",
	"P2": "IDLE",
	"P3": "IDLE",
	"P4": "IDLE"
}

func _ready() -> void:
	_ensure_player_refs()

	var err := udp.bind(udp_port, bind_address)
	if err != OK:
		push_error("[UDPController] Failed to bind UDP port %d on %s (Error: %d)" % [udp_port, bind_address, err])
	else:
		print("[UDPController] Listening for CV pose packets on %s:%d" % [bind_address, udp_port])

	# Auto-connect to MainMenu play_requested signal if MainMenu is present as sibling or child
	var menu: Node = get_node_or_null("../MainMenu")
	if not menu:
		menu = get_node_or_null("MainMenu")
	if menu and menu.has_signal("play_requested"):
		if not menu.play_requested.is_connected(_on_main_menu_play_requested):
			menu.play_requested.connect(_on_main_menu_play_requested)

	if auto_spawn_on_ready:
		spawn_python_process("vs_bots")

func _ensure_player_refs() -> void:
	if not player_1 or not is_instance_valid(player_1):
		player_1 = get_node_or_null("../Player1")
	if not player_2 or not is_instance_valid(player_2):
		player_2 = get_node_or_null("../Player2")
	if not player_3 or not is_instance_valid(player_3):
		player_3 = get_node_or_null("../bot")
	if not player_4 or not is_instance_valid(player_4):
		player_4 = get_node_or_null("../bot2")

# ==============================================================================
# Python Process Lifecycle (Spawn & Kill)
# ==============================================================================
func get_cv_folder_path() -> String:
	var exec_dir := OS.get_executable_path().get_base_dir()
	var exec_cv := exec_dir.path_join("CV_for_volley-game")
	if DirAccess.dir_exists_absolute(exec_cv):
		return exec_cv

	var res_cv := ProjectSettings.globalize_path("res://CV_for_volley-game")
	if DirAccess.dir_exists_absolute(res_cv):
		return res_cv

	var cwd_cv := DirAccess.open(".").get_current_dir().path_join("CV_for_volley-game")
	if DirAccess.dir_exists_absolute(cwd_cv):
		return cwd_cv

	return exec_cv

func get_python_executable() -> String:
	if python_executable_override != "":
		return python_executable_override

	var cv_dir := get_cv_folder_path()

	# 1. Project local virtual environment in CV_for_volley-game
	var venv_linux := cv_dir.path_join("venv/bin/python")
	if FileAccess.file_exists(venv_linux):
		return venv_linux

	var venv_windows := cv_dir.path_join("venv/Scripts/python.exe")
	if FileAccess.file_exists(venv_windows):
		return venv_windows

	# 2. Check embedded / local python
	var embed_win := cv_dir.path_join("python_embed/python.exe")
	if FileAccess.file_exists(embed_win):
		return embed_win

	# 3. On Windows, check user AppData install path if python wasn't added to PATH
	if OS.has_feature("windows"):
		var local_app_data := OS.get_environment("LOCALAPPDATA")
		if local_app_data != "":
			var py_programs := local_app_data.path_join("Programs/Python")
			var dir := DirAccess.open(py_programs)
			if dir:
				dir.list_dir_begin()
				var folder_name := dir.get_next()
				while folder_name != "":
					if dir.current_is_dir() and folder_name.begins_with("Python3"):
						var candidate := py_programs.path_join(folder_name).path_join("python.exe")
						if FileAccess.file_exists(candidate):
							return candidate
					folder_name = dir.get_next()

	# 4. System Python fallback
	return "python3" if OS.has_feature("linux") or OS.has_feature("macos") else "python"

func get_global_script_path() -> String:
	var cv_dir := get_cv_folder_path()
	var direct_script := cv_dir.path_join("cv_control_test.py")
	if FileAccess.file_exists(direct_script):
		return direct_script
	return ProjectSettings.globalize_path(python_script_path)

func spawn_python_process(mode: String = "vs_bots") -> bool:
	if not auto_manage_python:
		return false

	var normalized_mode := "4p" if (mode == "4p" or mode == "LOCAL_4P") else "vs_bots"

	# If already running the requested mode, do not spawn another
	if is_python_running() and current_mode == normalized_mode:
		print("[UDPController] Python CV process already running with PID %d (Mode: %s)" % [python_pid, current_mode])
		return true

	# If running in a different mode, terminate old process first
	if is_python_running():
		print("[UDPController] Switching CV mode (%s -> %s). Restarting Python process..." % [current_mode, normalized_mode])
		kill_python_process()

	var py_bin := get_python_executable()
	var script_file := get_global_script_path()

	if not FileAccess.file_exists(script_file):
		push_error("[UDPController] Python script file not found at: %s" % script_file)
		return false

	# Mode determines camera count:
	# "vs_bots" (or 2p) -> 1 Camera (P1 & P2)
	# "4p"              -> 2 Cameras (Cam 1: P1/P2, Cam 2: P3/P4)
	var args: PackedStringArray = [
		script_file,
		"--mode", normalized_mode,
		"--port", str(udp_port)
	]

	print("[UDPController] Spawning Python CV process: %s %s" % [py_bin, " ".join(args)])
	python_pid = OS.create_process(py_bin, args, false)

	if python_pid <= 0:
		push_error("[UDPController] Failed to spawn Python process!")
		python_pid = -1
		current_mode = ""
		return false

	current_mode = normalized_mode
	print("[UDPController] Spawned Python CV process successfully! PID: %d (Mode: %s)" % [python_pid, current_mode])
	cv_process_started.emit(python_pid, current_mode)
	return true

func kill_python_process() -> void:
	if python_pid > 0:
		if OS.is_process_running(python_pid):
			print("[UDPController] Killing Python CV process (PID %d)..." % python_pid)
			OS.kill(python_pid)
		else:
			print("[UDPController] Python process PID %d was already dead." % python_pid)
		python_pid = -1
		current_mode = ""
		cv_process_stopped.emit()

	if is_cv_connected:
		is_cv_connected = false
		cv_client_disconnected.emit()

	_reset_all_holds()

func is_python_running() -> bool:
	if python_pid <= 0:
		return false
	return OS.is_process_running(python_pid)

func start_cv(mode: String = "vs_bots") -> bool:
	return spawn_python_process(mode)

func stop_cv() -> void:
	kill_python_process()

func _on_main_menu_play_requested(mode_name: String) -> void:
	spawn_python_process(mode_name)

# ==========================================
# Frame Processing & Packet Parsing
# ==========================================
func _process(_delta: float) -> void:
	_ensure_player_refs()

	# Drain all queued packets and keep only the freshest frame to prevent input lag
	var latest_packet: PackedByteArray
	var received_any := false

	while udp.get_available_packet_count() > 0:
		latest_packet = udp.get_packet()
		received_any = true

	if received_any:
		_last_packet_time_ms = Time.get_ticks_msec()
		if not is_cv_connected:
			is_cv_connected = true
			print("[UDPController] Python CV client connected!")
			cv_client_connected.emit()
		_parse_and_apply(latest_packet.get_string_from_utf8())
	elif is_cv_connected and (Time.get_ticks_msec() - _last_packet_time_ms > 500):
		# Failsafe: if Python CV script closes or stalls for >500ms, reset hold poses
		is_cv_connected = false
		print("[UDPController] CV stream timed out (>500ms). Resetting holds.")
		cv_client_disconnected.emit()
		_reset_all_holds()

func _parse_and_apply(json_str: String) -> void:
	var data = JSON.parse_string(json_str)
	if typeof(data) != TYPE_DICTIONARY:
		return

	# Support multiple case formats: P1 / p1 / player1 / player_1
	var p1_val = _extract_player_val(data, ["P1", "p1", "player1", "player_1"])
	if p1_val != "" and is_instance_valid(player_1):
		_apply_player_state("P1", player_1, p1_val)

	var p2_val = _extract_player_val(data, ["P2", "p2", "player2", "player_2"])
	if p2_val != "" and is_instance_valid(player_2):
		_apply_player_state("P2", player_2, p2_val)

	var p3_val = _extract_player_val(data, ["P3", "p3", "player3", "player_3"])
	if p3_val != "" and is_instance_valid(player_3) and not ("is_bot" in player_3 and player_3.is_bot):
		_apply_player_state("P3", player_3, p3_val)

	var p4_val = _extract_player_val(data, ["P4", "p4", "player4", "player_4"])
	if p4_val != "" and is_instance_valid(player_4) and not ("is_bot" in player_4 and player_4.is_bot):
		_apply_player_state("P4", player_4, p4_val)

func _extract_player_val(dict: Dictionary, keys: Array) -> String:
	for k in keys:
		if dict.has(k):
			var val = dict[k]
			if typeof(val) == TYPE_STRING:
				return val
			elif typeof(val) == TYPE_DICTIONARY and val.has("action"):
				return str(val["action"])
			else:
				return str(val)
	return ""

func _apply_player_state(pid: String, player_node: Node, raw_state: String) -> void:
	var new_state: String = raw_state.strip_edges().to_upper()
	# Normalize synonym action names
	if new_state == "PASS" or new_state == "RECIVE":
		new_state = "RECEIVE"

	var in_ready_check: bool = ("ready_check_active" in player_node) and player_node.ready_check_active
	if "input_enabled" in player_node and not player_node.input_enabled:
		if in_ready_check:
			player_node.is_holding_receive_pose = (new_state == "RECEIVE")
			_prev_states[pid] = new_state
			return
		player_node.is_holding_receive_pose = false
		_prev_states[pid] = "IDLE"
		return

	var old_state: String = _prev_states.get(pid, "IDLE")

	if debug_logging and new_state != old_state:
		print("[UDPController] %s: %s -> %s" % [pid, old_state, new_state])

	# 1. RECEIVE handling (continuous hold stance + trigger action)
	if new_state == "RECEIVE":
		player_node.is_holding_receive_pose = true
		# Trigger receive action on rising edge (or if player is idle)
		if old_state != "RECEIVE" or ("current_action" in player_node and player_node.current_action == ""):
			player_node.do_action("receive")
	elif old_state == "RECEIVE" and new_state != "RECEIVE":
		player_node.is_holding_receive_pose = false

	# 2. Rising-edge one-shot triggers for BLOCK and SPIKE
	if new_state != old_state:
		if new_state == "BLOCK":
			player_node.do_action("block")
		elif new_state == "SPIKE":
			player_node.do_action("spike")

	_prev_states[pid] = new_state

func _reset_all_holds() -> void:
	for p in [player_1, player_2, player_3, player_4]:
		if is_instance_valid(p):
			p.is_holding_receive_pose = false
	_prev_states["P1"] = "IDLE"
	_prev_states["P2"] = "IDLE"
	_prev_states["P3"] = "IDLE"
	_prev_states["P4"] = "IDLE"

# ==========================================
# Lifecycle Cleanup
# ==========================================
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		kill_python_process()

func _exit_tree() -> void:
	kill_python_process()
	if udp:
		udp.close()
