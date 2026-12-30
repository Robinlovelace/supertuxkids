class_name SoundSynth
extends Node

## Zero-external-asset kid-friendly procedural audio synthesiser for SuperKidsKarts.
##
## Uses Godot's built-in AudioStreamGenerator + AudioStreamPlayer across Linux,
## Windows, macOS, and Android with zero external WAV/OGG assets or -dev libs.
## Automatically operates as a safe no-op for AudioServer output when running
## under --headless (DisplayServer.get_name() == "headless"), while keeping the
## pure waveform synthesiser callable for deterministic automated tests.

const MIX_RATE: float = 22050.0
const BUFFER_LENGTH_SEC: float = 0.08
const MAX_CONCURRENT_SFX: int = 8

const SUPPORTED_SFX: Array[String] = [
	"bumper_boing",
	"cone_boing",
	"star_collect",
	"checkpoint_ding",
	"lap_fanfare",
	"countdown_beep",
	"countdown_go",
	"turbo_whoosh",
	"bubble_pop",
	"confetti_pop",
	"magnet_hum",
	"lesson_complete",
	"ui_click",
]


class SfxVoice:
	extends RefCounted

	var kind: String = ""
	var time_sec: float = 0.0
	var duration_sec: float = 0.25
	var volume: float = 0.6
	var phase1: float = 0.0
	var phase2: float = 0.0
	var noise_state: int = 1234567
	var filter_y: float = 0.0

	func _init(p_kind: String, p_volume: float = 1.0, p_seed: int = 1234567) -> void:
		kind = p_kind
		volume = clampf(p_volume, 0.0, 1.5)
		noise_state = p_seed if p_seed != 0 else 1234567
		duration_sec = duration_for_kind(p_kind)

	static func duration_for_kind(p_kind: String) -> float:
		match p_kind:
			"bumper_boing":
				return 0.28
			"cone_boing":
				return 0.22
			"star_collect":
				return 0.36
			"checkpoint_ding":
				return 0.30
			"lap_fanfare":
				return 0.68
			"countdown_beep":
				return 0.18
			"countdown_go":
				return 0.36
			"turbo_whoosh":
				return 0.45
			"bubble_pop":
				return 0.14
			"confetti_pop":
				return 0.32
			"magnet_hum":
				return 0.50
			"lesson_complete":
				return 0.85
			"ui_click":
				return 0.055
			_:
				return 0.20

	func is_finished() -> bool:
		return time_sec >= duration_sec

	func next_noise() -> float:
		# Deterministic xorshift32 PRNG in [-1.0, +1.0]
		var x: int = noise_state & 0x7FFFFFFF
		x = x ^ ((x << 13) & 0x7FFFFFFF)
		x = x ^ (x >> 17)
		x = x ^ ((x << 5) & 0x7FFFFFFF)
		if x == 0:
			x = 0x13579BDF
		noise_state = x
		return (float(x & 0xFFFF) / 32767.5) - 1.0


# Public mixer controls
var muted: bool = false
var master_volume: float = 0.75
var motor_volume: float = 0.45
var sfx_volume: float = 0.85

# Electric RC motor state
var _target_speed_norm: float = 0.0
var _current_speed_norm: float = 0.0
var _target_throttle_effort: float = 0.0
var _turbo_active: bool = false
var _motor_phase: float = 0.0
var _motor_phase_2: float = 0.0

# Active one-shot SFX voices
var _voices: Array[SfxVoice] = []
var _voice_seed_counter: int = 101

# Godot AudioStreamPlayer nodes (null under --headless)
var _motor_player: AudioStreamPlayer = null
var _motor_playback: AudioStreamGeneratorPlayback = null
var _sfx_player: AudioStreamPlayer = null
var _sfx_playback: AudioStreamGeneratorPlayback = null
var _audio_active: bool = false
var _shutdown: bool = false


func _ready() -> void:
	if _shutdown or is_headless():
		_audio_active = false
		return
	_setup_audio_players()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		shutdown()


