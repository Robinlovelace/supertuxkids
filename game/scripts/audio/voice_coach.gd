class_name VoiceCoach
extends Node

## Hybrid Kid-Friendly Voice Coach & Read-Along Word-Highlighter for Super Tux Kids (STK).
##
## Audio backend priority:
##   1. Optional voice pack clips in `user://voice_pack/<cue_id>.ogg` or `.wav`
##      (e.g. warm Piper neural TTS or parent-recorded family voice pack).
##   2. Native OS Text-to-Speech via Godot 4.8 DisplayServer.tts_speak()
##      (Linux speech-dispatcher, Windows SAPI5, macOS AVSpeechSynthesizer, Android TTS).
##   3. Silent / headless fallback: keeps deterministic word-by-word read-along
##      timing active for UI captions and automated headless unit tests.

const DEFAULT_VOICE_PACK_DIR: String = "user://voice_pack"
const DEFAULT_WORD_SEC: float = 0.34
const MIN_UTTERANCE_SEC: float = 0.75

## Canonical sight-word cue catalog (cue_id -> {text, color, priority, cooldown})
## Words match the big on-screen callout text so kids learn early reading while driving!
const CUES: Dictionary = {
	"lesson1_start": {
		"text": "DRIVE TO GREEN PAD ONE AND STOP!",
		"sub": "Watch the glowing green circle and come to a full stop inside!",
		"color": "green",
		"priority": 1,
		"cooldown": 8.0,
	},
	"slow_down": {
		"text": "SLOW DOWN! BRAKE!",
		"sub": "Stop inside the glowing green circle!",
		"color": "amber",
		"priority": 2,
		"cooldown": 2.4,
	},
	"brake_stop": {
		"text": "BRAKE! STOP HERE!",
		"sub": "Come to a full stop inside the green circle!",
		"color": "red",
		"priority": 2,
		"cooldown": 2.2,
	},
	"hold_still": {
		"text": "HOLD STILL!",
		"sub": "Awesome! Stay stopped!",
		"color": "green",
		"priority": 2,
		"cooldown": 2.6,
	},
	"great_stop": {
		"text": "GREAT STOP! NEXT PAD!",
		"sub": "Drive gently to the next green circle!",
		"color": "green",
		"priority": 3,
		"cooldown": 1.4,
	},
	"too_fast": {
		"text": "TOO FAST! STOP IN GREEN PAD!",
		"sub": "Reverse or loop back and stop inside!",
		"color": "red",
		"priority": 2,
		"cooldown": 3.2,
	},
	"lesson2_start": {
		"text": "COLLECT ALL THE GOLD STARS!",
		"sub": "Hold gentle steering around each curve!",
		"color": "gold",
		"priority": 1,
		"cooldown": 8.0,
	},
	"last_star": {
		"text": "LAST GOLD STAR!",
		"sub": "Grab it to finish Lesson 2!",
		"color": "gold",
		"priority": 2,
		"cooldown": 30.0,
	},
	"lesson3_start": {
		"text": "FOLLOW BLUE AND ORANGE ARCS!",
		"sub": "Drive toward you through the glowing gates!",
		"color": "blue",
		"priority": 1,
		"cooldown": 8.0,
	},
	"steer_blue": {
		"text": "STEER BLUE! LEFT!",
		"sub": "Follow the Blue side of Tux's car!",
		"color": "blue",
		"priority": 1,
		"cooldown": 4.0,
	},
	"steer_orange": {
		"text": "STEER ORANGE! RIGHT!",
		"sub": "Follow the Orange side of Tux's car!",
		"color": "amber",
		"priority": 1,
		"cooldown": 4.0,
	},
	"pass_b": {
		"text": "HALF AIDS! YOU CAN DO IT!",
		"sub": "Pass B: drive through the 3 gates!",
		"color": "amber",
		"priority": 3,
		"cooldown": 15.0,
	},
	"pass_c": {
		"text": "FINAL PASS! HEADLIGHTS ONLY!",
		"sub": "You know the flip - drive through all 3 gates!",
		"color": "gold",
		"priority": 3,
		"cooldown": 15.0,
	},
	"try_again": {
		"text": "TRY AGAIN! SLOW AND STEADY!",
		"sub": "Steer gently through each glowing gate!",
		"color": "amber",
		"priority": 2,
		"cooldown": 2.5,
	},
	"lesson4_start": {
		"text": "DRIVE THE FIGURE EIGHT!",
		"sub": "Three smooth laps!",
		"color": "blue",
		"priority": 1,
		"cooldown": 8.0,
	},
	"lesson5_start": {
		"text": "WEAVE AROUND THE CONES!",
		"sub": "Slow and steady, then park in the blue garage!",
		"color": "blue",
		"priority": 1,
		"cooldown": 8.0,
	},
	"park_garage": {
		"text": "PARK IN THE BLUE GARAGE!",
		"sub": "Drive gently into the blue 'P' bay and stop!",
		"color": "blue",
		"priority": 2,
		"cooldown": 20.0,
	},
	"slow_park": {
		"text": "SLOW DOWN! PARK HERE!",
		"sub": "Steer into the blue garage and brake!",
		"color": "amber",
		"priority": 2,
		"cooldown": 6.0,
	},
	"brake_garage": {
		"text": "BRAKE! STOP IN GARAGE!",
		"sub": "Come to a gentle stop inside the blue box!",
		"color": "red",
		"priority": 2,
		"cooldown": 5.0,
	},
	"lesson6_start": {
		"text": "RACE TIME! GO TUX!",
		"sub": "Three laps vs Penny and Wilber!",
		"color": "green",
		"priority": 1,
		"cooldown": 8.0,
	},
	"use_powerup": {
		"text": "USE POWER UP!",
		"sub": "Press Space or your controller Power-Up button!",
		"color": "gold",
		"priority": 1,
		"cooldown": 12.0,
	},
	"final_lap": {
		"text": "FINAL LAP! GO TUX!",
		"sub": "Finish strong!",
		"color": "green",
		"priority": 3,
		"cooldown": 20.0,
	},
	"wrong_way": {
		"text": "WRONG WAY! TURN AROUND!",
		"sub": "Turn back the other way!",
		"color": "red",
		"priority": 2,
		"cooldown": 3.5,
	},
	"countdown_3": {
		"text": "THREE!",
		"sub": "Get ready!",
		"color": "red",
		"priority": 3,
		"cooldown": 0.5,
	},
	"countdown_2": {
		"text": "TWO!",
		"sub": "Get ready!",
		"color": "amber",
		"priority": 3,
		"cooldown": 0.5,
	},
	"countdown_1": {
		"text": "ONE!",
		"sub": "Steady!",
		"color": "gold",
		"priority": 3,
		"cooldown": 0.5,
	},
	"countdown_go": {
		"text": "GO!",
		"sub": "Drive smooth!",
		"color": "green",
		"priority": 3,
		"cooldown": 0.5,
	},
	"lesson_complete": {
		"text": "AWESOME! LESSON COMPLETE!",
		"sub": "Great driving, Tux!",
		"color": "green",
		"priority": 4,
		"cooldown": 2.0,
	},
	"race_finish": {
		"text": "GREAT RACE! YOU FINISHED!",
		"sub": "Awesome driving!",
		"color": "gold",
		"priority": 4,
		"cooldown": 2.0,
	},
	"big_wheels": {
		"text": "BIG WHEELS! AWESOME!",
		"sub": "5 gold coins! Monster wheels unlocked!",
		"color": "gold",
		"priority": 3,
		"cooldown": 2.0,
	},
	"mega_wheels": {
		"text": "MEGA BIG WHEELS!",
		"sub": "10 gold coins! Giant monster truck power!",
		"color": "gold",
		"priority": 4,
		"cooldown": 2.0,
	},
}

