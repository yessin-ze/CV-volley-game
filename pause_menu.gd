extends CanvasLayer

signal resume_requested
signal restart_requested
signal main_menu_requested

@onready var resume_button: Button = $Overlay/Panel/VBox/ResumeButton
@onready var restart_button: Button = $Overlay/Panel/VBox/RestartButton
@onready var main_menu_button: Button = $Overlay/Panel/VBox/MainMenuButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	if resume_button and not resume_button.pressed.is_connected(_on_resume_pressed):
		resume_button.pressed.connect(_on_resume_pressed)
	if restart_button and not restart_button.pressed.is_connected(_on_restart_pressed):
		restart_button.pressed.connect(_on_restart_pressed)
	if main_menu_button and not main_menu_button.pressed.is_connected(_on_main_menu_pressed):
		main_menu_button.pressed.connect(_on_main_menu_pressed)

	var vbox: Node = get_node_or_null("Overlay/Panel/VBox")
	if vbox:
		var panel := Sfx.make_volume_panel(14, 200.0)
		vbox.add_child(panel)
		vbox.move_child(panel, 1)

func open_menu() -> void:
	visible = true
	if resume_button:
		resume_button.grab_focus()

func close_menu() -> void:
	visible = false

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		resume_requested.emit()

func _on_resume_pressed() -> void:
	resume_requested.emit()

func _on_restart_pressed() -> void:
	restart_requested.emit()

func _on_main_menu_pressed() -> void:
	main_menu_requested.emit()