func _exit_tree() -> void:
	shutdown()


## Cleanly stops and frees both procedural AudioStreamPlayers and drops playback
## references so AudioServer releases AudioStreamGenerator instances before exit.
func shutdown() -> void:
	if _shutdown:
		return
	_shutdown = true
	var had_active_players: bool = (
		(_motor_player != null and is_instance_valid(_motor_player))
		or (_sfx_player != null and is_instance_valid(_sfx_player))
		or _motor_playback != null
		or _sfx_playback != null
	)
	_audio_active = false
	stop_motor()
	_voices.clear()

	if _motor_player != null and is_instance_valid(_motor_player):
		_motor_player.stop()
	if _sfx_player != null and is_instance_valid(_sfx_player):
		_sfx_player.stop()

	_motor_playback = null
	_sfx_playback = null

	if _motor_player != null and is_instance_valid(_motor_player):
		_motor_player.stream = null
		if _motor_player.get_parent() == self:
			remove_child(_motor_player)
		_motor_player.free()
	_motor_player = null

	if _sfx_player != null and is_instance_valid(_sfx_player):
		_sfx_player.stream = null
		if _sfx_player.get_parent() == self:
			remove_child(_sfx_player)
		_sfx_player.free()
	_sfx_player = null

	# Allow Godot's AudioServer mix thread to complete its ~10 ms stop fade-out
	# so AudioServer::update() reaps both AudioStreamGeneratorPlayback entries
	# before SceneTree exits (eliminates graphical ObjectDB leaks on exit).
	if had_active_players and not is_headless():
		var drain_ms: int = clampi(int(ceil(AudioServer.get_output_latency() * 1000.0)) + 40, 50, 120)
		OS.delay_msec(drain_ms)


func _process(_delta: float) -> void:
	if _shutdown or not _audio_active:
		return
	_pump_motor_audio()
	_pump_sfx_audio()


func _setup_audio_players() -> void:
	var motor_gen := AudioStreamGenerator.new()
	motor_gen.mix_rate = MIX_RATE
	motor_gen.buffer_length = BUFFER_LENGTH_SEC

	_motor_player = AudioStreamPlayer.new()
	_motor_player.name = "RcMotorPlayer"
	_motor_player.stream = motor_gen
	add_child(_motor_player)
	_motor_player.play()
	_motor_playback = _motor_player.get_stream_playback() as AudioStreamGeneratorPlayback

	var sfx_gen := AudioStreamGenerator.new()
	sfx_gen.mix_rate = MIX_RATE
	sfx_gen.buffer_length = BUFFER_LENGTH_SEC

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "KidSfxPlayer"
	_sfx_player.stream = sfx_gen
	add_child(_sfx_player)
	_sfx_player.play()
	_sfx_playback = _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback

	_audio_active = (_motor_playback != null and _sfx_playback != null)


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func get_supported_sfx() -> PackedStringArray:
	var out := PackedStringArray()
	for s: String in SUPPORTED_SFX:
		out.append(s)
	return out


func set_muted(value: bool) -> void:
	muted = value


func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)


func set_motor_volume(value: float) -> void:
	motor_volume = clampf(value, 0.0, 1.0)


func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)


## Smoothly updates the cheerful electric RC motor hum from kart telemetry.
func update_motor(
	speed_abs: float,
	max_speed: float = 15.5,
	throttle: float = 0.0,
	turbo_active: bool = false
) -> void:
	var denom: float = maxf(max_speed, 0.1)
	_target_speed_norm = clampf(absf(speed_abs) / denom, 0.0, 1.25)
	_target_throttle_effort = clampf(absf(throttle), 0.0, 1.0)
	_turbo_active = turbo_active


func stop_motor() -> void:
	_target_speed_norm = 0.0
	_target_throttle_effort = 0.0
	_turbo_active = false


