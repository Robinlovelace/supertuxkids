class_name SimConstants
extends RefCounted

## Authoritative pure-simulation constants, enums, palettes, and coordinate helpers
## for Super Tux Kids (STK). Zero SceneTree or Node dependencies.
##
## Coordinate convention:
##   sim_x = +East  (screen right from stationary south camera)
##   sim_y = +North (screen up / away from stationary south camera)
##   yaw   = radians (0 = +X East, +PI/2 = +Y North, -PI/2 = -Y South)
##   steer = +1.0 = car-RIGHT (Orange, clockwise / negative yaw rate when v > 0)
##           -1.0 = car-LEFT  (Blue, counter-clockwise / positive yaw rate when v > 0)

# Fixed simulation clock
const FIXED_HZ: int = 60
const FIXED_DT: float = 1.0 / 60.0
const MAX_FRAME_DT: float = 0.05

# Kart body geometry and Ackermann steering parameters (1 world unit = 1 metre)
const KART_LENGTH: float = 1.8
const KART_WIDTH: float = 1.15
const WHEELBASE: float = 1.4
const KART_RADIUS: float = 0.62
const CONE_RADIUS: float = 0.32
const MAX_STEER_DEG: float = 34.0
const MAX_STEER_RAD: float = deg_to_rad(34.0)  # 0.593412 rad
const SERVO_SLEW_RATE: float = 4.8             # rad/s
const SPEED_STEER_FACTOR: float = 0.018

# Longitudinal ESC dynamics
const DRAG_BRAKE: float = 7.0                  # u/s^2 when throttle released
const ACTIVE_BRAKE: float = 16.0               # u/s^2 when pulling opposite travel
const REVERSE_STOP_THRESHOLD: float = 0.3      # u/s transition threshold into reverse
const REVERSE_ACCEL_RATIO: float = 0.75        # reverse acceleration fraction of forward accel

# Visual chassis lean telemetry limits (cosmetic, deterministic)
const MAX_ROLL_RAD: float = deg_to_rad(7.0)
const MAX_PITCH_RAD: float = deg_to_rad(5.0)
const WHEEL_RADIUS: float = 0.24

# Soft bouncy foam track border response
const WALL_RESTITUTION: float = 0.35
const WALL_TANGENT_RETENTION: float = 0.75
const WALL_ALIGN_THRESHOLD: float = 0.85
const BOUNCE_DECAY_RATE: float = 14.0

# Kart-to-kart elastic bump separation
const KART_MIN_SEPARATION: float = KART_RADIUS * 2.05
const KART_BUMP_IMPULSE: float = 1.6
const BUBBLE_BUMP_IMPULSE: float = 4.2

# Speed governors (Training Turtle 25%, Backyard Cruiser 45%, Club Racer 70%, Turbo 100%)
enum GovernorLevel {
	TURTLE = 0,
	CRUISER = 1,
	CLUB = 2,
	TURBO = 3,
}

const DEFAULT_GOVERNOR: int = GovernorLevel.CRUISER
const GOVERNOR_COUNT: int = 4
const GOVERNOR_PCT: Array[int] = [25, 45, 70, 100]
const GOVERNOR_NAMES: Array[String] = [
	"Training Turtle",
	"Backyard Cruiser",
	"Club Racer",
	"Turbo",
]
const GOVERNOR_SHORT_NAMES: Array[String] = ["Turtle", "Cruiser", "Club", "Turbo"]
const GOVERNOR_MAX_SPEED: Array[float] = [4.5, 7.5, 11.5, 15.5]
const GOVERNOR_MAX_REVERSE: Array[float] = [2.5, 3.8, 5.0, 6.0]
const GOVERNOR_ACCEL: Array[float] = [6.5, 10.5, 15.0, 20.0]
const GOVERNOR_SLIP_FACTOR: Array[float] = [0.0, 0.0, 0.08, 0.14]

# Orientation classification relative to stationary camera forward 2D vector (+Y North)
enum OrientationState {
	AWAY = 0,
	SIDEWAYS = 1,
	TOWARD = 2,
}

