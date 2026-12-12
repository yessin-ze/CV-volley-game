extends Node
## Global sound-effect player. Register as an autoload named "Sfx"
## (Project > Project Settings > Globals > Autoload). Then anywhere: Sfx.play("spike")

const DIR := "res://sfx/"
const SOUNDS := {
	"menu_click": ["menu_click.wav"],
	"hit": ["ballhit2.wav", "ballhit4.wav", "ballhit5.wav", "ballhit6.wav", "ballhit10.wav"],
	"spike": ["SPIKE.wav"],
	"block": ["block.wav"],
	"jump": ["jump3.wav"],
	"drop": ["balldrop1.wav"],
	"crit": ["crit.wav"],
	"critcharge": ["critcharge.wav"],
	"critclash": ["critclash.wav"],
	"guardbreak": ["GuardBreak.wav"],
	"scored": ["scored.wav"],
	"victory": ["victorymatch.wav"],
	"failure": ["Failure2.wav"],
	"sreached": ["Sreached.wav"],
	"drone": ["drone_release.wav"],
	"woosh": ["camera_woosh.wav"],
	"ufo": ["ufo1.wav"],
	"suck": ["aliensuck1.wav"],
	"bonk": ["astro_bonk.wav"],
}
# Per-sound loudness offset (dB) and random pitch variation (+/-), so repeats don't sound identical
const VOLUME_DB := {"hit": -3.0, "jump": -8.0, "drop": -2.0, "ufo": -4.0, "menu_click": -4.0}
const PITCH_JITTER := {"hit": 0.06, "spike": 0.04, "block": 0.05, "jump": 0.05, "drop": 0.04}
const POOL_SIZE: int = 14
const MIN_GAP_MS: int = 35   # ignore the exact same sound fired twice within this window

signal music_volume_changed(value: float)
signal sfx_volume_changed(value: float)

const SETTINGS_PATH := "user://settings.cfg"

var _music_volume: float = 1.0
var _sfx_volume: float = 1.0
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _last_ms: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # clicks must work while the game is paused
	_ensure_bus("Music")
	_ensure_bus("SFX")
	_load_settings()
	var bus_name: String = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = bus_name
		add_child(p)
		_pool.append(p)
	for key in SOUNDS:
		var list: Array[AudioStream] = []
		for file_name in SOUNDS[key]:
			var path: String = DIR + file_name
			if ResourceLoader.exists(path):
				var s := load(path) as AudioStream
				if s:
					list.append(s)
			else:
				push_warning("Sfx: missing file " + path)
		_streams[key] = list


func play(sound: String, volume_offset_db: float = 0.0) -> void:
	var list: Array = _streams.get(sound, [])
	if list.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_last_ms.get(sound, -1000)) < MIN_GAP_MS:
		return
	var player: AudioStreamPlayer = null
	for p in _pool:
		if not p.playing:
			player = p
			break
	if not player:
		return
	_last_ms[sound] = now
	player.stream = list[randi() % list.size()]
	player.volume_db = float(VOLUME_DB.get(sound, 0.0)) + volume_offset_db
	var jitter: float = float(PITCH_JITTER.get(sound, 0.0))
	player.pitch_scale = 1.0 + randf_range(-jitter, jitter)
	player.play()


## Connects the gameplay signals. Called once from wednesday_noon.gd's _ready().
func attach(ball: Node, players: Array, drone: Node) -> void:
	if ball and ball.has_signal("ball_hit_ground") and not ball.ball_hit_ground.is_connected(_on_ground):
		ball.ball_hit_ground.connect(_on_ground)
	for p in players:
		if p.has_signal("action_started") and not p.action_started.is_connected(_on_action):
			p.action_started.connect(_on_action)
		if p.has_signal("ball_contacted") and not p.ball_contacted.is_connected(_on_contact):
			p.ball_contacted.connect(_on_contact)
	if drone and drone.has_signal("serve_released") and not drone.serve_released.is_connected(_on_drone):
		drone.serve_released.connect(_on_drone)


func _on_ground(_landing_x: float, _side: String) -> void:
	play("drop")


func _on_action(_player_id: int, action: String) -> void:
	if action == "spike" or action == "block":
		play("jump")


func _on_contact(_player_id: int, hit_type: String) -> void:
	match hit_type:
		"receive":
			play("hit")
		"block":
			play("block")
		"spike":
			play("spike")


func _on_drone() -> void:
	play("drone")


# ---------------------------------------------------------------- audio buses / volume

func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


func get_music_volume() -> float:
	return _music_volume


func get_sfx_volume() -> float:
	return _sfx_volume


func set_music_volume(v: float) -> void:
	_music_volume = clampf(v, 0.0, 1.0)
	_apply_bus_volume("Music", _music_volume)
	music_volume_changed.emit(_music_volume)


func set_sfx_volume(v: float) -> void:
	_sfx_volume = clampf(v, 0.0, 1.0)
	_apply_bus_volume("SFX", _sfx_volume)
	sfx_volume_changed.emit(_sfx_volume)


func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)   # keep any other saved keys
	cfg.set_value("audio", "music", _music_volume)
	cfg.set_value("audio", "sfx", _sfx_volume)
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_music_volume = float(cfg.get_value("audio", "music", 1.0))
		_sfx_volume = float(cfg.get_value("audio", "sfx", 1.0))
	set_music_volume(_music_volume)
	set_sfx_volume(_sfx_volume)


func make_music_slider(width: float = 130.0) -> HSlider:
	return _make_slider(true, width)


func make_sfx_slider(width: float = 130.0) -> HSlider:
	return _make_slider(false, width)


## Mouse-driven slider. Several can exist at once; they stay in sync with each other.
func _make_slider(is_music: bool, width: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = _music_volume if is_music else _sfx_volume
	s.custom_minimum_size = Vector2(width, 20.0)
	s.focus_mode = Control.FOCUS_NONE   # arrow keys are game controls; never let them move it
	s.tooltip_text = "Music volume" if is_music else "Effects volume"
	var setter: Callable = set_music_volume if is_music else set_sfx_volume
	s.value_changed.connect(setter)
	s.drag_ended.connect(func(_changed: bool) -> void:
		save_settings()
		if not is_music:
			play("hit"))   # let the player hear the new effects level
	var changed_signal: Signal = music_volume_changed if is_music else sfx_volume_changed
	changed_signal.connect(s.set_value_no_signal)
	return s


## "MUSIC [slider]" and "SFX [slider]" rows in one box, for the main menu and pause menu.
func make_volume_panel(font_size: int = 14, slider_width: float = 140.0) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	for entry in [["MUSIC", true], ["SFX", false]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var label := Label.new()
		label.text = entry[0]
		label.add_theme_font_size_override("font_size", font_size)
		label.custom_minimum_size = Vector2(font_size * 3.6, 0.0)   # keeps the sliders aligned
		row.add_child(label)
		var s: HSlider = _make_slider(entry[1], slider_width)
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(s)
		box.add_child(row)
	return box


## Kept so older code that calls it still works.
func make_music_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = "MUSIC"
	label.add_theme_font_size_override("font_size", 14)
	row.add_child(label)
	var s := make_music_slider(200.0)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	return row
