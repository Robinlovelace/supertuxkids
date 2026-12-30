class_name LanMultiplayer
extends RefCounted

## Zero-server host-on-device LAN Multiplayer for SuperKidsKarts.
##
## Architecture (pure RefCounted GDScript, zero SceneTree / Node dependencies):
##   - UDP LAN Discovery (default port 45871): host broadcasts compact JSON beacons
##     every 0.5 s with 4-digit room code, host name, track ID, player count (x/4),
##     and game port (default 45872). Clients listen with 3.0 s stale expiry and also
##     support direct manual IP join fallback.
##   - Lightweight PacketPeerUDP game transport (default port 45872): works cleanly
##     across Linux, Windows, macOS, Android Wi-Fi, and headless loopback tests.
##   - Compact 12-byte client input frames sent at 60 Hz:
##       tick: u32, throttle_i16: s16, steer_i16: s16, buttons_u8: u8, governor_u8: u8, pad: u16
##   - Authoritative host steps RaceWorld from combined host + remote client inputs and
##     broadcasts RaceWorld.pack_snapshot() at 25 Hz.
##   - Client buffers incoming snapshots and applies smooth 80 ms interpolation with
##     angle-wrapped yaw blending and graceful heartbeat/disconnect timeout handling.

signal room_discovered(room: Dictionary)
signal rooms_updated(rooms: Array[Dictionary])
signal lobby_updated(lobby: Dictionary)
signal peer_joined(peer_id: int, player_name: String)
signal peer_left(peer_id: int, reason: String)
signal match_started(config: Dictionary)
signal disconnected(reason: String)

enum Role { IDLE = 0, HOST = 1, CLIENT = 2 }
enum NetState { DISCONNECTED = 0, DISCOVERING = 1, CONNECTING = 2, LOBBY = 3, IN_RACE = 4 }

const DEFAULT_DISCOVERY_PORT: int = 45871
const DEFAULT_GAME_PORT: int = 45872
const BEACON_INTERVAL_SEC: float = 0.5
const BEACON_STALE_SEC: float = 3.0
const INPUT_SEND_HZ: float = 60.0
const INPUT_SEND_INTERVAL_SEC: float = 1.0 / 60.0
const SNAPSHOT_SEND_HZ: float = 25.0
const SNAPSHOT_SEND_INTERVAL_SEC: float = 1.0 / 25.0
const INTERP_DELAY_SEC: float = 0.080
const PEER_TIMEOUT_SEC: float = 5.0
const HEARTBEAT_INTERVAL_SEC: float = 0.5
const JOIN_RETRY_INTERVAL_SEC: float = 0.25
const LOBBY_SYNC_INTERVAL_SEC: float = 0.30
const MAX_SNAPSHOT_BUFFER: int = 32
const INPUT_FRAME_BYTES: int = 12
const MAX_CTRL_PACKET_BYTES: int = 2048
const MAX_SNAPSHOT_PACKET_BYTES: int = SimConstants.SNAPSHOT_MAX_BYTES
const MAX_PACKETS_PER_POLL: int = 64
const MAX_DISCOVERED_ROOMS: int = 16
const RESULTS_KEEPALIVE_INTERVAL_SEC: float = 0.20

const BEACON_MAGIC: String = "SKK1"
const CTRL_MAGIC: String = "SKKC"

# 12-byte client input frame button bitmask
const BTN_POWERUP: int = 1 << 0
const BTN_RESET: int = 1 << 1
const BTN_CAMERA: int = 1 << 2
const BTN_GOV_CYCLE: int = 1 << 3
const GOV_UNCHANGED: int = 255


class PeerRecord:
	extends RefCounted
	var peer_id: int = 0
	var kart_id: int = 0
	var player_name: String = "Player"
	var ip: String = ""
	var port: int = 0
	var is_host: bool = false
	var ready: bool = false
	var palette_index: int = 0
	var last_seen_s: float = 0.0
	var last_input_tick: int = -1
	var latest_input: KartPhysics.KartInput = KartPhysics.KartInput.new()
	var pending_powerup: bool = false
	var pending_reset: bool = false
	var latest_governor_direct: int = -1
	var pending_governor_cycle: bool = false

	func to_lobby_dict() -> Dictionary:
		return {
			"peer_id": peer_id,
			"kart_id": kart_id,
			"name": player_name,
			"is_host": is_host,
			"ready": ready,
			"palette_index": palette_index,
		}


class KartSnap:
	extends RefCounted
	var kart_id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var speed: float = 0.0
	var steer_angle: float = 0.0
	var lap: int = 1
	var checkpoints_cleared: int = 0
	var rank: int = 1
	var held_powerup: int = 0
	var finished: bool = false
	var braking: bool = false
	var is_wrong_way: bool = false
	var turbo_timer: float = 0.0
	var bubble_timer: float = 0.0
	var confetti_slow_timer: float = 0.0
	var magnet_timer: float = 0.0
	var boost_pad_timer: float = 0.0
	var roll_rad: float = 0.0
	var pitch_rad: float = 0.0
	var lap_timer: float = 0.0
	var best_lap_time: float = 0.0
	var finish_time: float = 0.0
	var magnet_target_id: int = -1


class SnapshotSample:
	extends RefCounted
	var valid: bool = false
	var match_epoch: int = 0
	var sim_tick: int = 0
	var host_time_s: float = 0.0
	var recv_time_s: float = 0.0
	var race_state: int = 0
	var governor_index: int = 1
	var track_id: String = "backyard_oval"
	var countdown_timer: float = 0.0
	var race_elapsed: float = 0.0
	var karts_by_id: Dictionary = {}  # int kart_id -> KartSnap
	var kart_order: Array[int] = []
	var raw_bytes: PackedByteArray = PackedByteArray()


# Public observable state
var role: Role = Role.IDLE
var net_state: NetState = NetState.DISCONNECTED
var room_code: String = ""
var host_name: String = "Host"
var local_player_name: String = "Player"
var local_peer_id: int = -1
var local_kart_id: int = -1
var local_ready: bool = false
var track_id: String = "backyard_oval"
var governor_index: int = SimConstants.GovernorLevel.CRUISER
var target_laps: int = SimConstants.DEFAULT_LAPS
var ai_fill_count: int = 0
var game_port: int = DEFAULT_GAME_PORT
var discovery_port: int = DEFAULT_DISCOVERY_PORT
var connected_host_ip: String = ""
var last_error: String = ""

# Configurable for testing / LAN routing
var broadcast_target_ip: String = "255.255.255.255"
var interp_delay_sec: float = INTERP_DELAY_SEC
var peer_timeout_sec: float = PEER_TIMEOUT_SEC

# Telemetry counters (helpful for HUD & tests)
var packets_sent: int = 0
var packets_received: int = 0
var snapshots_sent: int = 0
var snapshots_received: int = 0
var input_frames_sent: int = 0
var input_frames_received: int = 0
var last_rtt_ms: float = 0.0

# Internal sockets
var _game_udp: PacketPeerUDP = null
var _beacon_tx_udp: PacketPeerUDP = null
var _discovery_rx_udp: PacketPeerUDP = null

# Clocks and timers (deterministic local_clock_s driven by poll(dt))
var _clock_s: float = 0.0
var _beacon_accum: float = 0.0
var _snapshot_accum: float = 0.0
var _input_accum: float = 0.0
var _heartbeat_accum: float = 0.0
var _lobby_sync_accum: float = 0.0
var _join_retry_accum: float = 0.0
var _last_host_heard_s: float = 0.0
var _ping_seq: int = 0
var _last_ping_sent_s: float = 0.0

# Host peer table & client lobby mirror
var _peers: Dictionary = {}        # int peer_id -> PeerRecord
var _addr_to_peer: Dictionary = {} # String "ip:port" -> int peer_id
var _next_peer_id: int = 1
var _client_lobby_players: Array[Dictionary] = []

# Discovered LAN rooms (String key "ip:port" -> Dictionary)
var _discovered_rooms: Dictionary = {}

# Client 80 ms snapshot interpolation ring buffer
var _snapshot_buffer: Array[SnapshotSample] = []
var _render_host_time_s: float = 0.0
var _render_clock_ready: bool = false
var _last_client_input_tick: int = 0
var _queued_powerup_edge: bool = false
var _queued_reset_edge: bool = false

# Match epoch tracking, host world reference (for dropped-peer AI fallback), and results keepalive
var _host_match_epoch: int = 0
var _client_match_epoch: int = -1
var _host_world: RaceWorld = null
var _results_keepalive_accum: float = 0.0

# Client SFX transition tracking (synthesises audio cues once per authoritative snapshot)
var _sfx_state_primed: bool = false
var _sfx_last_snap_tick: int = -1
var _sfx_prev_race_state: int = -1
var _sfx_prev_countdown_digit: int = 0
var _sfx_prev_karts: Dictionary = {}


# PacketPeerUDP instances automatically release their OS sockets on RefCounted GC;
# callers should also call leave() and stop_discovery() for immediate deterministic cleanup.


# ==============================================================================
# Static Wire Codecs (Beacon JSON, 12-Byte Input Frame, Snapshot Parser)
# ==============================================================================