const ORIENTATION_AWAY_DOT: float = 0.25
const ORIENTATION_TOWARD_DOT: float = -0.25

# Car-attached L/R turn arc colours matching T12 steering gimbal halves
const ARC_LEFT_COLOR: Color = Color(0.15, 0.56, 0.98)   # Blue = car LEFT
const ARC_RIGHT_COLOR: Color = Color(0.98, 0.52, 0.12)  # Orange = car RIGHT

# Race states, control types, camera modes
enum RaceState {
	COUNTDOWN = 0,
	RACING = 1,
	FINISHED = 2,
	FREE_DRIVE = 3,
	TUTORIAL = 4,
}

enum ControlType {
	HUMAN = 0,
	AI = 1,
	REMOTE = 2,
}

enum CameraMode {
	FIXED_OVERHEAD = 0,
	DRIVERS_STAND = 1,
	CHASE_CAM = 2,
	FIRST_PERSON = 3,
}

const CAMERA_MODE_NAMES: Array[String] = [
	"Fixed Overhead",
	"Elevated Driver's Stand",
	"Chase Cam",
	"First Person",
]

# Kid-friendly power-ups
enum PowerupType {
	NONE = 0,
	TURBO_STAR = 1,
	BUBBLE_SHIELD = 2,
	CONFETTI_SLOW = 3,
	FRIENDLY_MAGNET = 4,
}

const ITEM_PAD_RESPAWN_TIME: float = 4.0
const ITEM_PICKUP_RADIUS: float = 1.45

const TURBO_DURATION: float = 2.5
const TURBO_SPEED_MULT: float = 1.35

const BUBBLE_DURATION: float = 6.0

const CONFETTI_PATCH_DURATION: float = 8.0
const CONFETTI_PATCH_RADIUS: float = 1.65
const CONFETTI_PATCH_GRACE: float = 0.45
const CONFETTI_SLOW_DURATION: float = 2.0
const CONFETTI_SPEED_MULT: float = 0.65

const MAGNET_DURATION: float = 3.0
const MAGNET_SPEED_MULT: float = 1.15
const MAGNET_PULL_RADIUS: float = 5.5
const MAGNET_STAR_PULL_SPEED: float = 6.5

const BOOST_PAD_DURATION: float = 1.0
const BOOST_PAD_SPEED_MULT: float = 1.25
const BOOST_PAD_RADIUS: float = 1.8

# Gold Coins & Big Wheels upgrade system (collect coins -> giant monster wheels!)
const COIN_COUNT_PER_TRACK: int = 18
const COIN_PICKUP_RADIUS: float = 1.65
const COIN_RESPAWN_TIME: float = 5.5
const BIG_WHEELS_COINS: int = 5
const MEGA_WHEELS_COINS: int = 10
const BIG_WHEELS_SPEED_MULT: float = 1.14
const MEGA_WHEELS_SPEED_MULT: float = 1.24

# Race rules, wrong-way detection, and catch-up tuning
const COUNTDOWN_DURATION: float = 3.0
const DEFAULT_LAPS: int = 3
const MAX_KARTS: int = 4

const WRONG_WAY_ANGLE_DEG: float = 120.0
const WRONG_WAY_DOT_THRESHOLD: float = -0.5    # cos(120 deg)
const WRONG_WAY_DEBOUNCE_SEC: float = 0.6
const WRONG_WAY_MIN_SPEED: float = 0.6

const FAMILY_CATCHUP_MULT: float = 1.08
const FAMILY_CATCHUP_MIN_GAP_M: float = 2.0

# Optional Super Kid Boost handicap for young players in races/multiplayer
const KID_BOOST_SPEED_MULT: float = 1.45
const KID_BOOST_RIVAL_SCALE: float = 0.80

# AI buddy names and STK-inspired gentle rubber-banding
const AI_BUDDY_NAMES: Array[String] = ["Penny", "Wilber", "Puffy", "Konqi"]
const AI_RUBBERBAND_MIN: float = 0.80
const AI_RUBBERBAND_MAX: float = 1.05
const AI_RUBBERBAND_DIST: float = 15.0