## Triggers a kid-friendly one-shot procedural SFX by event name.
## Returns true if kind is recognised, false otherwise.
func play_sfx(kind: String, volume_scale: float = 1.0) -> bool:
	var clean_kind: String = kind.strip_edges().to_lower()
	if not SUPPORTED_SFX.has(clean_kind):
		return false
	if _voices.size() >= MAX_CONCURRENT_SFX:
		_voices.pop_front()
	_voice_seed_counter = (_voice_seed_counter * 1103515245 + 12345) & 0x7FFFFFFF
	_voices.append(SfxVoice.new(clean_kind, volume_scale, _voice_seed_counter))
	return true


## Resolves either a canonical SFX name or a common simulation gameplay event name
## to one of SUPPORTED_SFX (or "" if unrecognised).
static func resolve_event_to_sfx(event_name: String) -> String:
	var key: String = event_name.strip_edges().to_lower()
	if SUPPORTED_SFX.has(key):
		return key
	match key:
		"wall_bump", "wall_hit", "kart_bump", "bumper":
			return "bumper_boing"
		"cone_hit", "cone_tip", "cone_bump":
			return "cone_boing"
		"item_pickup", "pickup", "star_pickup", "star":
			return "star_collect"
		"checkpoint", "cp_clear", "gate_clear":
			return "checkpoint_ding"
		"lap_complete", "lap", "race_finish", "finish":
			return "lap_fanfare"
		"countdown_3", "countdown_2", "countdown_1":
			return "countdown_beep"
		"go", "race_start":
			return "countdown_go"
		"boost_pad", "turbo_star", "turbo":
			return "turbo_whoosh"
		"bubble_shield", "bubble_block", "bubble_bump":
			return "bubble_pop"
		"confetti_slow", "confetti_drop", "confetti_hit":
			return "confetti_pop"
		"friendly_magnet", "magnet_start", "magnet":
			return "magnet_hum"
		"lesson_pass", "badge_earned":
			return "lesson_complete"
		"click", "button_click", "select":
			return "ui_click"
		_:
			return ""


## Convenience batch dispatcher for simulation event arrays (Strings or Dictionaries).
func consume_sim_events(events: Array) -> int:
	var played: int = 0
	for ev: Variant in events:
		var ev_kind: String = ""
		if ev is String:
			ev_kind = ev as String
		elif ev is Dictionary:
			var d := ev as Dictionary
			if d.has("sfx"):
				ev_kind = String(d["sfx"])
			elif d.has("kind"):
				ev_kind = String(d["kind"])
			elif d.has("type"):
				ev_kind = String(d["type"])
		var resolved: String = resolve_event_to_sfx(ev_kind)
		if resolved != "" and play_sfx(resolved):
			played += 1
	return played


func get_active_voice_count() -> int:
	return _voices.size()


func clear_sfx() -> void:
	_voices.clear()


# ==============================================================================
# PURE PROCEDURAL WAVEFORM SYNTHESIS (CALLABLE HEADLESS FOR VERIFICATION)
# ==============================================================================

## Generates `frame_count` stereo samples of the gentle electric RC motor hum.
## Output samples are guaranteed finite and bounded strictly in [-1.0, 1.0].
func generate_motor_samples(frame_count: int) -> PackedVector2Array:
	var n: int = maxi(frame_count, 0)
	var buf := PackedVector2Array()
	buf.resize(n)
	if n == 0:
		return buf

	var dt: float = 1.0 / MIX_RATE
	var smooth_alpha: float = 1.0 - exp(-12.0 * dt)
	var gain_global: float = 0.0 if muted else clampf(master_volume * motor_volume, 0.0, 1.0)

	for i: int in range(n):
		_current_speed_norm = lerpf(_current_speed_norm, _target_speed_norm, smooth_alpha)
		var spd: float = clampf(_current_speed_norm, 0.0, 1.25)

		# Stay silent when parked; gentle smooth fade-in once wheels roll
		var env: float = clampf((spd - 0.01) / 0.14, 0.0, 1.0)
		var base_amp: float = env * (0.11 + 0.12 * minf(spd, 1.0) + 0.04 * _target_throttle_effort)
		var amp: float = base_amp * gain_global

		# Warm electric RC whine: soft fundamental + triangle + quiet harmonic
		var freq: float = 98.0 + 195.0 * minf(spd, 1.0) + (38.0 if _turbo_active else 0.0)
		_motor_phase = fposmod(_motor_phase + freq * dt, 1.0)
		_motor_phase_2 = fposmod(_motor_phase_2 + (freq * 2.005) * dt, 1.0)

		var sine_w: float = sin(_motor_phase * TAU)
		var tri_w: float = _triangle(_motor_phase)
		var harm_w: float = sin(_motor_phase_2 * TAU)

		var sample: float = (0.56 * sine_w + 0.34 * tri_w + 0.10 * harm_w) * amp
		sample = _safe_sample(sample)
		buf[i] = Vector2(sample, sample)

	return buf