## Encode a compact LAN discovery beacon packet.
static func encode_beacon(info: Dictionary) -> PackedByteArray:
	var payload: Dictionary = {
		"m": BEACON_MAGIC,
		"code": String(info.get("room_code", "0000")),
		"host": String(info.get("host_name", "Host")).left(24),
		"track": String(info.get("track_id", "backyard_oval")),
		"gov": clampi(int(info.get("governor_index", 1)), 0, 3),
		"players": clampi(int(info.get("player_count", 1)), 1, SimConstants.MAX_KARTS),
		"max": clampi(int(info.get("max_players", SimConstants.MAX_KARTS)), 1, SimConstants.MAX_KARTS),
		"port": int(info.get("game_port", DEFAULT_GAME_PORT)),
		"state": String(info.get("state", "lobby")),
	}
	return JSON.stringify(payload).to_utf8_buffer()


## Decode a LAN discovery beacon packet. Returns {} if invalid.
static func decode_beacon(data: PackedByteArray) -> Dictionary:
	if data.is_empty() or data.size() > 1024:
		return {}
	var text: String = data.get_string_from_utf8().strip_edges()
	if not text.begins_with("{") or not text.ends_with("}"):
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var parsed: Variant = json.data
	if not (parsed is Dictionary):
		return {}
	var d: Dictionary = parsed as Dictionary
	if String(d.get("m", "")) != BEACON_MAGIC:
		return {}
	var code: String = String(d.get("code", ""))
	if code.length() != 4:
		return {}
	var gport: int = clampi(int(d.get("port", DEFAULT_GAME_PORT)), 1, 65535)
	return {
		"room_code": code,
		"host_name": String(d.get("host", "Host")),
		"track_id": String(d.get("track", "backyard_oval")),
		"governor_index": clampi(int(d.get("gov", 1)), 0, 3),
		"player_count": clampi(int(d.get("players", 1)), 1, SimConstants.MAX_KARTS),
		"max_players": clampi(int(d.get("max", SimConstants.MAX_KARTS)), 1, SimConstants.MAX_KARTS),
		"game_port": gport,
		"port": gport,
		"state": String(d.get("state", "lobby")),
	}


## Pack exact 12-byte little-endian client input frame:
##   u32 tick | s16 throttle_i16 | s16 steer_i16 | u8 buttons_u8 | u8 governor_u8 | u16 pad
static func pack_input_frame(
	tick: int,
	throttle: float,
	steer: float,
	buttons_u8: int = 0,
	governor_u8: int = GOV_UNCHANGED,
	pad: int = 0
) -> PackedByteArray:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var t_i16: int = clampi(int(round(clampf(throttle, -1.0, 1.0) * 32767.0)), -32767, 32767)
	var s_i16: int = clampi(int(round(clampf(steer, -1.0, 1.0) * 32767.0)), -32767, 32767)
	sp.put_u32(maxi(tick, 0))
	sp.put_16(t_i16)
	sp.put_16(s_i16)
	sp.put_u8(buttons_u8 & 0xFF)
	sp.put_u8(governor_u8 & 0xFF)
	sp.put_u16(pad & 0xFFFF)
	return sp.data_array


## Unpack an exact 12-byte client input frame. Returns {} if invalid size.
static func unpack_input_frame(data: PackedByteArray) -> Dictionary:
	if data.size() != INPUT_FRAME_BYTES:
		return {}
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = data
	var tick: int = sp.get_u32()
	var t_i16: int = sp.get_16()
	var s_i16: int = sp.get_16()
	var buttons: int = sp.get_u8()
	var gov: int = sp.get_u8()
	var pad: int = sp.get_u16()
	return {
		"tick": tick,
		"throttle": clampf(float(t_i16) / 32767.0, -1.0, 1.0),
		"steer": clampf(float(s_i16) / 32767.0, -1.0, 1.0),
		"throttle_i16": t_i16,
		"steer_i16": s_i16,
		"buttons_u8": buttons,
		"powerup_pressed": (buttons & BTN_POWERUP) != 0,
		"reset_pressed": (buttons & BTN_RESET) != 0,
		"camera_pressed": (buttons & BTN_CAMERA) != 0,
		"governor_cycle": (buttons & BTN_GOV_CYCLE) != 0,
		"governor_u8": gov,
		"governor_direct": gov if gov < SimConstants.GOVERNOR_COUNT else -1,
		"pad": pad,
	}


## Parse a binary RaceWorld.pack_snapshot() v2 payload into a SnapshotSample for interpolation.
## Validates ALL bounds, unique kart IDs, and exact packet length before marking sample.valid = true.
static func parse_snapshot_sample(data: PackedByteArray, p_recv_time_s: float = 0.0) -> SnapshotSample:
	var sample := SnapshotSample.new()
	if data.size() < SimConstants.SNAPSHOT_HEADER_BYTES + 4 or data.size() > MAX_SNAPSHOT_PACKET_BYTES:
		return sample

	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = data

	var magic: int = sp.get_u16()
	var version: int = sp.get_u8()
	if magic != SimConstants.SNAPSHOT_MAGIC or version != SimConstants.SNAPSHOT_VERSION:
		return sample

	var snap_epoch: int = sp.get_u8()
	var snap_tick: int = sp.get_u32()
	var snap_state: int = sp.get_u8()
	var snap_gov: int = sp.get_u8()
	var track_idx: int = sp.get_u8()
	var cd_ms: int = sp.get_u16()
	var elapsed_cs: int = sp.get_u16()
	var kart_count: int = sp.get_u8()

	if snap_state > int(SimConstants.RaceState.TUTORIAL):
		return sample
	if snap_gov >= SimConstants.GOVERNOR_COUNT:
		return sample
	if track_idx >= TrackData.TRACK_IDS.size():
		return sample
	if kart_count < 1 or kart_count > SimConstants.MAX_KARTS:
		return sample

	var base_bytes: int = SimConstants.SNAPSHOT_HEADER_BYTES + kart_count * SimConstants.SNAPSHOT_KART_BYTES + 4
	if data.size() < base_bytes:
		return sample

	var parsed_karts: Dictionary = {}
	var parsed_order: Array[int] = []
	for _i: int in range(kart_count):
		var kid: int = sp.get_u8()
		if kid < 0 or kid >= kart_count or parsed_karts.has(kid):
			return sample

		var ks := KartSnap.new()
		ks.kart_id = kid
		ks.pos = Vector2(float(sp.get_16()) / 100.0, float(sp.get_16()) / 100.0)
		ks.yaw = float(sp.get_16()) / 10000.0
		ks.speed = float(sp.get_16()) / 100.0
		ks.steer_angle = float(sp.get_16()) / 10000.0
		ks.lap = sp.get_u8()
		ks.checkpoints_cleared = sp.get_u8()
		ks.rank = maxi(sp.get_u8(), 1)
		var held_raw: int = sp.get_u8()
		if held_raw > int(SimConstants.PowerupType.FRIENDLY_MAGNET):
			return sample
		ks.held_powerup = held_raw

		var flags: int = sp.get_u8()
		ks.finished = (flags & (1 << 0)) != 0
		ks.braking = (flags & (1 << 1)) != 0
		ks.is_wrong_way = (flags & (1 << 2)) != 0

		ks.turbo_timer = float(sp.get_u8()) / 10.0
		ks.bubble_timer = float(sp.get_u8()) / 10.0
		ks.confetti_slow_timer = float(sp.get_u8()) / 10.0
		ks.magnet_timer = float(sp.get_u8()) / 10.0
		ks.boost_pad_timer = float(sp.get_u8()) / 10.0
		ks.roll_rad = float(sp.get_16()) / 1000.0
		ks.pitch_rad = float(sp.get_16()) / 1000.0
		ks.lap_timer = float(sp.get_u16()) / 100.0
		ks.best_lap_time = float(sp.get_u16()) / 100.0
		ks.finish_time = float(sp.get_u16()) / 100.0
		var mag_tgt: int = sp.get_8()
		if mag_tgt < -1 or mag_tgt >= kart_count:
			return sample
		ks.magnet_target_id = mag_tgt

		parsed_karts[kid] = ks
		parsed_order.append(kid)

	var pad_count: int = sp.get_u8()
	var _pad_mask: int = sp.get_u16()
	if pad_count > 16:
		return sample

	var conf_count: int = sp.get_u8()
	if conf_count > SimConstants.SNAPSHOT_MAX_CONFETTI:
		return sample
	if data.size() != base_bytes + conf_count * 5:
		return sample

	sample.valid = true
	sample.match_epoch = snap_epoch
	sample.sim_tick = snap_tick
	sample.host_time_s = float(snap_tick) * SimConstants.FIXED_DT
	sample.recv_time_s = p_recv_time_s
	sample.race_state = snap_state
	sample.governor_index = snap_gov
	sample.track_id = TrackData.TRACK_IDS[track_idx]
	sample.countdown_timer = float(cd_ms) / 1000.0
	sample.race_elapsed = float(elapsed_cs) / 100.0
	sample.karts_by_id = parsed_karts
	sample.kart_order = parsed_order
	sample.raw_bytes = data.duplicate()

	return sample


static func generate_room_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "%04d" % rng.randi_range(1000, 9999)


## Return human-friendly local IPv4 addresses for displaying in the Host Lobby UI.
static func get_local_ips() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for addr: String in IP.get_local_addresses():
		if addr.contains(":") or addr == "127.0.0.1" or addr.begins_with("169.254."):
			continue
		out.append(addr)
	if out.is_empty():
		out.append("127.0.0.1")
	return out


# ==============================================================================
# Configuration & Lifecycle (Host, Discovery, Client Join, Leave)
# ==============================================================================

func set_broadcast_target(ip: String) -> void:
	if ip != "":
		broadcast_target_ip = ip


