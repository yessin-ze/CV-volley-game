extends Node2D

signal play_requested(mode: String)
signal music_mute_toggled(is_muted: bool)

@export var logo_bob_amplitude: float = 5.0
@export var logo_bob_speed: float = 2.6

@onready var logo_container: Control = $MenuRoot/LogoContainer
@onready var play_button: Button = $MenuRoot/ButtonStack/PlayButton
@onready var play_4p_button: Button = $MenuRoot/ButtonStack/Play4PButton
@onready var how_to_play_button: Button = $MenuRoot/ButtonStack/SecondaryRow/HowToPlayButton
@onready var about_button: Button = $MenuRoot/ButtonStack/SecondaryRow/AboutButton
@onready var mute_button: Button = $MenuRoot/MuteButton
@onready var how_to_play_modal: Control = $MenuRoot/HowToPlayModal
@onready var how_to_play_close: Button = $MenuRoot/HowToPlayModal/Panel/VBox/CloseButton
@onready var about_modal: Control = $MenuRoot/AboutModal
@onready var about_close: Button = $MenuRoot/AboutModal/Panel/VBox/CloseButton
@onready var clouds_layer: Node2D = $CloudsLayer
@onready var tutorial_button: Button = $MenuRoot/ButtonStack/SecondaryRow/TutorialButton

var is_music_muted: bool = false
var _interactive: bool = true
var _elapsed: float = 0.0
var _logo_base_y: float = 0.0
var _icon_sound_on: ImageTexture = null
var _icon_sound_off: ImageTexture = null
var _cloud_speeds: Array[float] = [14.0, 9.0, 18.0, 11.0, 15.0]

func _ready() -> void:
	if logo_container:
		_logo_base_y = logo_container.position.y
	
	_build_mute_icons()
	_sync_mute_from_audio_bus()
	_update_mute_button_visual()
	if tutorial_button:
		tutorial_button.pressed.connect(_on_tutorial_pressed)
	if play_button:
		play_button.pressed.connect(_on_play_pressed)
	if play_4p_button:
		play_4p_button.pressed.connect(_on_play_4p_pressed)
	if how_to_play_button:
		how_to_play_button.pressed.connect(_on_how_to_play_pressed)
	if about_button:
		about_button.pressed.connect(_on_about_pressed)
	if mute_button:
		mute_button.pressed.connect(_on_mute_pressed)
	if how_to_play_close:
		how_to_play_close.pressed.connect(close_modals)
	if about_close:
		about_close.pressed.connect(close_modals)

	close_modals()
	for b in find_children("*", "Button", true, false):
		(b as Button).pressed.connect(func() -> void: Sfx.play("menu_click"))
	var volume_panel := Sfx.make_volume_panel(11, 110.0)
	$MenuRoot.add_child(volume_panel)
	volume_panel.position = Vector2(770.0, 22.0)
	var vbox: Node = get_node_or_null("Overlay/Panel/VBox")
	if vbox:
		var row := Sfx.make_music_row()
		vbox.add_child(row)
		vbox.move_child(row, 1)

func _process(delta: float) -> void:
	_elapsed += delta

	if logo_container:
		logo_container.position.y = _logo_base_y + sin(_elapsed * logo_bob_speed) * logo_bob_amplitude

	if clouds_layer:
		var children := clouds_layer.get_children()
		for i in range(children.size()):
			var cloud := children[i] as Node2D
			if not cloud:
				continue
			var speed: float = _cloud_speeds[i % _cloud_speeds.size()]
			cloud.position.x += speed * delta
			if cloud.position.x > 580.0:
				cloud.position.x = -580.0

func _unhandled_input(event: InputEvent) -> void:
	if not _interactive:
		return

	if event.is_action_pressed("ui_cancel") and has_open_modal():
		close_modals()
		get_viewport().set_input_as_handled()

func has_open_modal() -> bool:
	var htp_open: bool = how_to_play_modal != null and how_to_play_modal.visible
	var about_open: bool = about_modal != null and about_modal.visible
	return htp_open or about_open