var enabled: bool = true
var master_volume: float = 0.85
var muted: bool = false
var voice_pack_dir: String = DEFAULT_VOICE_PACK_DIR

# Runtime backend status
var _is_headless: bool = false
var _player: AudioStreamPlayer = null
var _pack_streams: Dictionary = {}  # cue_id: String -> AudioStream
var _tts_voice_id: String = ""
var _tts_available: bool = false
var _tts_boundary_connected: bool = false
var _next_utterance_id: int = 1
var _active_utterance_id: int = 0
var _shutdown: bool = false

# Active read-along caption state
var _active_cue_id: String = ""
var _active_text: String = ""
var _active_sub: String = ""
var _active_color: String = "amber"
var _active_priority: int = 0
var _active_words: PackedStringArray = PackedStringArray()
var _word_end_times: PackedFloat32Array = PackedFloat32Array()
var _word_char_starts: PackedInt32Array = PackedInt32Array()
var _active_elapsed: float = 0.0
var _active_duration: float = 0.0
var _active_word_index: int = -1
var _speaking: bool = false
var _used_tts_boundary: bool = false
var _cooldowns: Dictionary = {}  # cue_id: String -> float remaining sec


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _ready() -> void:
	_is_headless = is_headless()
	reload_voice_pack(voice_pack_dir)
	if not _is_headless:
		_player = AudioStreamPlayer.new()
		_player.name = "VoicePackPlayer"
		_player.volume_db = _linear_to_db(master_volume)
		add_child(_player)
		_detect_native_tts()