func start_host(
	p_host_name: String = "Host",
	p_track_id: String = "backyard_oval",
	p_governor_idx: int = SimConstants.GovernorLevel.CRUISER,
	p_laps: int = SimConstants.DEFAULT_LAPS,
	p_game_port: int = DEFAULT_GAME_PORT,
	p_discovery_port: int = DEFAULT_DISCOVERY_PORT,
	p_room_code_override: String = ""
) -> Error:
	leave()

	game_port = p_game_port
	discovery_port = p_discovery_port
	host_name = p_host_name if p_host_name != "" else "Host"
	local_player_name = host_name
	track_id = p_track_id
	governor_index = clampi(p_governor_idx, 0, SimConstants.GOVERNOR_COUNT - 1)
	target_laps = maxi(p_laps, 1)
	room_code = p_room_code_override if p_room_code_override.length() == 4 else generate_room_code()
	last_error = ""

	_game_udp = PacketPeerUDP.new()
	var err: Error = _game_udp.bind(game_port, "*")
	if err != OK:
		last_error = "Could not bind host UDP game port %d (err %d)" % [game_port, err]
		_close_all_sockets()
		return err

	_beacon_tx_udp = PacketPeerUDP.new()
	_beacon_tx_udp.set_broadcast_enabled(true)

	role = Role.HOST
	net_state = NetState.LOBBY
	local_peer_id = 0
	local_kart_id = 0
	local_ready = true
	connected_host_ip = get_local_ips()[0]
	_next_peer_id = 1
	_beacon_accum = BEACON_INTERVAL_SEC  # Broadcast immediately on first poll
	_snapshot_accum = 0.0
	_lobby_sync_accum = 0.0
	_host_match_epoch = 0
	_host_world = null
	_results_keepalive_accum = 0.0

	_peers.clear()
	_addr_to_peer.clear()
	var host_peer := PeerRecord.new()
	host_peer.peer_id = 0
	host_peer.kart_id = 0
	host_peer.player_name = host_name
	host_peer.is_host = true
	host_peer.ready = true
	host_peer.palette_index = 0
	host_peer.last_seen_s = _clock_s
	_peers[0] = host_peer

	lobby_updated.emit(get_lobby_state())
	return OK


func set_host_lobby_config(
	p_track_id: String,
	p_governor_idx: int,
	p_laps: int = SimConstants.DEFAULT_LAPS,
	p_ai_fill_count: int = 0
) -> void:
	if role != Role.HOST:
		return
	track_id = p_track_id
	governor_index = clampi(p_governor_idx, 0, SimConstants.GOVERNOR_COUNT - 1)
	target_laps = maxi(p_laps, 1)
	ai_fill_count = clampi(p_ai_fill_count, 0, SimConstants.MAX_KARTS - 1)
	_broadcast_lobby_state()
	lobby_updated.emit(get_lobby_state())


## Start listening for UDP LAN discovery beacons on discovery_port.
func start_discovery(p_discovery_port: int = DEFAULT_DISCOVERY_PORT) -> Error:
	stop_discovery()
	discovery_port = p_discovery_port
	_discovered_rooms.clear()

	_discovery_rx_udp = PacketPeerUDP.new()
	var err: Error = _discovery_rx_udp.bind(discovery_port, "*")
	if err != OK:
		last_error = "Could not bind UDP discovery port %d (err %d)" % [discovery_port, err]
		_discovery_rx_udp = null
		return err

	if role == Role.IDLE:
		net_state = NetState.DISCOVERING
	return OK


func stop_discovery() -> void:
	if _discovery_rx_udp != null:
		_discovery_rx_udp.close()
		_discovery_rx_udp = null
	if role == Role.IDLE and net_state == NetState.DISCOVERING:
		net_state = NetState.DISCONNECTED


func get_discovered_rooms() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key: Variant in _discovered_rooms.keys():
		out.append((_discovered_rooms[key] as Dictionary).duplicate(true))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("room_code", "")) < String(b.get("room_code", ""))
	)
	return out


## Join a LAN host directly by IP and port (works both from discovered rooms and manual IP fallback).
func join_room(
	host_ip: String,
	p_game_port: int = DEFAULT_GAME_PORT,
	p_player_name: String = "Player",
	p_room_code: String = ""
) -> Error:
	var keep_discovery: bool = (_discovery_rx_udp != null)
	var saved_disc_port: int = discovery_port
	leave()
	if keep_discovery:
		start_discovery(saved_disc_port)

	var clean_ip: String = host_ip.strip_edges()
	if clean_ip == "" or not clean_ip.is_valid_ip_address():
		last_error = "Invalid host IP address: '%s'" % clean_ip
		return ERR_INVALID_PARAMETER

	connected_host_ip = clean_ip
	game_port = clampi(p_game_port, 1, 65535)
	local_player_name = p_player_name if p_player_name != "" else "Player"
	room_code = p_room_code
	local_ready = false
	local_peer_id = -1
	local_kart_id = -1
	last_error = ""

	_game_udp = PacketPeerUDP.new()
	var err: Error = _game_udp.bind(0, "*")
	if err != OK:
		last_error = "Could not bind client ephemeral UDP socket (err %d)" % err
		_close_game_socket()
		return err

	var conn_err: Error = _game_udp.set_dest_address(connected_host_ip, game_port)
	if conn_err != OK:
		last_error = "Invalid host address %s:%d (err %d)" % [connected_host_ip, game_port, conn_err]
		_close_game_socket()
		return conn_err

	role = Role.CLIENT
	net_state = NetState.CONNECTING
	_last_host_heard_s = _clock_s
	_join_retry_accum = 0.0
	_heartbeat_accum = 0.0
	_input_accum = 0.0
	_snapshot_buffer.clear()
	_render_clock_ready = false
	_render_host_time_s = 0.0
	_client_match_epoch = -1
	_reset_client_sfx_tracker()
	_client_lobby_players.clear()

	_send_client_join_request()
	return OK


func set_local_ready(is_ready: bool) -> void:
	local_ready = is_ready
	if role == Role.HOST and _peers.has(0):
		(_peers[0] as PeerRecord).ready = is_ready
		_broadcast_lobby_state()
		lobby_updated.emit(get_lobby_state())
	elif role == Role.CLIENT and net_state == NetState.LOBBY:
		_send_ctrl_to_host({
			"type": "READY",
			"peer_id": local_peer_id,
			"ready": is_ready,
		})


## Host starts the match: configures RaceWorld (if supplied) and notifies all clients.
func host_start_match(world: RaceWorld = null, start_countdown: bool = true) -> Dictionary:
	if role != Role.HOST:
		return {}

	_host_match_epoch = (_host_match_epoch % 255) + 1
	_results_keepalive_accum = 0.0
	_host_world = world

	var kart_cfgs: Array[Dictionary] = []
	var sorted_peers: Array[PeerRecord] = _get_sorted_peers()
	for idx: int in range(sorted_peers.size()):
		var p: PeerRecord = sorted_peers[idx]
		p.kart_id = idx
		p.palette_index = idx % 4
		# Clear stale input state from any previous race
		p.last_input_tick = -1
		p.latest_input = KartPhysics.KartInput.new()
		p.pending_powerup = false
		p.pending_reset = false
		p.latest_governor_direct = -1
		p.pending_governor_cycle = false
		kart_cfgs.append({
			"name": p.player_name,
			"control_type": SimConstants.ControlType.HUMAN if p.is_host else SimConstants.ControlType.REMOTE,
			"palette_index": p.palette_index,
		})

	var ai_slots: int = mini(ai_fill_count, SimConstants.MAX_KARTS - kart_cfgs.size())
	for a: int in range(ai_slots):
		kart_cfgs.append({
			"name": SimConstants.AI_BUDDY_NAMES[posmod(a, SimConstants.AI_BUDDY_NAMES.size())],
			"control_type": SimConstants.ControlType.AI,
			"palette_index": (kart_cfgs.size()) % 4,
		})

	if world != null:
		var mode: SimConstants.RaceState = SimConstants.RaceState.COUNTDOWN if start_countdown else SimConstants.RaceState.RACING
		world.setup_race(track_id, kart_cfgs, mode, target_laps)
		world.set_governor(governor_index)
		world.match_epoch = _host_match_epoch

	net_state = NetState.IN_RACE
	_snapshot_accum = 0.0

	var cfg: Dictionary = {
		"track_id": track_id,
		"governor_index": governor_index,
		"laps": target_laps,
		"match_epoch": _host_match_epoch,
		"start_countdown": start_countdown,
		"players": _build_lobby_players_list(),
		"peer_kart_ids": _build_peer_kart_map(),
		"kart_configs": kart_cfgs,
	}
	_broadcast_ctrl({
		"type": "START_MATCH",
		"track_id": track_id,
		"governor_index": governor_index,
		"laps": target_laps,
		"match_epoch": _host_match_epoch,
		"players": cfg["players"],
		"peer_kart_ids": cfg["peer_kart_ids"],
	})
	if world != null:
		broadcast_snapshot(world)
	match_started.emit(cfg)
	return cfg


## Return an active host room cleanly to LOBBY state between matches so new peers can join.
func host_return_to_lobby() -> void:
	if role != Role.HOST:
		return
	net_state = NetState.LOBBY
	_host_world = null
	_results_keepalive_accum = 0.0
	_compact_lobby_kart_ids()
	_broadcast_lobby_state()
	lobby_updated.emit(get_lobby_state())