func close_modals() -> void:
	if how_to_play_modal:
		how_to_play_modal.visible = false
	if about_modal:
		about_modal.visible = false

func set_interactive(enabled: bool) -> void:
	_interactive = enabled
	if not enabled:
		close_modals()
	if play_button:
		play_button.disabled = not enabled
	if play_4p_button:
		play_4p_button.disabled = not enabled
	if how_to_play_button:
		how_to_play_button.disabled = not enabled
	if about_button:
		about_button.disabled = not enabled
	if mute_button:
		mute_button.disabled = not enabled
	if tutorial_button:
		tutorial_button.disabled = not enabled
 

func _on_tutorial_pressed() -> void:
	if not _interactive or has_open_modal():
		return
	play_requested.emit("tutorial")
func _on_play_pressed() -> void:
	if not _interactive or has_open_modal():
		return
	play_requested.emit("vs_bots")

func _on_play_4p_pressed() -> void:
	if not _interactive or has_open_modal():
		return
	play_requested.emit("4p")

func _on_how_to_play_pressed() -> void:
	if not _interactive:
		return
	close_modals()
	if how_to_play_modal:
		how_to_play_modal.visible = true

func _on_about_pressed() -> void:
	if not _interactive:
		return
	close_modals()
	if about_modal:
		about_modal.visible = true

func _get_music_bus_index() -> int:
	var idx: int = AudioServer.get_bus_index("Music")
	return idx if idx != -1 else 0

func _sync_mute_from_audio_bus() -> void:
	var idx: int = _get_music_bus_index()
	if idx >= 0 and idx < AudioServer.bus_count:
		is_music_muted = AudioServer.is_bus_mute(idx)

func _on_mute_pressed() -> void:
	if not _interactive:
		return
	is_music_muted = not is_music_muted
	var idx: int = _get_music_bus_index()
	if idx >= 0 and idx < AudioServer.bus_count:
		AudioServer.set_bus_mute(idx, is_music_muted)
	_update_mute_button_visual()
	music_mute_toggled.emit(is_music_muted)

func _update_mute_button_visual() -> void:
	if not mute_button:
		return
	mute_button.icon = _icon_sound_off if is_music_muted else _icon_sound_on
	mute_button.tooltip_text = "Unmute Music" if is_music_muted else "Mute Music"

func _build_mute_icons() -> void:
	var on_rows: PackedStringArray = [
		"................",
		".......#........",
		"......##....#...",
		".....###.....#..",
		"..######..#...#.",
		"..######...#..#.",
		"..######...#..#.",
		"..######...#..#.",
		"..######...#..#.",
		"..######...#..#.",
		"..######..#...#.",
		".....###.....#..",
		"......##....#...",
		".......#........",
		"................",
		"................"
	]
	var off_rows: PackedStringArray = [
		"................",
		".......#........",
		"......##........",
		".....###........",
		"..######..X...X.",
		"..######...X.X..",
		"..######....X...",
		"..######...X.X..",
		"..######..X...X.",
		"..######........",
		"..######........",
		".....###........",
		"......##........",
		".......#........",
		"................",
		"................"
	]
	_icon_sound_on = _rasterize_icon(on_rows, 2)
	_icon_sound_off = _rasterize_icon(off_rows, 2)

func _rasterize_icon(rows: PackedStringArray, pixel_scale: int) -> ImageTexture:
	var h: int = rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w * pixel_scale, h * pixel_scale, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var white := Color(0.92, 0.96, 1.0, 1.0)
	var red := Color(1.0, 0.37, 0.22, 1.0)
	for y in range(h):
		var line: String = rows[y]
		for x in range(w):
			var ch: String = line.substr(x, 1)
			if ch == ".":
				continue
			var col: Color = red if ch == "X" else white
			for sy in range(pixel_scale):
				for sx in range(pixel_scale):
					img.set_pixel(x * pixel_scale + sx, y * pixel_scale + sy, col)
	return ImageTexture.create_from_image(img)