func _exit_tree() -> void:
	shutdown()


func _process(delta: float) -> void:
	if _shutdown:
		return
	step_read_along(delta)


## Deterministic update tick (also callable directly in headless unit tests).
func step_read_along(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.25)

	if not _cooldowns.is_empty():
		var expired: Array[String] = []
		for k: Variant in _cooldowns.keys():
			var rem: float = float(_cooldowns[k]) - dt
			if rem <= 0.0:
				expired.append(String(k))
			else:
				_cooldowns[k] = rem
		for ek: String in expired:
			_cooldowns.erase(ek)

	if not _speaking:
		return

	_active_elapsed += dt
	if not _used_tts_boundary:
		_active_word_index = _compute_word_index_for_time(_active_elapsed)

	var done_by_timer: bool = _active_elapsed >= _active_duration
	var clip_playing: bool = (_player != null and is_instance_valid(_player) and _player.playing)
	if done_by_timer and not clip_playing:
		_clear_active_state()


func shutdown() -> void:
	if _shutdown:
		return
	_shutdown = true
	stop()
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.queue_free()
	_player = null


func set_enabled(is_enabled: bool) -> void:
	enabled = is_enabled
	if not enabled:
		stop()


func set_master_volume(vol: float) -> void:
	master_volume = clampf(vol, 0.0, 1.0)
	if _player != null and is_instance_valid(_player):
		_player.volume_db = _linear_to_db(master_volume)


func set_muted(is_muted: bool) -> void:
	muted = is_muted
	if muted:
		stop()


func is_speaking() -> bool:
	return _speaking


func get_backend_label() -> String:
	if not _pack_streams.is_empty():
		if _tts_available:
			return "Voice Pack (%d clips) + OS Voice" % _pack_streams.size()
		return "Voice Pack (%d clips)" % _pack_streams.size()
	if _tts_available:
		return "Native OS Voice"
	return "Read-Along Text (No OS voice / pack)"


func get_pack_clip_count() -> int:
	return _pack_streams.size()


func has_native_tts() -> bool:
	return _tts_available


## Scans `dir_path` (default `user://voice_pack`) for optional `<cue_id>.ogg` or `<cue_id>.wav` clips.
func reload_voice_pack(dir_path: String = "") -> int:
	if not dir_path.is_empty():
		voice_pack_dir = dir_path
	_pack_streams.clear()
	if not DirAccess.dir_exists_absolute(voice_pack_dir):
		return 0
	var dir: DirAccess = DirAccess.open(voice_pack_dir)
	if dir == null:
		return 0
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir():
			var lower: String = fname.to_lower()
			var cue_id: String = ""
			var stream: AudioStream = null
			var full_path: String = voice_pack_dir.path_join(fname)
			if lower.ends_with(".ogg"):
				cue_id = fname.substr(0, fname.length() - 4).to_lower()
				if ClassDB.class_exists("AudioStreamOggVorbis"):
					stream = AudioStreamOggVorbis.load_from_file(full_path)
			elif lower.ends_with(".wav"):
				cue_id = fname.substr(0, fname.length() - 4).to_lower()
				if ClassDB.class_exists("AudioStreamWAV"):
					stream = AudioStreamWAV.load_from_file(full_path)
			if stream != null and not cue_id.is_empty():
				# Prefer .ogg over .wav if both exist
				if not _pack_streams.has(cue_id) or lower.ends_with(".ogg"):
					_pack_streams[cue_id] = stream
		fname = dir.get_next()
	dir.list_dir_end()
	return _pack_streams.size()