## Host authoritative step: merges host input + remote client inputs, steps RaceWorld,
## flushes immediately on COUNTDOWN->RACING and ->FINISHED transitions, and broadcasts
## RaceWorld.pack_snapshot() at 25 Hz.
func host_step_world(
	world: RaceWorld,
	host_input: Variant = null,
	dt: float = SimConstants.FIXED_DT
) -> void:
	if role != Role.HOST or world == null:
		return

	_host_world = world
	world.match_epoch = _host_match_epoch

	var inputs_by_id: Dictionary = {}
	if host_input != null:
		inputs_by_id[0] = host_input

	for pid: Variant in _peers.keys():
		var p: PeerRecord = _peers[pid] as PeerRecord
		if p.is_host:
			continue
		var inp := KartPhysics.KartInput.new()
		inp.throttle = p.latest_input.throttle
		inp.steer = p.latest_input.steer
		inp.powerup_pressed = p.pending_powerup
		inp.reset_pressed = p.pending_reset
		p.pending_powerup = false
		p.pending_reset = false
		inputs_by_id[p.kart_id] = inp

	var prev_state: SimConstants.RaceState = world.race_state
	world.step(inputs_by_id, dt)
	governor_index = world.governor_index

	var state_transition_flush: bool = (
		(prev_state == SimConstants.RaceState.COUNTDOWN and world.race_state == SimConstants.RaceState.RACING)
		or (prev_state != SimConstants.RaceState.FINISHED and world.race_state == SimConstants.RaceState.FINISHED)
	)

	_snapshot_accum += dt
	if state_transition_flush or _snapshot_accum >= SNAPSHOT_SEND_INTERVAL_SEC - 0.0001:
		_snapshot_accum = 0.0 if state_transition_flush else fmod(_snapshot_accum, SNAPSHOT_SEND_INTERVAL_SEC)
		broadcast_snapshot(world)


## Keep broadcasting snapshots at ~5 Hz while host is on the RESULTS screen so clients
## reliably receive FINISHED state and podium timers even over lossy Wi-Fi.
func host_broadcast_results_keepalive(world: RaceWorld, dt: float) -> void:
	if role != Role.HOST or _game_udp == null or world == null:
		return
	_host_world = world
	world.match_epoch = _host_match_epoch
	_results_keepalive_accum += maxf(dt, 0.0)
	if _results_keepalive_accum >= RESULTS_KEEPALIVE_INTERVAL_SEC - 0.0001:
		_results_keepalive_accum = fmod(_results_keepalive_accum, RESULTS_KEEPALIVE_INTERVAL_SEC)
		broadcast_snapshot(world)


## Force immediate broadcast of RaceWorld.pack_snapshot() to all connected clients.
func broadcast_snapshot(world: RaceWorld) -> void:
	if role != Role.HOST or _game_udp == null or world == null:
		return
	var snap_bytes: PackedByteArray = world.pack_snapshot()
	var sent_any: bool = false
	for pid: Variant in _peers.keys():
		var p: PeerRecord = _peers[pid] as PeerRecord
		if p.is_host:
			continue
		_send_raw_to_peer(p, snap_bytes)
		sent_any = true
	if sent_any:
		snapshots_sent += 1


## Client sends compact 12-byte input frame to the authoritative host.
func send_client_input(
	tick: int,
	throttle: float,
	steer: float,
	powerup_pressed: bool = false,
	reset_pressed: bool = false,
	governor_direct: int = -1,
	camera_pressed: bool = false,
	governor_cycle: bool = false
) -> void:
	if role != Role.CLIENT or _game_udp == null:
		return
	if net_state != NetState.IN_RACE and net_state != NetState.LOBBY:
		return

	var btns: int = 0
	if powerup_pressed or _queued_powerup_edge:
		btns |= BTN_POWERUP
		_queued_powerup_edge = false
	if reset_pressed or _queued_reset_edge:
		btns |= BTN_RESET
		_queued_reset_edge = false
	if camera_pressed:
		btns |= BTN_CAMERA
	if governor_cycle:
		btns |= BTN_GOV_CYCLE

	var gov_u8: int = governor_direct if (governor_direct >= 0 and governor_direct < SimConstants.GOVERNOR_COUNT) else GOV_UNCHANGED
	var frame_bytes: PackedByteArray = pack_input_frame(
		tick,
		throttle,
		steer,
		btns,
		gov_u8,
		maxi(local_peer_id, 0)
	)
	_send_raw_to_host(frame_bytes)
	input_frames_sent += 1
	_last_client_input_tick = tick


## Convenience client helper: rate-limits 60 Hz sends and accepts ControlFrame / KartInput / Dictionary.
func send_control_frame(
	frame: Variant,
	dt: float = SimConstants.FIXED_DT,
	force_send: bool = false
) -> bool:
	if role != Role.CLIENT:
		return false

	var t_val: float = 0.0
	var s_val: float = 0.0
	var p_btn: bool = false
	var r_btn: bool = false
	var c_btn: bool = false
	var g_cyc: bool = false
	var g_dir: int = -1

	if frame is Dictionary:
		var d: Dictionary = frame as Dictionary
		t_val = float(d.get("throttle", 0.0))
		s_val = float(d.get("steer", 0.0))
		p_btn = bool(d.get("powerup_pressed", false))
		r_btn = bool(d.get("reset_pressed", false))
		c_btn = bool(d.get("camera_pressed", false))
		g_cyc = bool(d.get("governor_cycle", false))
		g_dir = int(d.get("governor_direct", -1))
	elif frame is Object:
		var obj: Object = frame as Object
		var vt: Variant = obj.get("throttle")
		var vs: Variant = obj.get("steer")
		var vp: Variant = obj.get("powerup_pressed")
		var vr: Variant = obj.get("reset_pressed")
		var vc: Variant = obj.get("camera_pressed")
		var vgc: Variant = obj.get("governor_cycle")
		var vgd: Variant = obj.get("governor_direct")
		t_val = float(vt) if vt != null else 0.0
		s_val = float(vs) if vs != null else 0.0
		p_btn = bool(vp) if vp != null else false
		r_btn = bool(vr) if vr != null else false
		c_btn = bool(vc) if vc != null else false
		g_cyc = bool(vgc) if vgc != null else false
		g_dir = int(vgd) if vgd != null else -1

	if p_btn:
		_queued_powerup_edge = true
	if r_btn:
		_queued_reset_edge = true

	_input_accum += dt
	if not force_send and _input_accum < INPUT_SEND_INTERVAL_SEC - 0.0001:
		return false
	_input_accum = fmod(_input_accum, INPUT_SEND_INTERVAL_SEC)
	_last_client_input_tick += 1
	send_client_input(_last_client_input_tick, t_val, s_val, p_btn, r_btn, g_dir, c_btn, g_cyc)
	return true


## Immediately emit one UDP LAN discovery beacon (Host only).
func send_discovery_beacon_now() -> void:
	if role != Role.HOST or _beacon_tx_udp == null:
		return
	var beacon: PackedByteArray = encode_beacon({
		"room_code": room_code,
		"host_name": host_name,
		"track_id": track_id,
		"governor_index": governor_index,
		"player_count": _peers.size(),
		"max_players": SimConstants.MAX_KARTS,
		"game_port": game_port,
		"state": "racing" if net_state == NetState.IN_RACE else "lobby",
	})
	_beacon_tx_udp.set_dest_address(broadcast_target_ip, discovery_port)
	if _beacon_tx_udp.put_packet(beacon) == OK:
		packets_sent += 1


## Advance networking, discovery, heartbeats, timeouts, and client interpolation.
func poll(dt: float = SimConstants.FIXED_DT, world: RaceWorld = null) -> void:
	_clock_s += maxf(dt, 0.0)

	# 1. Discovery listener (clients or idle browser)
	if _discovery_rx_udp != null:
		_poll_discovery_rx()

	# 2. Host loop
	if role == Role.HOST:
		if world != null:
			_host_world = world
		_beacon_accum += dt
		if _beacon_accum >= BEACON_INTERVAL_SEC:
			_beacon_accum = fmod(_beacon_accum, BEACON_INTERVAL_SEC)
			send_discovery_beacon_now()

		_poll_host_game_rx()
		_check_host_peer_timeouts()

		if net_state == NetState.LOBBY and _peers.size() > 1:
			_lobby_sync_accum += dt
			if _lobby_sync_accum >= LOBBY_SYNC_INTERVAL_SEC:
				_lobby_sync_accum = 0.0
				_broadcast_lobby_state()

	# 3. Client loop
	elif role == Role.CLIENT:
		_poll_client_game_rx()
		if role != Role.CLIENT or _game_udp == null:
			return

		if net_state == NetState.CONNECTING:
			_join_retry_accum += dt
			if _join_retry_accum >= JOIN_RETRY_INTERVAL_SEC:
				_join_retry_accum = 0.0
				_send_client_join_request()

		_heartbeat_accum += dt
		if _heartbeat_accum >= HEARTBEAT_INTERVAL_SEC:
			_heartbeat_accum = 0.0
			_ping_seq += 1
			_last_ping_sent_s = _clock_s
			_send_ctrl_to_host({"type": "PING", "peer_id": local_peer_id, "seq": _ping_seq})

		if _clock_s - _last_host_heard_s > peer_timeout_sec:
			var reason: String = "Connection timed out"
			last_error = reason
			leave(false)
			disconnected.emit(reason)
			return

		if net_state == NetState.IN_RACE:
			_advance_client_interp_clock(dt)
			if world != null:
				apply_interpolated_to_world(world)


