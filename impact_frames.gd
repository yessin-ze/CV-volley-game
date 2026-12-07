extends CanvasLayer

@export var enable_impact_frames: bool = true
@export var impact_frame_duration_sec: float = 0.04

@onready var overlay: ColorRect = $ColorRect

var _seq_id: int = 0
var _shader_mat: ShaderMaterial = null

func _ready() -> void:
	layer = 100
	if overlay:
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shader_mat = overlay.material as ShaderMaterial
	clear_immediate()

func _set_mode(mode_val: int) -> void:
	if _shader_mat:
		_shader_mat.set_shader_parameter("mode", mode_val)
	if overlay:
		overlay.visible = (mode_val != 0)
	visible = (mode_val != 0)

func clear_immediate() -> void:
	_seq_id += 1
	_set_mode(0)

func play_crit_sequence() -> void:
	if not enable_impact_frames or not _shader_mat:
		return
	await _run_sequence([1, 1, 2, 2, 1])

func play_clash_flash() -> void:
	if not enable_impact_frames or not _shader_mat:
		return
	await _run_sequence([2, 1])

func _run_sequence(modes: Array[int]) -> void:
	_seq_id += 1
	var my_id: int = _seq_id
	var step_dur: float = maxf(impact_frame_duration_sec, 0.016)
	for m in modes:
		if my_id != _seq_id or not is_instance_valid(self):
			return
		_set_mode(m)
		await get_tree().create_timer(step_dur, false, false, true).timeout
	if my_id == _seq_id and is_instance_valid(self):
		_set_mode(0)