## Speak a canonical cue from CUES (or custom text override) and start live word-by-word read-along.
## Returns true if the cue was accepted and started.
func speak_cue(
	cue_id: String,
	text_override: String = "",
	sub_override: String = "",
	color_override: String = "",
	force: bool = false
) -> bool:
	if _shutdown or not enabled or muted:
		return false

	var spec: Dictionary = CUES.get(cue_id, {}) as Dictionary
	var text: String = text_override if not text_override.is_empty() else String(spec.get("text", "")).strip_edges()
	if text.is_empty():
		return false

	var sub: String = sub_override if not sub_override.is_empty() else String(spec.get("sub", ""))
	var color: String = color_override if not color_override.is_empty() else String(spec.get("color", "amber"))
	var prio: int = int(spec.get("priority", 1))
	var cd: float = float(spec.get("cooldown", 2.5))

	if not force:
		if float(_cooldowns.get(cue_id, 0.0)) > 0.0:
			return false
		if _speaking and prio < _active_priority:
			return false
		if _speaking and cue_id == _active_cue_id:
			return false

	# Stop any lower/previous audio cleanly before starting the new cue
	_stop_backends()

	_active_cue_id = cue_id
	_active_text = text
	_active_sub = sub
	_active_color = color
	_active_priority = prio
	_active_elapsed = 0.0
	_used_tts_boundary = false
	_cooldowns[cue_id] = cd

	var clip: AudioStream = _pack_streams.get(cue_id, null) as AudioStream
	var est_dur: float = _estimate_duration_sec(text)

	if clip != null and _player != null and is_instance_valid(_player) and not _is_headless:
		var clip_len: float = clip.get_length()
		if clip_len > 0.15:
			est_dur = clip_len
		_build_word_schedule(text, est_dur)
		_player.stream = clip
		_player.volume_db = _linear_to_db(master_volume)
		_player.play()
	else:
		_build_word_schedule(text, est_dur)
		if _tts_available and not _is_headless:
			_active_utterance_id = _next_utterance_id
			_next_utterance_id += 1
			var spoken: String = _to_natural_speech(text)
			var vol_pct: int = clampi(int(round(master_volume * 100.0)), 10, 100)
			DisplayServer.tts_speak(spoken, _tts_voice_id, vol_pct, 1.06, 0.90, _active_utterance_id, true)

	_active_duration = maxf(est_dur, MIN_UTTERANCE_SEC)
	_active_word_index = 0 if not _active_words.is_empty() else -1
	_speaking = true
	return true


func stop() -> void:
	_stop_backends()
	_clear_active_state()


func clear_cooldowns() -> void:
	_cooldowns.clear()


## Returns a snapshot dictionary consumed directly by HudOverlay for word-by-word highlighting.
func get_read_along_state() -> Dictionary:
	return {
		"speaking": _speaking,
		"cue_id": _active_cue_id,
		"text": _active_text,
		"sub": _active_sub,
		"color": _active_color,
		"words": _active_words.duplicate(),
		"word_index": _active_word_index,
		"progress": clampf(_active_elapsed / maxf(_active_duration, 0.01), 0.0, 1.0) if _speaking else 0.0,
		"backend": get_backend_label(),
	}


## Formats the read-along words into Godot BBCode with the active spoken word highlighted in bright gold.
static func format_read_along_bbcode(words: PackedStringArray, active_idx: int) -> String:
	if words.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range(words.size()):
		var w: String = words[i]
		if i == active_idx:
			parts.append("[font_size=38][color=#FFE84D][u]%s[/u][/color][/font_size]" % w)
		elif i < active_idx:
			parts.append("[font_size=32][color=#FFFFFF]%s[/color][/font_size]" % w)
		else:
			parts.append("[font_size=32][color=#FFE9C2]%s[/color][/font_size]" % w)
	return "[center]%s[/center]" % " ".join(parts)


# ==============================================================================
# INTERNAL HELPERS
# ==============================================================================

func _stop_backends() -> void:
	if _player != null and is_instance_valid(_player) and _player.playing:
		_player.stop()
	if _tts_available and not _is_headless:
		DisplayServer.tts_stop()


func _clear_active_state() -> void:
	_speaking = false
	_active_cue_id = ""
	_active_text = ""
	_active_sub = ""
	_active_priority = 0
	_active_words = PackedStringArray()
	_word_end_times = PackedFloat32Array()
	_word_char_starts = PackedInt32Array()
	_active_elapsed = 0.0
	_active_duration = 0.0
	_active_word_index = -1
	_used_tts_boundary = false