## Leave current room or stop hosting cleanly.
func leave(notify_peers: bool = true) -> void:
	if notify_peers and _game_udp != null:
		if role == Role.HOST:
			_broadcast_ctrl({"type": "DISCONNECT", "reason": "Host closed the room"})
		elif role == Role.CLIENT:
			_send_ctrl_to_host({"type": "DISCONNECT", "peer_id": local_peer_id, "reason": "Left room"})

	_close_game_socket()
	if _beacon_tx_udp != null:
		_beacon_tx_udp.close()
		_beacon_tx_udp = null

	role = Role.IDLE
	net_state = NetState.DISCOVERING if _discovery_rx_udp != null else NetState.DISCONNECTED
	local_peer_id = -1
	local_kart_id = -1
	local_ready = false
	_peers.clear()
	_addr_to_peer.clear()
	_client_lobby_players.clear()
	_snapshot_buffer.clear()
	_render_clock_ready = false
	_render_host_time_s = 0.0
	_host_world = null
	_client_match_epoch = -1
	_results_keepalive_accum = 0.0
	_reset_client_sfx_tracker()


func get_lobby_state() -> Dictionary:
	var is_hosting: bool = (role == Role.HOST)
	var is_joined: bool = (role == Role.CLIENT and (net_state == NetState.LOBBY or net_state == NetState.IN_RACE))
	var local_ip_str: String = connected_host_ip if connected_host_ip != "" else get_local_ips()[0]
	var status_str: String
	if last_error != "":
		status_str = last_error
	elif is_hosting:
		status_str = "Hosting room %s on %s:%d (%d/%d players)" % [
			room_code, local_ip_str, game_port, _peers.size(), SimConstants.MAX_KARTS
		]
	elif is_joined:
		status_str = "Connected to %s (Room %s)" % [host_name, room_code]
	elif role == Role.CLIENT and net_state == NetState.CONNECTING:
		status_str = "Connecting to %s:%d..." % [connected_host_ip, game_port]
	elif net_state == NetState.DISCOVERING:
		status_str = "Scanning local Wi-Fi for rooms..."
	else:
		status_str = "Ready for LAN Wi-Fi Play"

	return {
		"role": int(role),
		"net_state": int(net_state),
		"is_hosting": is_hosting,
		"is_joined": is_joined,
		"room_code": room_code,
		"host_name": host_name,
		"host_ip": connected_host_ip,
		"local_ip": local_ip_str,
		"game_port": game_port,
		"port": game_port,
		"status_text": status_str,
		"track_id": track_id,
		"governor_index": governor_index,
		"laps": target_laps,
		"local_peer_id": local_peer_id,
		"local_kart_id": local_kart_id,
		"players": _build_lobby_players_list() if is_hosting else _client_lobby_players.duplicate(true),
		"discovered_rooms": get_discovered_rooms(),
		"last_error": last_error,
	}


func get_peer_count() -> int:
	if role == Role.HOST:
		return _peers.size()
	return _client_lobby_players.size()


func get_snapshot_buffer_size() -> int:
	return _snapshot_buffer.size()


func get_render_host_time() -> float:
	return _render_host_time_s


# ==============================================================================
# Smooth 80 ms Client Snapshot Interpolation
# ==============================================================================

## Return smoothly 80 ms interpolated kart states from the client snapshot buffer.
func get_interpolated_karts() -> Array[Dictionary]:
	if _snapshot_buffer.is_empty():
		return []

	var newest: SnapshotSample = _snapshot_buffer[_snapshot_buffer.size() - 1]
	var snap_a: SnapshotSample = newest
	var snap_b: SnapshotSample = newest
	var alpha: float = 1.0

	if _snapshot_buffer.size() >= 2:
		var t_render: float = _render_host_time_s
		var oldest: SnapshotSample = _snapshot_buffer[0]
		if t_render <= oldest.host_time_s:
			snap_a = oldest
			snap_b = oldest
			alpha = 0.0
		elif t_render >= newest.host_time_s:
			snap_a = _snapshot_buffer[_snapshot_buffer.size() - 2]
			snap_b = newest
			alpha = 1.0
		else:
			for i: int in range(_snapshot_buffer.size() - 1):
				var a: SnapshotSample = _snapshot_buffer[i]
				var b: SnapshotSample = _snapshot_buffer[i + 1]
				if a.host_time_s <= t_render and t_render <= b.host_time_s:
					snap_a = a
					snap_b = b
					var span: float = maxf(b.host_time_s - a.host_time_s, 0.0001)
					alpha = clampf((t_render - a.host_time_s) / span, 0.0, 1.0)
					break

	var out: Array[Dictionary] = []
	for kid: int in snap_b.kart_order:
		var kb: KartSnap = snap_b.karts_by_id.get(kid, null) as KartSnap
		if kb == null:
			continue
		var ka: KartSnap = snap_a.karts_by_id.get(kid, kb) as KartSnap
		var disc: KartSnap = kb if alpha >= 0.5 else ka
		out.append({
			"kart_id": kid,
			"pos": ka.pos.lerp(kb.pos, alpha),
			"yaw": lerp_angle(ka.yaw, kb.yaw, alpha),
			"speed": lerpf(ka.speed, kb.speed, alpha),
			"steer_angle": lerpf(ka.steer_angle, kb.steer_angle, alpha),
			"roll_rad": lerpf(ka.roll_rad, kb.roll_rad, alpha),
			"pitch_rad": lerpf(ka.pitch_rad, kb.pitch_rad, alpha),
			"lap": disc.lap,
			"checkpoints_cleared": disc.checkpoints_cleared,
			"rank": disc.rank,
			"held_powerup": disc.held_powerup,
			"finished": disc.finished,
			"braking": disc.braking,
			"is_wrong_way": disc.is_wrong_way,
			"turbo_timer": lerpf(ka.turbo_timer, kb.turbo_timer, alpha),
			"bubble_timer": lerpf(ka.bubble_timer, kb.bubble_timer, alpha),
			"confetti_slow_timer": lerpf(ka.confetti_slow_timer, kb.confetti_slow_timer, alpha),
			"magnet_timer": lerpf(ka.magnet_timer, kb.magnet_timer, alpha),
			"boost_pad_timer": lerpf(ka.boost_pad_timer, kb.boost_pad_timer, alpha),
			"lap_timer": lerpf(ka.lap_timer, kb.lap_timer, alpha) if ka.lap == kb.lap else kb.lap_timer,
			"best_lap_time": disc.best_lap_time,
			"finish_time": disc.finish_time,
			"magnet_target_id": disc.magnet_target_id,
		})
	return out


## Blend 80 ms interpolated snapshot state directly into a client RaceWorld instance
## so TrackRenderer, KartRenderer, HudOverlay, and SoundSynth work seamlessly on LAN clients.
func apply_interpolated_to_world(world: RaceWorld) -> bool:
	if world == null or _snapshot_buffer.is_empty():
		return false

	var newest: SnapshotSample = _snapshot_buffer[_snapshot_buffer.size() - 1]
	if not world.apply_snapshot(newest.raw_bytes):
		return false

	_synthesise_client_sfx(newest, world)

	var race_finished: bool = (newest.race_state == int(SimConstants.RaceState.FINISHED))
	var interp_by_id: Dictionary = {}
	if not race_finished:
		for ik: Dictionary in get_interpolated_karts():
			interp_by_id[int(ik["kart_id"])] = ik

	for kid: int in newest.kart_order:
		var k: KartPhysics.KartState = world.get_kart(kid)
		if k == null:
			continue

		if not race_finished and interp_by_id.has(kid):
			var ik: Dictionary = interp_by_id[kid]
			var auth_ks: KartSnap = newest.karts_by_id.get(kid, null) as KartSnap
			var auth_finished: bool = (auth_ks != null and auth_ks.finished)

			k.pos = ik["pos"]
			k.yaw = float(ik["yaw"])
			k.speed = float(ik["speed"])
			k.steer_angle = float(ik["steer_angle"])
			k.roll_rad = float(ik["roll_rad"])
			k.pitch_rad = float(ik["pitch_rad"])
			k.held_powerup = clampi(int(ik["held_powerup"]), 0, 4) as SimConstants.PowerupType
			k.braking = bool(ik["braking"])
			k.is_wrong_way = bool(ik["is_wrong_way"])
			k.turbo_timer = float(ik["turbo_timer"])
			k.bubble_timer = float(ik["bubble_timer"])
			k.confetti_slow_timer = float(ik["confetti_slow_timer"])
			k.magnet_timer = float(ik["magnet_timer"])
			k.boost_pad_timer = float(ik["boost_pad_timer"])
			k.magnet_target_id = int(ik["magnet_target_id"])

			# Never downgrade authoritative finish/podium fields with an 80 ms older interpolated frame
			if not auth_finished:
				k.lap = int(ik["lap"])
				k.checkpoints_cleared = int(ik["checkpoints_cleared"])
				k.rank = int(ik["rank"])
				k.finished = bool(ik["finished"])
				k.lap_timer = float(ik["lap_timer"])
				if k.best_lap_time <= 0.0:
					k.best_lap_time = float(ik["best_lap_time"])
				if k.finish_time <= 0.0:
					k.finish_time = float(ik["finish_time"])

		k.wheel_spin = fposmod(k.wheel_spin + (k.speed / SimConstants.WHEEL_RADIUS) * SimConstants.FIXED_DT, TAU)
		k.orientation = KartPhysics.classify_orientation(k.forward_2d(), world.camera_forward_2d)

		if kid == local_kart_id:
			k.control_type = SimConstants.ControlType.HUMAN
		else:
			k.control_type = SimConstants.ControlType.REMOTE

		for lp: Dictionary in _client_lobby_players:
			if int(lp.get("kart_id", -1)) == kid:
				k.display_name = String(lp.get("name", k.display_name))
				k.palette_index = posmod(int(lp.get("palette_index", kid)), 4)
				break

	return true