## Generates `frame_count` stereo samples mixing all currently active SFX voices.
func generate_sfx_samples(frame_count: int) -> PackedVector2Array:
	var n: int = maxi(frame_count, 0)
	var buf := PackedVector2Array()
	buf.resize(n)
	if n == 0:
		return buf

	var dt: float = 1.0 / MIX_RATE
	var gain_global: float = 0.0 if muted else clampf(master_volume * sfx_volume, 0.0, 1.0)

	for i: int in range(n):
		if _voices.is_empty():
			buf[i] = Vector2.ZERO
			continue
		var mix: float = 0.0
		var v_idx: int = _voices.size() - 1
		while v_idx >= 0:
			var voice: SfxVoice = _voices[v_idx]
			mix += _sample_voice(voice, dt) * voice.volume
			voice.time_sec += dt
			if voice.is_finished():
				_voices.remove_at(v_idx)
			v_idx -= 1
		var out: float = _safe_sample(tanh(mix * gain_global * 1.15))
		buf[i] = Vector2(out, out)

	return buf


## Pure helper: synthesises a full standalone waveform for any supported SFX kind
## without mutating live voices or requiring an audio output device.
func render_sfx_buffer(kind: String, max_seconds: float = 1.5) -> PackedVector2Array:
	var clean_kind: String = kind.strip_edges().to_lower()
	if not SUPPORTED_SFX.has(clean_kind):
		return PackedVector2Array()
	var voice := SfxVoice.new(clean_kind, 1.0, 424242)
	var total_sec: float = minf(voice.duration_sec, maxf(max_seconds, 0.05))
	var frames: int = maxi(int(ceil(total_sec * MIX_RATE)), 1)
	var buf := PackedVector2Array()
	buf.resize(frames)
	var dt: float = 1.0 / MIX_RATE
	var gain: float = clampf(master_volume * sfx_volume, 0.0, 1.0)
	for i: int in range(frames):
		var raw_s: float = _sample_voice(voice, dt)
		voice.time_sec += dt
		var s: float = _safe_sample(tanh(raw_s * gain * 1.15))
		buf[i] = Vector2(s, s)
	return buf


func _pump_motor_audio() -> void:
	if _motor_playback == null:
		return
	var avail: int = _motor_playback.get_frames_available()
	if avail > 0:
		_motor_playback.push_buffer(generate_motor_samples(avail))


func _pump_sfx_audio() -> void:
	if _sfx_playback == null:
		return
	var avail: int = _sfx_playback.get_frames_available()
	if avail > 0:
		_sfx_playback.push_buffer(generate_sfx_samples(avail))


static func _duration_for_kind(kind: String) -> float:
	return SfxVoice.duration_for_kind(kind)


static func _triangle(phase: float) -> float:
	var p: float = fposmod(phase, 1.0)
	if p < 0.25:
		return p * 4.0
	elif p < 0.75:
		return 2.0 - p * 4.0
	else:
		return p * 4.0 - 4.0


static func _safe_sample(x: float) -> float:
	if not is_finite(x):
		return 0.0
	return clampf(x, -1.0, 1.0)