func _detect_native_tts() -> void:
	_tts_available = false
	_tts_voice_id = ""
	if _is_headless:
		return
	var voices: Array[Dictionary] = DisplayServer.tts_get_voices()
	if voices.is_empty():
		return
	_tts_voice_id = _pick_friendly_english_voice(voices)
	_tts_available = not _tts_voice_id.is_empty()
	if _tts_available and not _tts_boundary_connected:
		DisplayServer.tts_set_utterance_callback(
			DisplayServer.TTS_UTTERANCE_BOUNDARY,
			Callable(self, "_on_tts_boundary")
		)
		_tts_boundary_connected = true


func _on_tts_boundary(char_pos: int, utterance_id: int) -> void:
	if not _speaking or utterance_id != _active_utterance_id or _word_char_starts.is_empty():
		return
	_used_tts_boundary = true
	var idx: int = 0
	for i: int in range(_word_char_starts.size()):
		if char_pos >= _word_char_starts[i]:
			idx = i
		else:
			break
	_active_word_index = clampi(idx, 0, _active_words.size() - 1)


static func _pick_friendly_english_voice(voices: Array[Dictionary]) -> String:
	var best_id: String = ""
	var best_score: int = -1000
	for v: Dictionary in voices:
		var vid: String = String(v.get("id", ""))
		var lang: String = String(v.get("language", "")).to_lower()
		var vname: String = String(v.get("name", "")).to_lower()
		if vid.is_empty():
			continue
		var score: int = 0
		if lang.begins_with("en-gb") or lang.begins_with("en_gb"):
			score += 45
		elif lang.begins_with("en-us") or lang.begins_with("en_us"):
			score += 40
		elif lang == "en" or lang.begins_with("en"):
			score += 32
		# Avoid novelty / robotic variant suffixes from espeak-ng/speech-dispatcher
		if vname.contains("+"):
			score -= 20
		if vname.contains("demonic") or vname.contains("whisper") or vname.contains("croak") or vname.contains("half-life"):
			score -= 100
		if vname.contains("default") or vname.contains("samantha") or vname.contains("daniel") or vname.contains("google") or vname.contains("zira"):
			score += 15
		if score > best_score:
			best_score = score
			best_id = vid
	return best_id


func _build_word_schedule(text: String, total_duration: float) -> void:
	_active_words = PackedStringArray()
	_word_end_times = PackedFloat32Array()
	_word_char_starts = PackedInt32Array()

	var raw_tokens: PackedStringArray = text.strip_edges().split(" ", false)
	var weights: Array[float] = []
	var total_w: float = 0.0
	var cursor: int = 0
	for tok: String in raw_tokens:
		var clean_tok: String = tok.strip_edges()
		if clean_tok.is_empty():
			continue
		_active_words.append(clean_tok)
		var pos: int = text.find(clean_tok, cursor)
		_word_char_starts.append(pos if pos >= 0 else cursor)
		cursor = (pos + clean_tok.length()) if pos >= 0 else (cursor + clean_tok.length() + 1)

		var w: float = maxf(float(clean_tok.length()), 2.5)
		if clean_tok.ends_with("!") or clean_tok.ends_with(".") or clean_tok.ends_with(","):
			w += 2.2
		weights.append(w)
		total_w += w

	if total_w <= 0.001:
		return

	var accum: float = 0.0
	for w: float in weights:
		accum += (w / total_w) * total_duration
		_word_end_times.append(accum)


func _compute_word_index_for_time(t: float) -> int:
	if _active_words.is_empty():
		return -1
	for i: int in range(_word_end_times.size()):
		if t <= _word_end_times[i]:
			return i
	return _active_words.size() - 1


static func _estimate_duration_sec(text: String) -> float:
	var words: PackedStringArray = text.strip_edges().split(" ", false)
	var n: int = maxi(words.size(), 1)
	return maxf(float(n) * DEFAULT_WORD_SEC + 0.35, MIN_UTTERANCE_SEC)


static func _to_natural_speech(text: String) -> String:
	# Convert ALL CAPS sight-words to natural sentence-case so OS TTS doesn't spell acronyms
	var lower: String = text.to_lower()
	if lower.is_empty():
		return ""
	return lower[0].to_upper() + lower.substr(1)


static func _linear_to_db(lin: float) -> float:
	if lin <= 0.001:
		return -60.0
	return clampf(20.0 * (log(lin) / log(10.0)), -40.0, 0.0)