# ==============================================================================
# Internal Discovery, Host & Client Packet Handlers
# ==============================================================================

func _poll_discovery_rx() -> void:
	var changed: bool = false
	var rx_count: int = 0
	while _discovery_rx_udp != null and _discovery_rx_udp.get_available_packet_count() > 0 and rx_count < MAX_PACKETS_PER_POLL:
		rx_count += 1
		var pkt: PackedByteArray = _discovery_rx_udp.get_packet()
		var sender_ip: String = _discovery_rx_udp.get_packet_ip()
		packets_received += 1
		var info: Dictionary = decode_beacon(pkt)
		if info.is_empty():
			continue
		info["ip"] = sender_ip
		info["last_seen_s"] = _clock_s
		var key: String = "%s:%d" % [sender_ip, int(info["game_port"])]
		var is_new: bool = not _discovered_rooms.has(key)
		if is_new and _discovered_rooms.size() >= MAX_DISCOVERED_ROOMS:
			continue
		_discovered_rooms[key] = info
		changed = true
		if is_new:
			room_discovered.emit(info.duplicate(true))

	# Expire stale rooms (> 3.0 s without beacon)
	var stale_keys: Array[String] = []
	for key: Variant in _discovered_rooms.keys():
		var room: Dictionary = _discovered_rooms[key] as Dictionary
		if _clock_s - float(room.get("last_seen_s", 0.0)) > BEACON_STALE_SEC:
			stale_keys.append(String(key))
	for sk: String in stale_keys:
		_discovered_rooms.erase(sk)
		changed = true

	if changed:
		rooms_updated.emit(get_discovered_rooms())


func _poll_host_game_rx() -> void:
	if _game_udp == null:
		return
	var rx_count: int = 0
	while _game_udp != null and _game_udp.get_available_packet_count() > 0 and rx_count < MAX_PACKETS_PER_POLL:
		rx_count += 1
		var pkt: PackedByteArray = _game_udp.get_packet()
		var ip: String = _game_udp.get_packet_ip()
		var port: int = _game_udp.get_packet_port()
		packets_received += 1

		var addr_key: String = "%s:%d" % [ip, port]
		if pkt.size() == INPUT_FRAME_BYTES:
			_handle_host_input_packet(addr_key, pkt)
		elif pkt.size() <= MAX_CTRL_PACKET_BYTES and _is_ctrl_packet(pkt):
			var msg: Dictionary = _decode_ctrl_packet(pkt)
			if not msg.is_empty():
				_handle_host_ctrl_packet(ip, port, addr_key, msg)


func _handle_host_input_packet(addr_key: String, pkt: PackedByteArray) -> void:
	if not _addr_to_peer.has(addr_key):
		return
	var pid: int = int(_addr_to_peer[addr_key])
	if not _peers.has(pid):
		return
	var p: PeerRecord = _peers[pid] as PeerRecord
	var frame: Dictionary = unpack_input_frame(pkt)
	if frame.is_empty():
		return

	p.last_seen_s = _clock_s
	input_frames_received += 1
	var tick: int = int(frame["tick"])
	if tick >= p.last_input_tick:
		p.last_input_tick = tick
		p.latest_input.throttle = float(frame["throttle"])
		p.latest_input.steer = float(frame["steer"])
		if bool(frame["powerup_pressed"]):
			p.pending_powerup = true
		if bool(frame["reset_pressed"]):
			p.pending_reset = true
		if int(frame["governor_direct"]) >= 0:
			p.latest_governor_direct = int(frame["governor_direct"])
		if bool(frame["governor_cycle"]):
			p.pending_governor_cycle = true


func _handle_host_ctrl_packet(ip: String, port: int, addr_key: String, msg: Dictionary) -> void:
	var mtype: String = String(msg.get("type", ""))
	match mtype:
		"JOIN_REQ":
			var req_name: String = String(msg.get("name", "Player")).left(20)
			var req_code: String = String(msg.get("room_code", ""))
			if req_code != "" and req_code != room_code:
				_send_ctrl_to_addr(ip, port, {"type": "JOIN_REJECT", "reason": "Wrong room code"})
				return

			var peer: PeerRecord
			if _addr_to_peer.has(addr_key):
				peer = _peers[int(_addr_to_peer[addr_key])] as PeerRecord
				peer.last_seen_s = _clock_s
			else:
				if net_state == NetState.IN_RACE:
					_send_ctrl_to_addr(ip, port, {"type": "JOIN_REJECT", "reason": "Race in progress"})
					return
				if _peers.size() >= SimConstants.MAX_KARTS:
					_send_ctrl_to_addr(ip, port, {"type": "JOIN_REJECT", "reason": "Room is full (4/4)"})
					return
				peer = PeerRecord.new()
				peer.peer_id = _next_peer_id
				_next_peer_id += 1
				peer.kart_id = _find_free_kart_slot()
				peer.palette_index = peer.kart_id % 4
				peer.player_name = req_name if req_name != "" else ("Player %d" % (peer.kart_id + 1))
				peer.ip = ip
				peer.port = port
				peer.is_host = false
				peer.ready = false
				peer.last_seen_s = _clock_s
				_peers[peer.peer_id] = peer
				_addr_to_peer[addr_key] = peer.peer_id
				peer_joined.emit(peer.peer_id, peer.player_name)

			_send_ctrl_to_peer(peer, {
				"type": "JOIN_ACK",
				"peer_id": peer.peer_id,
				"kart_id": peer.kart_id,
				"room_code": room_code,
				"host_name": host_name,
				"track_id": track_id,
				"governor_index": governor_index,
				"laps": target_laps,
				"in_race": net_state == NetState.IN_RACE,
				"players": _build_lobby_players_list(),
				"peer_kart_ids": _build_peer_kart_map(),
			})
			_broadcast_lobby_state()
			lobby_updated.emit(get_lobby_state())

		"READY":
			if _addr_to_peer.has(addr_key):
				var pid: int = int(_addr_to_peer[addr_key])
				var p: PeerRecord = _peers[pid] as PeerRecord
				p.ready = bool(msg.get("ready", false))
				p.last_seen_s = _clock_s
				_broadcast_lobby_state()
				lobby_updated.emit(get_lobby_state())

		"PING":
			if _addr_to_peer.has(addr_key):
				var pid: int = int(_addr_to_peer[addr_key])
				var p: PeerRecord = _peers[pid] as PeerRecord
				p.last_seen_s = _clock_s
				_send_ctrl_to_peer(p, {"type": "PONG", "seq": int(msg.get("seq", 0))})

		"DISCONNECT":
			if _addr_to_peer.has(addr_key):
				var pid: int = int(_addr_to_peer[addr_key])
				_remove_peer(pid, String(msg.get("reason", "Left room")))


func _check_host_peer_timeouts() -> void:
	var expired: Array[int] = []
	for pid: Variant in _peers.keys():
		var p: PeerRecord = _peers[pid] as PeerRecord
		if p.is_host:
			continue
		if _clock_s - p.last_seen_s > peer_timeout_sec:
			expired.append(p.peer_id)
	for pid: int in expired:
		_remove_peer(pid, "Timed out")


func _remove_peer(pid: int, reason: String) -> void:
	if not _peers.has(pid):
		return
	var p: PeerRecord = _peers[pid] as PeerRecord
	var addr_key: String = "%s:%d" % [p.ip, p.port]

	# Convert any dropped mid-race REMOTE peer's kart on the host to AI so races never stall or freeze
	if net_state == NetState.IN_RACE and _host_world != null and not p.is_host:
		var k: KartPhysics.KartState = _host_world.get_kart(p.kart_id)
		if k != null and k.control_type == SimConstants.ControlType.REMOTE:
			k.control_type = SimConstants.ControlType.AI
			if not _host_world.ai_drivers.has(k.kart_id):
				_host_world.ai_drivers[k.kart_id] = AIDriver.new(k.kart_id, k.kart_id, k.display_name)

	_addr_to_peer.erase(addr_key)
	_peers.erase(pid)
	if net_state == NetState.LOBBY:
		_compact_lobby_kart_ids()
	peer_left.emit(pid, reason)
	_broadcast_lobby_state()
	lobby_updated.emit(get_lobby_state())


func _poll_client_game_rx() -> void:
	if _game_udp == null:
		return
	var rx_count: int = 0
	while _game_udp != null and _game_udp.get_available_packet_count() > 0 and rx_count < MAX_PACKETS_PER_POLL:
		rx_count += 1
		var pkt: PackedByteArray = _game_udp.get_packet()
		var sender_ip: String = _game_udp.get_packet_ip()
		var sender_port: int = _game_udp.get_packet_port()
		packets_received += 1

		# Verify packet actually originated from our connected host before accepting or refreshing heartbeat
		if not _is_expected_host_sender(sender_ip, sender_port):
			continue

		if pkt.size() <= MAX_CTRL_PACKET_BYTES and _is_ctrl_packet(pkt):
			var msg: Dictionary = _decode_ctrl_packet(pkt)
			if not msg.is_empty():
				_last_host_heard_s = _clock_s
				_handle_client_ctrl_packet(msg)
		elif pkt.size() >= SimConstants.SNAPSHOT_HEADER_BYTES + 4 and pkt.size() <= MAX_SNAPSHOT_PACKET_BYTES:
			if _handle_client_snapshot_packet(pkt):
				_last_host_heard_s = _clock_s


