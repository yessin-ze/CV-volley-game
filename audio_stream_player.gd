extends AudioStreamPlayer
## Plays one looping track per level and crossfades when the level changes.
## Created by wednesday_noon.gd; call play_level(_level_index).
## level_index: -1 = Earth (menu + first level), 0 = Moon, 1 = Mars, 2 = Noosphere.

const TRACK_PATHS: Array[String] = [
	"res://music/ensi_court.mp3",
	"res://music/Moon-Level Exploration.mp3",
	"res://music/Mars Exploration.mp3",
	"res://music/The Noosphere.mp3",
]
const SILENT_DB: float = -60.0

@export var volume_db_on: float = -8.0
@export var fade_out_sec: float = 0.7
@export var fade_in_sec: float = 1.2

var _current: int = -1
var _tween: Tween = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keep playing while the game is paused
	bus = "Music" if AudioServer.get_bus_index("Music") != -1 else "Master"
	volume_db = SILENT_DB


func play_level(level_index: int, instant: bool = false) -> void:
	var i: int = clampi(level_index + 1, 0, TRACK_PATHS.size() - 1)
	if i == _current and playing:
		return
	_current = i

	var next_stream := load(TRACK_PATHS[i]) as AudioStream
	if not next_stream:
		push_warning("LevelMusic: could not load " + TRACK_PATHS[i])
		return
	if "loop" in next_stream:
		next_stream.loop = true

	if _tween and _tween.is_valid():
		_tween.kill()

	if instant or not playing:
		stream = next_stream
		volume_db = volume_db_on if instant else SILENT_DB
		play()
		if not instant:
			_tween = create_tween()
			_tween.tween_property(self, "volume_db", volume_db_on, fade_in_sec)
		return

	_tween = create_tween()
	_tween.tween_property(self, "volume_db", SILENT_DB, fade_out_sec)
	_tween.tween_callback(func() -> void:
		stream = next_stream
		play())
	_tween.tween_property(self, "volume_db", volume_db_on, fade_in_sec)