static func _env_ad(t: float, dur: float, attack: float = 0.008) -> float:
	if t < 0.0 or t >= dur:
		return 0.0
	var a: float = clampf(t / maxf(attack, 0.001), 0.0, 1.0)
	var d: float = clampf(1.0 - (t / maxf(dur, 0.001)), 0.0, 1.0)
	return a * d * d


static func _env_note(t: float, dur: float, attack: float = 0.005, release: float = 0.012) -> float:
	if t <= 0.0 or t >= dur:
		return 0.0
	var a: float = clampf(t / maxf(attack, 0.001), 0.0, 1.0)
	var rel: float = clampf((dur - t) / maxf(release, 0.001), 0.0, 1.0)
	var decay: float = clampf(1.0 - (t / maxf(dur, 0.001)), 0.0, 1.0)
	var body: float = 0.30 + 0.70 * decay * decay
	return a * rel * body


static func _sample_voice(v: SfxVoice, dt: float) -> float:
	var t: float = v.time_sec
	var dur: float = v.duration_sec
	if t >= dur:
		return 0.0
	var u: float = clampf(t / maxf(dur, 0.001), 0.0, 1.0)

	match v.kind:
		"bumper_boing":
			# Soft bouncy foam-rail boing: gentle pitch bounce 155 -> 290 Hz + wobble
			var f: float = 155.0 + 135.0 * sin(u * PI) + 22.0 * sin(t * 48.0)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.006)
			return (0.72 * sin(v.phase1 * TAU) + 0.28 * _triangle(v.phase1)) * env * 0.70

		"cone_boing":
			# Playful higher rubbery cone tip boing
			var f: float = 280.0 + 220.0 * sin(u * PI * 0.85) + 35.0 * sin(t * 62.0)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.005)
			return (0.68 * sin(v.phase1 * TAU) + 0.32 * _triangle(v.phase1)) * env * 0.65

		"star_collect":
			# Cheerful 3-note bright major arpeggio: C6 (1046.5) -> E6 (1318.5) -> G6 (1568.0)
			var notes: Array[float] = [1046.5, 1318.5, 1568.0]
			var step_s: float = 0.09
			var idx: int = clampi(int(t / step_s), 0, 2)
			var local_t: float = t - float(idx) * step_s
			var note_dur: float = (dur - 2.0 * step_s) if idx == 2 else step_s
			var f: float = notes[idx]
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + (f * 2.0) * dt, 1.0)
			var env: float = _env_note(local_t, note_dur, 0.005, 0.012)
			return (0.78 * sin(v.phase1 * TAU) + 0.22 * sin(v.phase2 * TAU)) * env * 0.62

		"checkpoint_ding":
			# Friendly two-tone bell ding: G5 (784) -> C6 (1046.5)
			var split_s: float = 0.11
			var first_note: bool = t < split_s
			var f: float = 784.0 if first_note else 1046.5
			var lt: float = t if first_note else (t - split_s)
			var note_dur: float = split_s if first_note else (dur - split_s)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + (f * 2.0) * dt, 1.0)
			var env: float = _env_note(lt, note_dur, 0.005, 0.012)
			return (0.75 * sin(v.phase1 * TAU) + 0.25 * _triangle(v.phase2)) * env * 0.60

		"lap_fanfare":
			# 4-note celebratory rising fanfare: C5 -> E5 -> G5 -> C6
			var notes: Array[float] = [523.25, 659.25, 783.99, 1046.5]
			var step_s: float = 0.13
			var idx: int = clampi(int(t / step_s), 0, 3)
			var lt: float = t - float(idx) * step_s
			var note_dur: float = (dur - 3.0 * step_s) if idx == 3 else step_s
			var f: float = notes[idx]
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + (f * 1.5) * dt, 1.0)
			var env: float = _env_note(lt, note_dur, 0.006, 0.014)
			return (0.70 * sin(v.phase1 * TAU) + 0.20 * _triangle(v.phase1) + 0.10 * sin(v.phase2 * TAU)) * env * 0.68

		"countdown_beep":
			# Crisp warm A4 (440 Hz) start-light beep
			v.phase1 = fposmod(v.phase1 + 440.0 * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.006)
			return (0.75 * sin(v.phase1 * TAU) + 0.25 * _triangle(v.phase1)) * env * 0.62

		"countdown_go":
			# Bright happy GO! chord (A5 880 Hz + C#6 1108.7 Hz)
			v.phase1 = fposmod(v.phase1 + 880.0 * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + 1108.73 * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.005)
			return (0.60 * sin(v.phase1 * TAU) + 0.40 * sin(v.phase2 * TAU)) * env * 0.68

		"turbo_whoosh":
			# Upward airy whoosh + shimmering rising synth sweep
			var f: float = lerpf(260.0, 960.0, u * u)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			var raw_n: float = v.next_noise()
			var cutoff: float = lerpf(0.08, 0.35, sin(u * PI))
			v.filter_y = lerpf(v.filter_y, raw_n, cutoff)
			var env: float = sin(u * PI)
			return (0.45 * sin(v.phase1 * TAU) + 0.55 * v.filter_y) * env * 0.65

		"bubble_pop":
			# Glossy quick upward soap-bubble pop
			var f: float = lerpf(320.0, 1280.0, u * u)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.003)
			return sin(v.phase1 * TAU) * env * 0.72

		"confetti_pop":
			# Soft party popper burst + cheerful two-note sparkle ping
			var raw_n: float = v.next_noise()
			v.filter_y = lerpf(v.filter_y, raw_n, 0.25)
			var pop_env: float = _env_ad(t, 0.08, 0.002)
			var ping_env: float = 0.0
			var f: float = 920.0
			if t >= 0.04 and t < 0.16:
				f = 920.0
				ping_env = _env_note(t - 0.04, 0.12, 0.004, 0.010)
			elif t >= 0.16:
				f = 1240.0
				ping_env = _env_note(t - 0.16, dur - 0.16, 0.004, 0.012)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			return (v.filter_y * pop_env * 0.55 + sin(v.phase1 * TAU) * ping_env * 0.45) * 0.72

		"magnet_hum":
			# Warm friendly oscillating magnetic shimmer (330 Hz + gentle 9 Hz vibrato)
			var f: float = 330.0 + 36.0 * sin(t * 9.0 * TAU)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + (f * 1.5) * dt, 1.0)
			var env: float = sin(u * PI)
			return (0.68 * sin(v.phase1 * TAU) + 0.32 * sin(v.phase2 * TAU)) * env * 0.52

		"lesson_complete":
			# Joyful 5-note victory jingle: C5 -> E5 -> G5 -> B5 -> C6
			var notes: Array[float] = [523.25, 659.25, 783.99, 987.77, 1046.5]
			var step_s: float = 0.13
			var idx: int = clampi(int(t / step_s), 0, 4)
			var lt: float = t - float(idx) * step_s
			var note_dur: float = (dur - 4.0 * step_s) if idx == 4 else step_s
			var f: float = notes[idx]
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			v.phase2 = fposmod(v.phase2 + (f * 2.0) * dt, 1.0)
			var env: float = _env_note(lt, note_dur, 0.005, 0.014)
			return (0.72 * sin(v.phase1 * TAU) + 0.18 * _triangle(v.phase1) + 0.10 * sin(v.phase2 * TAU)) * env * 0.68

		"ui_click":
			# Crisp soft wooden/bubble UI click (~55 ms)
			var f: float = lerpf(740.0, 520.0, u)
			v.phase1 = fposmod(v.phase1 + f * dt, 1.0)
			var env: float = _env_ad(t, dur, 0.002)
			return (0.80 * sin(v.phase1 * TAU) + 0.20 * _triangle(v.phase1)) * env * 0.55

		_:
			return 0.0