func _is_expected_host_sender(sender_ip: String, sender_port: int) -> bool:
	if sender_port != game_port:
		return false
	var norm_sender: String = sender_ip.trim_prefix("::ffff:")
	var norm_host: String = connected_host_ip.trim_prefix("::ffff:")
	if norm_sender == norm_host:
		return true
	if _is_loopback_ip(norm_sender) and _is_loopback_ip(norm_host):
		return true
	return false


static func _is_loopback_ip(ip_str: String) -> bool:
	return ip_str == "127.0.0.1" or ip_str == "::1" or ip_str == "localhost"


func _handle_client_ctrl_packet(msg: Dictionary) -> void:
	var mtype: String = String(msg.get("type", ""))
	match mtype:
		"JOIN_ACK":
			local_peer_id = int(msg.get("peer_id", -1))
			local_kart_id = int(msg.get("kart_id", -1))
			room_code = String(msg.get("room_code", room_code))
			host_name = String(msg.get("host_name", host_name))
			track_id = String(msg.get("track_id", track_id))
			governor_index = clampi(int(msg.get("governor_index", governor_index)), 0, 3)
			target_laps = maxi(int(msg.get("laps", target_laps)), 1)
			_apply_client_players_list(msg.get("players", []), msg.get("peer_kart_ids", null))
			var in_race: bool = bool(msg.get("in_race", false))
			net_state = NetState.IN_RACE if in_race else NetState.LOBBY
			lobby_updated.emit(get_lobby_state())
			if in_race:
				match_started.emit(get_lobby_state())

		"JOIN_REJECT":
			var reason: String = String(msg.get("reason", "Join rejected"))
			last_error = reason
			leave(false)
			disconnected.emit(reason)

		"LOBBY_STATE":
			room_code = String(msg.get("room_code", room_code))
			host_name = String(msg.get("host_name", host_name))
			track_id = String(msg.get("track_id", track_id))
			governor_index = clampi(int(msg.get("governor_index", governor_index)), 0, 3)
			target_laps = maxi(int(msg.get("laps", target_laps)), 1)
			_apply_client_players_list(msg.get("players", []), msg.get("peer_kart_ids", null))
			lobby_updated.emit(get_lobby_state())

		"START_MATCH":
			var incoming_epoch: int = int(msg.get("match_epoch", -1))
			if incoming_epoch >= 0 and _client_match_epoch >= 0:
				var ep_cmp: int = _compare_match_epoch(incoming_epoch, _client_match_epoch)
				if ep_cmp < 0:
					return
				if ep_cmp == 0 and net_state == NetState.IN_RACE and not _snapshot_buffer.is_empty():
					_apply_client_players_list(msg.get("players", []), msg.get("peer_kart_ids", null))
					return
			track_id = String(msg.get("track_id", track_id))
			governor_index = clampi(int(msg.get("governor_index", governor_index)), 0, 3)
			target_laps = maxi(int(msg.get("laps", target_laps)), 1)
			_apply_client_players_list(msg.get("players", []), msg.get("peer_kart_ids", null))
			if incoming_epoch >= 0:
				_client_match_epoch = incoming_epoch
			net_state = NetState.IN_RACE
			_snapshot_buffer.clear()
			_render_clock_ready = false
			_reset_client_sfx_tracker()
			match_started.emit({
				"track_id": track_id,
				"governor_index": governor_index,
				"laps": target_laps,
				"match_epoch": _client_match_epoch,
				"players": _client_lobby_players.duplicate(true),
			})

		"PONG":
			if int(msg.get("seq", -1)) == _ping_seq:
				last_rtt_ms = maxf(0.0, (_clock_s - _last_ping_sent_s) * 1000.0)

		"DISCONNECT":
			var reason: String = String(msg.get("reason", "Host disconnected"))
			last_error = reason
			leave(false)
			disconnected.emit(reason)


## Compare two match epochs in the 1..255 modular ring.
## Returns +1 if incoming is newer (forward 1..127), 0 if equal, -1 if stale (older).
static func _compare_match_epoch(incoming: int, current: int) -> int:
	if current < 0:
		return 1
	if incoming == current:
		return 0
	if current == 0:
		return 1 if incoming >= 1 else 0
	if incoming <= 0:
		return -1
	var diff: int = posmod(incoming - current, 255)
	if diff >= 1 and diff <= 127:
		return 1
	return -1


func _handle_client_snapshot_packet(pkt: PackedByteArray) -> bool:
	var sample: SnapshotSample = parse_snapshot_sample(pkt, _clock_s)
	if not sample.valid:
		return false

	snapshots_received += 1
	if _client_match_epoch < 0:
		_client_match_epoch = sample.match_epoch
	else:
		var epoch_cmp: int = _compare_match_epoch(sample.match_epoch, _client_match_epoch)
		if epoch_cmp < 0:
			# Ignore stale delayed snapshot from an older match epoch (e.g. Results keepalive)
			return false
		if epoch_cmp > 0:
			# Host started a newer match (even if unreliable START_MATCH was dropped):
			# reset interpolation buffer and notify AppMain cleanly.
			_client_match_epoch = sample.match_epoch
			_snapshot_buffer.clear()
			_render_clock_ready = false
			_reset_client_sfx_tracker()
			track_id = sample.track_id
			governor_index = sample.governor_index
			net_state = NetState.IN_RACE
			match_started.emit({
				"track_id": track_id,
				"governor_index": governor_index,
				"laps": target_laps,
				"match_epoch": _client_match_epoch,
				"players": _client_lobby_players.duplicate(true),
			})

	if net_state == NetState.LOBBY:
		net_state = NetState.IN_RACE

	# Drop out-of-order stale snapshots older than our newest received tick (within same epoch)
	if not _snapshot_buffer.is_empty():
		var newest: SnapshotSample = _snapshot_buffer[_snapshot_buffer.size() - 1]
		if sample.match_epoch == newest.match_epoch and sample.sim_tick <= newest.sim_tick:
			return true

	_snapshot_buffer.append(sample)
	while _snapshot_buffer.size() > MAX_SNAPSHOT_BUFFER:
		_snapshot_buffer.remove_at(0)

	if not _render_clock_ready:
		_render_host_time_s = sample.host_time_s - interp_delay_sec
		_render_clock_ready = true

	return true


func _reset_client_sfx_tracker() -> void:
	_sfx_state_primed = false
	_sfx_last_snap_tick = -1
	_sfx_prev_race_state = -1
	_sfx_prev_countdown_digit = 0
	_sfx_prev_karts.clear()


## Synthesise client-side SFX events into world.events on authoritative snapshot transitions
## so LAN clients hear countdown ticks/GO, checkpoints, laps, pickups, boosts, and finish fanfares.
func _synthesise_client_sfx(newest: SnapshotSample, world: RaceWorld) -> void:
	if newest == null or world == null:
		return
	if newest.sim_tick == _sfx_last_snap_tick:
		return
	_sfx_last_snap_tick = newest.sim_tick

	var cur_cd_digit: int = int(ceil(newest.countdown_timer)) if newest.race_state == SimConstants.RaceState.COUNTDOWN else 0

	if not _sfx_state_primed:
		_sfx_state_primed = true
		_sfx_prev_race_state = newest.race_state
		_sfx_prev_countdown_digit = cur_cd_digit
		if newest.race_state == SimConstants.RaceState.COUNTDOWN and cur_cd_digit > 0:
			world.events.append({
				"tick": newest.sim_tick,
				"kind": "countdown_beep",
				"kart_id": -1,
				"pos": Vector2.ZERO,
				"vfx": "countdown_tick",
				"extra": {"countdown_num": cur_cd_digit},
			})
		for kid: int in newest.kart_order:
			var ks0: KartSnap = newest.karts_by_id.get(kid, null) as KartSnap
			if ks0 != null:
				_sfx_prev_karts[kid] = _capture_kart_sfx_state(ks0)
		return

	# 1. Countdown ticks & GO transition
	if newest.race_state == SimConstants.RaceState.COUNTDOWN:
		if cur_cd_digit > 0 and (_sfx_prev_race_state != SimConstants.RaceState.COUNTDOWN or cur_cd_digit < _sfx_prev_countdown_digit):
			world.events.append({
				"tick": newest.sim_tick,
				"kind": "countdown_beep",
				"kart_id": -1,
				"pos": Vector2.ZERO,
				"vfx": "countdown_tick",
				"extra": {"countdown_num": cur_cd_digit},
			})
		_sfx_prev_countdown_digit = cur_cd_digit
	elif _sfx_prev_race_state == SimConstants.RaceState.COUNTDOWN and newest.race_state == SimConstants.RaceState.RACING:
		world.events.append({
			"tick": newest.sim_tick,
			"kind": "countdown_go",
			"kart_id": -1,
			"pos": Vector2.ZERO,
			"vfx": "countdown_go",
			"extra": {"countdown_num": 0},
		})
		_sfx_prev_countdown_digit = 0

	# 2. Per-kart gameplay transitions (finish, lap, checkpoint, pickup, power-up use, boost pad)
	for kid: int in newest.kart_order:
		var ks: KartSnap = newest.karts_by_id.get(kid, null) as KartSnap
		if ks == null:
			continue
		var prev: Dictionary = _sfx_prev_karts.get(kid, {})
		if not prev.is_empty():
			var prev_finished: bool = bool(prev["finished"])
			var prev_lap: int = int(prev["lap"])
			var prev_cp: int = int(prev["checkpoints_cleared"])
			var prev_held: int = int(prev["held_powerup"])

			if ks.finished and not prev_finished:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "lap_fanfare",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "finish_fireworks",
					"extra": {"finish_time": ks.finish_time, "race_finished_kart": true},
				})
			elif ks.lap > prev_lap:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "lap_fanfare",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "lap_confetti",
					"extra": {"lap": ks.lap},
				})
			elif ks.checkpoints_cleared > prev_cp:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "checkpoint_ding",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "checkpoint_flash",
					"extra": {"checkpoint": ks.checkpoints_cleared},
				})

			if ks.held_powerup != SimConstants.PowerupType.NONE and prev_held == SimConstants.PowerupType.NONE:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "star_collect",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "star_pickup",
					"extra": {"powerup": ks.held_powerup},
				})

			if ks.turbo_timer > float(prev["turbo_timer"]) + 0.25:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "turbo_whoosh",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "turbo_activate",
					"extra": {"powerup": int(SimConstants.PowerupType.TURBO_STAR)},
				})
			if ks.boost_pad_timer > float(prev["boost_pad_timer"]) + 0.25:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "turbo_whoosh",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "boost_pad",
					"extra": {},
				})
			if ks.bubble_timer > float(prev["bubble_timer"]) + 0.25:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "bubble_pop",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "bubble_activate",
					"extra": {"powerup": int(SimConstants.PowerupType.BUBBLE_SHIELD)},
				})
			if ks.confetti_slow_timer > float(prev["confetti_slow_timer"]) + 0.25:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "confetti_pop",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "confetti_shower",
					"extra": {},
				})
			elif prev_held == SimConstants.PowerupType.CONFETTI_SLOW and ks.held_powerup == SimConstants.PowerupType.NONE:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "confetti_pop",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "confetti_drop",
					"extra": {"powerup": int(SimConstants.PowerupType.CONFETTI_SLOW)},
				})
			if ks.magnet_timer > float(prev["magnet_timer"]) + 0.25:
				world.events.append({
					"tick": newest.sim_tick,
					"kind": "magnet_hum",
					"kart_id": kid,
					"pos": ks.pos,
					"vfx": "magnet_arc",
					"extra": {"powerup": int(SimConstants.PowerupType.FRIENDLY_MAGNET), "target_kart_id": ks.magnet_target_id},
				})

		_sfx_prev_karts[kid] = _capture_kart_sfx_state(ks)

	_sfx_prev_race_state = newest.race_state


