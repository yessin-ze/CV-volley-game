class_name TutorialController
extends Node

## Drives the optional tutorial. Talks to players only through their
## action_started signal, so it works identically for keyboard and CV input.

signal prompt_changed(text: String, is_hint: bool)
signal progress_changed(done: int, total: int)
signal finished(was_skipped: bool)

enum Step { JOIN, BLOCK, SPIKE, DONE }

const JOIN_SETTLE_SEC := 4.0         # after the last join, start anyway
const JOIN_IDLE_TIMEOUT_SEC := 30.0  # nobody joined -> abort (booth walk-away)
const HINT_AFTER_SEC := 10.0
const AUTO_ADVANCE_SEC := 20.0
const STEP_LINGER_SEC := 0.6         # let the last player's animation read

var step: Step = Step.JOIN
var running: bool = false

var _players: Array = []
var _orig_is_bot: Dictionary = {}    # player_id -> bool
var _joined: Dictionary = {}         # player_id -> true
var _done: Dictionary = {}           # player_id -> true (current step)
var _elapsed: float = 0.0
var _since_last_join: float = 0.0
var _hint_shown: bool = false
var _advancing: bool = false


func start(players: Array) -> void:
	_players = players
	_orig_is_bot.clear()
	_joined.clear()
	_done.clear()
	for p in _players:
		_orig_is_bot[p.player_id] = p.is_bot
		if not p.action_started.is_connected(_on_action_started):
			p.action_started.connect(_on_action_started)
		p.set_input_enabled(true)
	running = true
	_enter_step(Step.JOIN)


func skip() -> void:
	if running:
		_finish(true)


func _human_ids() -> Array:
	var ids: Array = []
	for pid in _orig_is_bot:
		if not _orig_is_bot[pid]:
			ids.append(pid)
	return ids


func _enter_step(new_step: Step) -> void:
	step = new_step
	_elapsed = 0.0
	_hint_shown = false
	_advancing = false
	_done.clear()
	match step:
		Step.JOIN:
			_since_last_join = 0.0
			prompt_changed.emit("HOLD RECEIVE TO JOIN", false)
			progress_changed.emit(0, _human_ids().size())
		Step.BLOCK:
			prompt_changed.emit("BLOCK!", false)
			progress_changed.emit(0, _joined.size())
		Step.SPIKE:
			prompt_changed.emit("SPIKE!", false)
			progress_changed.emit(0, _joined.size())
		Step.DONE:
			_finish(false)


func _process(delta: float) -> void:
	if not running:
		return
	_elapsed += delta
	match step:
		Step.JOIN:
			if _joined.is_empty():
				if _elapsed >= JOIN_IDLE_TIMEOUT_SEC:
					_finish(true)
			else:
				_since_last_join += delta
				if _since_last_join >= JOIN_SETTLE_SEC or _joined.size() >= _human_ids().size():
					_end_join()
		Step.BLOCK, Step.SPIKE:
			if not _hint_shown and _elapsed >= HINT_AFTER_SEC:
				_hint_shown = true
				var pose := "BLOCK" if step == Step.BLOCK else "SPIKE"
				prompt_changed.emit("Hold the %s pose until it registers" % pose, true)
			if _elapsed >= AUTO_ADVANCE_SEC:
				_advance()


func _on_action_started(player_id: int, action: String) -> void:
	if not running:
		return
	match step:
		Step.JOIN:
			if action == "receive" and not _joined.has(player_id) \
					and _human_ids().has(player_id):
				_joined[player_id] = true
				_since_last_join = 0.0
				progress_changed.emit(_joined.size(), _human_ids().size())
		Step.BLOCK:
			_mark(player_id, action == "block")
		Step.SPIKE:
			_mark(player_id, action == "spike")


func _mark(player_id: int, matches: bool) -> void:
	if not matches or not _joined.has(player_id) or _done.has(player_id):
		return
	_done[player_id] = true
	progress_changed.emit(_done.size(), _joined.size())
	if _done.size() >= _joined.size() and not _advancing:
		_advancing = true
		var s := step
		await get_tree().create_timer(STEP_LINGER_SEC).timeout
		if running and step == s:
			_advance()


func _end_join() -> void:
	# Empty human slots are played by AI so a solo visitor still gets a partner.
	for p in _players:
		if not _orig_is_bot[p.player_id] and not _joined.has(p.player_id):
			p.is_bot = true
	_advance()


func _advance() -> void:
	if step == Step.DONE:
		return
	_enter_step((step + 1) as Step)


func _finish(was_skipped: bool) -> void:
	if not running:
		return
	running = false
	_restore_players()
	finished.emit(was_skipped)


func _restore_players() -> void:
	for p in _players:
		if is_instance_valid(p):
			p.is_bot = _orig_is_bot.get(p.player_id, p.is_bot)
			if p.action_started.is_connected(_on_action_started):
				p.action_started.disconnect(_on_action_started)

func stop() -> void:
	if running:
		running = false
		_restore_players()	
		
func _exit_tree() -> void:
	if running:
		running = false
		_restore_players()