# Network snapshot protocol header constants (v2: match_epoch + timers + magnet_target_id)
const SNAPSHOT_MAGIC: int = 0x534B  # "SK"
const SNAPSHOT_VERSION: int = 2
const SNAPSHOT_HEADER_BYTES: int = 16
const SNAPSHOT_KART_BYTES: int = 32
const SNAPSHOT_MAX_CONFETTI: int = 16
const SNAPSHOT_MAX_BYTES: int = 1024


## 4 distinct high-contrast toy-box kart palettes (Red, Blue, Yellow, Green)
static func get_kart_palette(slot_index: int) -> Dictionary:
	var idx: int = posmod(slot_index, 4)
	match idx:
		0:
			return {
				"name": "Red",
				"body": Color(0.92, 0.17, 0.17),
				"accent": Color(0.98, 0.98, 0.99),
				"trim": Color(1.0, 0.80, 0.12),
				"ring": Color(0.96, 0.25, 0.22),
				"number": "1",
			}
		1:
			return {
				"name": "Blue",
				"body": Color(0.15, 0.50, 0.94),
				"accent": Color(0.97, 0.98, 1.0),
				"trim": Color(0.24, 0.86, 0.96),
				"ring": Color(0.20, 0.62, 1.0),
				"number": "2",
			}
		2:
			return {
				"name": "Yellow",
				"body": Color(0.98, 0.76, 0.10),
				"accent": Color(0.14, 0.68, 0.66),
				"trim": Color(0.98, 0.40, 0.16),
				"ring": Color(1.0, 0.82, 0.18),
				"number": "3",
			}
		_:
			return {
				"name": "Green",
				"body": Color(0.16, 0.74, 0.34),
				"accent": Color(0.98, 0.98, 0.96),
				"trim": Color(0.98, 0.82, 0.16),
				"ring": Color(0.22, 0.84, 0.42),
				"number": "4",
			}


static func get_all_kart_palettes() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for i: int in range(4):
		list.append(get_kart_palette(i))
	return list


static func is_player_controlled(control_type: int) -> bool:
	return control_type == ControlType.HUMAN or control_type == ControlType.REMOTE


static func governor_pct(index: int) -> int:
	return GOVERNOR_PCT[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_name(index: int) -> String:
	return GOVERNOR_NAMES[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_short_name(index: int) -> String:
	return GOVERNOR_SHORT_NAMES[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_max_speed(index: int) -> float:
	return GOVERNOR_MAX_SPEED[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_max_reverse(index: int) -> float:
	return GOVERNOR_MAX_REVERSE[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_accel(index: int) -> float:
	return GOVERNOR_ACCEL[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func governor_slip_factor(index: int) -> float:
	return GOVERNOR_SLIP_FACTOR[clampi(index, 0, GOVERNOR_COUNT - 1)]


static func powerup_name(kind: PowerupType) -> String:
	match kind:
		PowerupType.TURBO_STAR:
			return "Turbo Star"
		PowerupType.BUBBLE_SHIELD:
			return "Bubble Shield"
		PowerupType.CONFETTI_SLOW:
			return "Confetti Slow"
		PowerupType.FRIENDLY_MAGNET:
			return "Friendly Magnet"
	return "None"


static func orientation_label(state: OrientationState) -> String:
	match state:
		OrientationState.AWAY:
			return "AWAY"
		OrientationState.SIDEWAYS:
			return "SIDEWAYS"
		OrientationState.TOWARD:
			return "TOWARD - FLIP!"
	return "SIDEWAYS"


## Convert 2D simulation coordinates (x=East, y=North) to Godot 3D (x=East, y=Up, z=-North).
static func sim_to_world(p: Vector2, elevation: float = 0.0) -> Vector3:
	return Vector3(p.x, elevation, -p.y)


## Convert Godot 3D world position back to 2D simulation coordinates.
static func world_to_sim(v: Vector3) -> Vector2:
	return Vector2(v.x, -v.z)


## Convert 2D simulation yaw to Godot Node3D Y rotation (where local -Z is forward).
static func sim_yaw_to_world_rot_y(sim_yaw: float) -> float:
	return sim_yaw - PI * 0.5