static func _capture_kart_sfx_state(ks: KartSnap) -> Dictionary:
	return {
		"finished": ks.finished,
		"lap": ks.lap,
		"checkpoints_cleared": ks.checkpoints_cleared,
		"held_powerup": ks.held_powerup,
		"turbo_timer": ks.turbo_timer,
		"bubble_timer": ks.bubble_timer,
		"confetti_slow_timer": ks.confetti_slow_timer,
		"magnet_timer": ks.magnet_timer,
		"boost_pad_timer": ks.boost_pad_timer,
	}


func _advance_client_interp_clock(dt: float) -> void:
	if not _render_clock_ready or _snapshot_buffer.is_empty():
		return
	var newest: SnapshotSample = _snapshot_buffer[_snapshot_buffer.size() - 1]
	var target_t: float = newest.host_time_s - interp_delay_sec
	_render_host_time_s += dt
	var err: float = target_t - _render_host_time_s
	if absf(err) > 0.25:
		_render_host_time_s = target_t
	else:
		_render_host_time_s += err * minf(dt * 5.0, 0.25)


# ==============================================================================
# Low-Level Wire Helpers
# ==============================================================================

func _send_client_join_request() -> void:
	_send_ctrl_to_host({
		"type": "JOIN_REQ",
		"name": local_player_name,
		"room_code": room_code,
	})


func _broadcast_lobby_state() -> void:
	_broadcast_ctrl({
		"type": "LOBBY_STATE",
		"room_code": room_code,
		"host_name": host_name,
		"track_id": track_id,
		"governor_index": governor_index,
		"laps": target_laps,
		"players": _build_lobby_players_list(),
		"peer_kart_ids": _build_peer_kart_map(),
	})


func _broadcast_ctrl(payload: Dictionary) -> void:
	var bytes: PackedByteArray = _encode_ctrl_packet(payload)
	for pid: Variant in _peers.keys():
		var p: PeerRecord = _peers[pid] as PeerRecord
		if p.is_host:
			continue
		_send_raw_to_peer(p, bytes)


func _send_ctrl_to_peer(p: PeerRecord, payload: Dictionary) -> void:
	_send_raw_to_peer(p, _encode_ctrl_packet(payload))


func _send_ctrl_to_addr(ip: String, port: int, payload: Dictionary) -> void:
	if _game_udp == null:
		return
	_game_udp.set_dest_address(ip, port)
	if _game_udp.put_packet(_encode_ctrl_packet(payload)) == OK:
		packets_sent += 1


func _send_ctrl_to_host(payload: Dictionary) -> void:
	_send_raw_to_host(_encode_ctrl_packet(payload))


func _send_raw_to_peer(p: PeerRecord, data: PackedByteArray) -> void:
	if _game_udp == null or p.ip == "" or p.port <= 0:
		return
	_game_udp.set_dest_address(p.ip, p.port)
	if _game_udp.put_packet(data) == OK:
		packets_sent += 1


func _send_raw_to_host(data: PackedByteArray) -> void:
	if _game_udp == null or connected_host_ip == "":
		return
	_game_udp.set_dest_address(connected_host_ip, game_port)
	if _game_udp.put_packet(data) == OK:
		packets_sent += 1


static func _encode_ctrl_packet(payload: Dictionary) -> PackedByteArray:
	return (CTRL_MAGIC + JSON.stringify(payload)).to_utf8_buffer()


static func _is_ctrl_packet(pkt: PackedByteArray) -> bool:
	return pkt.size() > 6 and pkt[0] == 0x53 and pkt[1] == 0x4B and pkt[2] == 0x4B and pkt[3] == 0x43


static func _decode_ctrl_packet(pkt: PackedByteArray) -> Dictionary:
	if pkt.size() > MAX_CTRL_PACKET_BYTES or not _is_ctrl_packet(pkt):
		return {}
	var json_str: String = pkt.slice(4).get_string_from_utf8().strip_edges()
	if not json_str.begins_with("{") or not json_str.ends_with("}"):
		return {}
	var json := JSON.new()
	if json.parse(json_str) != OK:
		return {}
	if json.data is Dictionary:
		return json.data as Dictionary
	return {}


func _get_sorted_peers() -> Array[PeerRecord]:
	var arr: Array[PeerRecord] = []
	for pid: Variant in _peers.keys():
		arr.append(_peers[pid] as PeerRecord)
	arr.sort_custom(func(a: PeerRecord, b: PeerRecord) -> bool:
		if a.is_host != b.is_host:
			return a.is_host
		if a.kart_id != b.kart_id:
			return a.kart_id < b.kart_id
		return a.peer_id < b.peer_id
	)
	return arr


func _compact_lobby_kart_ids() -> void:
	var sorted_peers: Array[PeerRecord] = _get_sorted_peers()
	for idx: int in range(sorted_peers.size()):
		var p: PeerRecord = sorted_peers[idx]
		p.kart_id = idx
		p.palette_index = idx % 4


func _build_lobby_players_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: PeerRecord in _get_sorted_peers():
		out.append(p.to_lobby_dict())
	return out


func _build_peer_kart_map() -> Dictionary:
	var out: Dictionary = {}
	for p: PeerRecord in _get_sorted_peers():
		out[str(p.peer_id)] = p.kart_id
	return out


func _apply_client_players_list(raw_list: Variant, peer_kart_map: Variant = null) -> void:
	_client_lobby_players.clear()
	var synced_kart_id: int = -1
	if raw_list is Array:
		for entry: Variant in (raw_list as Array):
			if entry is Dictionary:
				var d: Dictionary = (entry as Dictionary).duplicate(true)
				_client_lobby_players.append(d)
				if local_peer_id >= 0 and int(d.get("peer_id", -1)) == local_peer_id and d.has("kart_id"):
					synced_kart_id = int(d["kart_id"])
	if synced_kart_id < 0 and local_peer_id >= 0 and peer_kart_map is Dictionary:
		var pk_dict: Dictionary = peer_kart_map as Dictionary
		var pk_str: String = str(local_peer_id)
		if pk_dict.has(pk_str):
			synced_kart_id = int(pk_dict[pk_str])
		elif pk_dict.has(local_peer_id):
			synced_kart_id = int(pk_dict[local_peer_id])
	if synced_kart_id >= 0:
		local_kart_id = synced_kart_id


func _find_free_kart_slot() -> int:
	var used: Dictionary = {}
	for pid: Variant in _peers.keys():
		used[(_peers[pid] as PeerRecord).kart_id] = true
	for slot: int in range(SimConstants.MAX_KARTS):
		if not used.has(slot):
			return slot
	return SimConstants.MAX_KARTS - 1


func _close_game_socket() -> void:
	if _game_udp != null:
		_game_udp.close()
		_game_udp = null


func _close_all_sockets() -> void:
	_close_game_socket()
	if _beacon_tx_udp != null:
		_beacon_tx_udp.close()
		_beacon_tx_udp = null
	if _discovery_rx_udp != null:
		_discovery_rx_udp.close()
		_discovery_rx_udp = null
