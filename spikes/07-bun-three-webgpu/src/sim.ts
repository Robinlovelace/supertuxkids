export const FIXED_DT = 1.0 / 60.0;
export const MAX_FRAME_DT = 0.05;

// Backyard Driveway Oval geometry (exact Spike Benchmark Specification)
export const TRACK = {
  arenaWidth: 40.0,
  arenaHeight: 26.0,
  straightLength: 18.0,
  halfStraight: 9.0,
  arcRadius: 9.0,
  roadWidth: 6.5,
  roadHalfWidth: 3.25,
} as const;

// Kart geometry and Ackermann parameters
export const KART_SPEC = {
  length: 1.8,
  width: 1.15,
  wheelbase: 1.4,
  collisionRadius: 0.62,
  maxSteerRad: (34.0 * Math.PI) / 180.0, // 0.5934119 rad
  steerSlewRate: 4.8, // rad/s
  speedSteerFactor: 0.018,
  dragBrake: 7.0, // u/s^2
  activeBrake: 16.0, // u/s^2
  reverseStopThreshold: 0.3, // u/s
  borderRestitution: 0.35,
  borderTangentialRetention: 0.75,
  perpAlignDot: 0.85,
  wheelRadius: 0.24,
} as const;

export interface GovernorStop {
  readonly index: number;
  readonly percent: number;
  readonly name: string;
  readonly shortName: string;
  readonly maxForward: number;
  readonly maxReverse: number;
  readonly accel: number;
}

export const GOVERNOR_STOPS: readonly GovernorStop[] = [
  {
    index: 0,
    percent: 25,
    name: "Training Turtle",
    shortName: "Turtle",
    maxForward: 4.5,
    maxReverse: 2.25,
    accel: 6.5,
  },
  {
    index: 1,
    percent: 45,
    name: "Backyard Cruiser",
    shortName: "Cruiser",
    maxForward: 7.5,
    maxReverse: 3.75,
    accel: 10.5,
  },
  {
    index: 2,
    percent: 70,
    name: "Club Racer",
    shortName: "Racer",
    maxForward: 11.5,
    maxReverse: 5.75,
    accel: 15.0,
  },
  {
    index: 3,
    percent: 100,
    name: "Turbo",
    shortName: "Turbo",
    maxForward: 15.5,
    maxReverse: 7.75,
    accel: 20.0,
  },
] as const;

export const DEFAULT_GOVERNOR_INDEX = 1; // 45% Backyard Cruiser

export type CameraMode = "overhead" | "stand" | "chase";

export const CAMERA_MODES: readonly { id: CameraMode; label: string }[] = [
  { id: "overhead", label: "Fixed Overhead" },
  { id: "stand", label: "Driver's Stand" },
  { id: "chase", label: "Chase Cam" },
] as const;

export type OrientationStatus = "AWAY" | "SIDEWAYS" | "TOWARD";

// 5-stage T12 RC signal conditioning pipeline
export interface AxisConfig {
  min: number;
  centre: number;
  max: number;
  invert: boolean;
  deadzone: number; // 0.0 - 0.20 (default 0.06)
  expo: number; // 0.0 - 0.80 (default 0.30)
  dualRate: number; // 0.60 - 1.00 (default 1.0)
}

export const DEFAULT_THROTTLE_CONFIG: AxisConfig = {
  min: -1.0,
  centre: 0.0,
  max: 1.0,
  invert: false,
  deadzone: 0.06,
  expo: 0.3,
  dualRate: 1.0,
};

export const DEFAULT_STEER_CONFIG: AxisConfig = {
  min: -1.0,
  centre: 0.0,
  max: 1.0,
  invert: false,
  deadzone: 0.06,
  expo: 0.3,
  dualRate: 1.0,
};

export function clamp(val: number, lo: number, hi: number): number {
  return val < lo ? lo : val > hi ? hi : val;
}

export function normalizeAngle(angle: number): number {
  let a = angle;
  while (a > Math.PI) a -= Math.PI * 2;
  while (a < -Math.PI) a += Math.PI * 2;
  return a;
}

export function calibrateAxis(
  raw: number,
  min: number,
  centre: number,
  max: number
): number {
  if (raw >= centre) {
    const span = max - centre;
    if (span <= 1e-6) return 0;
    return clamp((raw - centre) / span, 0, 1);
  }
  const span = centre - min;
  if (span <= 1e-6) return 0;
  return clamp((raw - centre) / span, -1, 0);
}

export function applyDeadzone(x: number, deadzone: number): number {
  const dz = clamp(deadzone, 0, 0.5);
  const absX = Math.abs(x);
  if (absX <= dz) return 0;
  return Math.sign(x) * ((absX - dz) / (1.0 - dz));
}

export function applyExpo(x: number, expo: number): number {
  const e = clamp(expo, 0, 0.9);
  return (1.0 - e) * x + e * x * x * x;
}

export function conditionAxis(raw: number, cfg: AxisConfig): number {
  let x = calibrateAxis(raw, cfg.min, cfg.centre, cfg.max);
  if (cfg.invert) x = -x;
  x = applyDeadzone(x, cfg.deadzone);
  x = applyExpo(x, cfg.expo);
  return clamp(x * cfg.dualRate, -1.0, 1.0);
}

export interface TrackSDF {
  cx: number;
  cy: number;
  distFromSpine: number;
  offset: number; // signed lateral offset from centreline: + outer, - inner
  outwardX: number; // radial outward unit vector
  outwardY: number;
  tangentX: number; // CCW forward racing tangent unit vector
  tangentY: number;
}

export function queryTrackSDF(x: number, y: number): TrackSDF {
  const cx = clamp(x, -TRACK.halfStraight, TRACK.halfStraight);
  const cy = 0.0;
  const dx = x - cx;
  const dy = y - cy;
  const distFromSpine = Math.hypot(dx, dy);

  let outwardX: number;
  let outwardY: number;
  if (distFromSpine > 1e-6) {
    outwardX = dx / distFromSpine;
    outwardY = dy / distFromSpine;
  } else {
    outwardX = 0.0;
    outwardY = -1.0;
  }

  // CCW racing tangent: south (+1,0), east (0,+1), north (-1,0), west (0,-1)
  const tangentX = -outwardY;
  const tangentY = outwardX;

  return {
    cx,
    cy,
    distFromSpine,
    offset: distFromSpine - TRACK.arcRadius,
    outwardX,
    outwardY,
    tangentX,
    tangentY,
  };
}

export const TRACK_PERIMETER =
  2.0 * TRACK.straightLength + 2.0 * Math.PI * TRACK.arcRadius;

export interface TrackSample {
  x: number;
  y: number;
  tangentX: number;
  tangentY: number;
  outwardX: number;
  outwardY: number;
  yaw: number;
}

/**
 * Sample a point along the CCW oval centreline (plus optional lateral offset).
 * s = 0 starts at south straight centre (0, -9) heading East (+x).
 */
export function sampleOvalPoint(sInput: number, lateralOffset = 0): TrackSample {
  let s = sInput % TRACK_PERIMETER;
  if (s < 0) s += TRACK_PERIMETER;

  const halfStr = TRACK.halfStraight;
  const r = TRACK.arcRadius + lateralOffset;
  const arcLen = Math.PI * TRACK.arcRadius;

  // Segment 0: south straight east half (0 -> +9, y = -9)
  if (s < halfStr) {
    const x = s;
    const y = -r;
    return { x, y, tangentX: 1, tangentY: 0, outwardX: 0, outwardY: -1, yaw: 0 };
  }
  s -= halfStr;

  // Segment 1: east semicircle (-pi/2 -> +pi/2)
  if (s < arcLen) {
    const theta = -Math.PI * 0.5 + (s / arcLen) * Math.PI;
    const ox = Math.cos(theta);
    const oy = Math.sin(theta);
    const tx = -oy;
    const ty = ox;
    return {
      x: halfStr + ox * r,
      y: oy * r,
      tangentX: tx,
      tangentY: ty,
      outwardX: ox,
      outwardY: oy,
      yaw: Math.atan2(ty, tx),
    };
  }
  s -= arcLen;

  // Segment 2: north straight (+9 -> -9, y = +9)
  if (s < TRACK.straightLength) {
    const x = halfStr - s;
    const y = r;
    return {
      x,
      y,
      tangentX: -1,
      tangentY: 0,
      outwardX: 0,
      outwardY: 1,
      yaw: Math.PI,
    };
  }
  s -= TRACK.straightLength;

  // Segment 3: west semicircle (+pi/2 -> +3pi/2)
  if (s < arcLen) {
    const theta = Math.PI * 0.5 + (s / arcLen) * Math.PI;
    const ox = Math.cos(theta);
    const oy = Math.sin(theta);
    const tx = -oy;
    const ty = ox;
    return {
      x: -halfStr + ox * r,
      y: oy * r,
      tangentX: tx,
      tangentY: ty,
      outwardX: ox,
      outwardY: oy,
      yaw: Math.atan2(ty, tx),
    };
  }
  s -= arcLen;

  // Segment 4: south straight west half (-9 -> 0, y = -9)
  const x = -halfStr + s;
  const y = -r;
  return { x, y, tangentX: 1, tangentY: 0, outwardX: 0, outwardY: -1, yaw: 0 };
}

export interface CheckpointGate {
  readonly id: number;
  readonly name: string;
  readonly axis: "x" | "y"; // coordinate that crosses threshold
  readonly threshold: number;
  readonly direction: 1 | -1; // required crossing sign along axis
  readonly perpMin: number;
  readonly perpMax: number;
  readonly isStartFinish: boolean;
  readonly centerX: number;
  readonly centerY: number;
}

// 4 ordered anti-cheat gates around the CCW loop:
// CP 1 (East) -> CP 2 (North) -> CP 3 (West) -> CP 4 (South Start/Finish)
export const CHECKPOINTS: readonly CheckpointGate[] = [
  {
    id: 0,
    name: "East",
    axis: "y",
    threshold: 0.0,
    direction: 1, // heading North (+y)
    perpMin: TRACK.halfStraight + TRACK.arcRadius - TRACK.roadHalfWidth - 0.5,
    perpMax: TRACK.halfStraight + TRACK.arcRadius + TRACK.roadHalfWidth + 0.5,
    isStartFinish: false,
    centerX: TRACK.halfStraight + TRACK.arcRadius,
    centerY: 0.0,
  },
  {
    id: 1,
    name: "North",
    axis: "x",
    threshold: 0.0,
    direction: -1, // heading West (-x)
    perpMin: TRACK.arcRadius - TRACK.roadHalfWidth - 0.5,
    perpMax: TRACK.arcRadius + TRACK.roadHalfWidth + 0.5,
    isStartFinish: false,
    centerX: 0.0,
    centerY: TRACK.arcRadius,
  },
  {
    id: 2,
    name: "West",
    axis: "y",
    threshold: 0.0,
    direction: -1, // heading South (-y, TOWARD camera!)
    perpMin: -(TRACK.halfStraight + TRACK.arcRadius + TRACK.roadHalfWidth + 0.5),
    perpMax: -(TRACK.halfStraight + TRACK.arcRadius - TRACK.roadHalfWidth - 0.5),
    isStartFinish: false,
    centerX: -(TRACK.halfStraight + TRACK.arcRadius),
    centerY: 0.0,
  },
  {
    id: 3,
    name: "South Start/Finish",
    axis: "x",
    threshold: 0.0,
    direction: 1, // heading East (+x)
    perpMin: -(TRACK.arcRadius + TRACK.roadHalfWidth + 0.5),
    perpMax: -(TRACK.arcRadius - TRACK.roadHalfWidth - 0.5),
    isStartFinish: true,
    centerX: 0.0,
    centerY: -TRACK.arcRadius,
  },
] as const;

export function classifyOrientation(
  yaw: number,
  camForwardX = 0.0,
  camForwardY = 1.0
): OrientationStatus {
  const fx = Math.cos(yaw);
  const fy = Math.sin(yaw);
  const dot = fx * camForwardX + fy * camForwardY;
  if (dot < -0.25) return "TOWARD";
  if (dot > 0.25) return "AWAY";
  return "SIDEWAYS";
}

export interface KartState {
  x: number;
  y: number;
  yaw: number; // radians, 0 = East (+x), +pi/2 = North (+y)
  v: number; // signed longitudinal speed (u/s)
  steerAngle: number; // front wheel angle delta (rad, +left / -right)
  omega: number; // current yaw rate (rad/s)
  bounceVx: number; // damped soft-border deflection velocity
  bounceVy: number;
  wheelSpin: number;
  bodyRoll: number;
  bodyPitch: number;
  braking: boolean;
  wallBumps: number;
  wallBumpCooldown: number;
}

export interface LapTracker {
  lap: number;
  completedLaps: number;
  nextCheckpoint: number; // 0..3
  checkpointsPassed: number; // 0..3 on current lap
  lapTimer: number;
  lastLapTime: number | null;
  bestLapTime: number | null;
}

export interface ControlInput {
  throttle: number; // [-1, +1], conditioned
  steer: number; // [-1, +1], -1 = car left (Blue), +1 = car right (Orange)
}

export interface SimState {
  tick: number;
  simTime: number;
  governorIndex: number;
  cameraModeIndex: number;
  player: KartState;
  ai: KartState;
  aiProgress: number;
  laps: LapTracker;
  orientation: OrientationStatus;
  lastInput: ControlInput;
}

function createKart(x: number, y: number, yaw: number): KartState {
  return {
    x,
    y,
    yaw,
    v: 0,
    steerAngle: 0,
    omega: 0,
    bounceVx: 0,
    bounceVy: 0,
    wheelSpin: 0,
    bodyRoll: 0,
    bodyPitch: 0,
    braking: false,
    wallBumps: 0,
    wallBumpCooldown: 0,
  };
}

export function createInitialSimState(): SimState {
  // Player starts on south straight just behind start/finish line heading East
  const player = createKart(-2.6, -9.8, 0.0);
  // AI pace kart ("Pip") starts ahead on south straight in the inner lane
  const ai = createKart(5.2, -7.8, 0.0);

  return {
    tick: 0,
    simTime: 0,
    governorIndex: DEFAULT_GOVERNOR_INDEX,
    cameraModeIndex: 0,
    player,
    ai,
    aiProgress: 5.2,
    laps: {
      lap: 1,
      completedLaps: 0,
      nextCheckpoint: 0,
      checkpointsPassed: 0,
      lapTimer: 0,
      lastLapTime: null,
      bestLapTime: null,
    },
    orientation: classifyOrientation(player.yaw),
    lastInput: { throttle: 0, steer: 0 },
  };
}

export function resetSimState(state: SimState): void {
  const fresh = createInitialSimState();
  fresh.governorIndex = state.governorIndex;
  fresh.cameraModeIndex = state.cameraModeIndex;
  Object.assign(state, fresh);
}

export function getGovernor(state: SimState): GovernorStop {
  return GOVERNOR_STOPS[state.governorIndex] ?? GOVERNOR_STOPS[1]!;
}

export function setGovernorIndex(state: SimState, index: number): void {
  state.governorIndex = clamp(Math.round(index), 0, GOVERNOR_STOPS.length - 1);
  const gov = getGovernor(state);
  state.player.v = clamp(state.player.v, -gov.maxReverse, gov.maxForward);
}

export function cycleGovernor(state: SimState): void {
  setGovernorIndex(state, (state.governorIndex + 1) % GOVERNOR_STOPS.length);
}

export function cycleCameraMode(state: SimState): CameraMode {
  state.cameraModeIndex = (state.cameraModeIndex + 1) % CAMERA_MODES.length;
  return CAMERA_MODES[state.cameraModeIndex]!.id;
}

export function getCameraMode(state: SimState): CameraMode {
  return CAMERA_MODES[state.cameraModeIndex]!.id;
}

export function stepKartPhysics(
  kart: KartState,
  input: ControlInput,
  gov: GovernorStop,
  dt: number
): boolean {
  const prevV = kart.v;
  const throttle = clamp(input.throttle, -1, 1);
  const steer = clamp(input.steer, -1, 1);

  // Speed-sensitive steering limit: delta_eff = delta_max / (1 + 0.018 * v^2)
  const deltaEff =
    KART_SPEC.maxSteerRad /
    (1.0 + KART_SPEC.speedSteerFactor * kart.v * kart.v);
  // Car-relative: steer > 0 turns car-right -> CW in 2D -> negative delta
  const targetDelta = -steer * deltaEff;
  const maxSlew = KART_SPEC.steerSlewRate * dt;
  const deltaDiff = targetDelta - kart.steerAngle;
  kart.steerAngle += clamp(deltaDiff, -maxSlew, maxSlew);

  // Longitudinal dynamics: ESC drag brake, active brake, reverse transition
  let braking = false;
  if (Math.abs(throttle) < 0.01) {
    if (Math.abs(kart.v) <= KART_SPEC.dragBrake * dt) {
      kart.v = 0;
    } else {
      kart.v -= Math.sign(kart.v) * KART_SPEC.dragBrake * dt;
    }
  } else if (throttle > 0) {
    if (kart.v < -KART_SPEC.reverseStopThreshold) {
      kart.v += KART_SPEC.activeBrake * throttle * dt;
      braking = true;
    } else {
      kart.v += gov.accel * throttle * dt;
    }
  } else {
    if (kart.v > KART_SPEC.reverseStopThreshold) {
      kart.v += KART_SPEC.activeBrake * throttle * dt;
      braking = true;
    } else {
      kart.v += gov.accel * 0.72 * throttle * dt;
      braking = true;
    }
  }

  // Enforce current governor forward and reverse speed caps immediately
  kart.v = clamp(kart.v, -gov.maxReverse, gov.maxForward);
  kart.braking = braking || kart.v < -0.15;

  // Ackermann yaw integration: omega = (v / L) * tan(delta)
  kart.omega = (kart.v / KART_SPEC.wheelbase) * Math.tan(kart.steerAngle);
  kart.yaw = normalizeAngle(kart.yaw + kart.omega * dt);

  // Position integration + bounce velocity damping
  const fwdX = Math.cos(kart.yaw);
  const fwdY = Math.sin(kart.yaw);
  kart.x += (fwdX * kart.v + kart.bounceVx) * dt;
  kart.y += (fwdY * kart.v + kart.bounceVy) * dt;

  const bounceDecay = Math.exp(-9.0 * dt);
  kart.bounceVx *= bounceDecay;
  kart.bounceVy *= bounceDecay;
  if (Math.hypot(kart.bounceVx, kart.bounceVy) < 0.01) {
    kart.bounceVx = 0;
    kart.bounceVy = 0;
  }

  // Soft bouncy border collision (zero wall sticking)
  if (kart.wallBumpCooldown > 0) {
    kart.wallBumpCooldown = Math.max(0, kart.wallBumpCooldown - dt);
  }
  const hitWall = resolveSoftBorder(kart, dt);

  // Secondary visual dynamics (wheel spin, body roll up to 7 deg, subtle pitch)
  kart.wheelSpin += (kart.v * dt) / KART_SPEC.wheelRadius;
  const accelActual = (kart.v - prevV) / dt;
  const targetRoll = clamp(kart.v * kart.omega * 0.012, -0.122, 0.122);
  const targetPitch = clamp(accelActual * 0.0045, -0.06, 0.06);
  const damp = 1.0 - Math.exp(-12.0 * dt);
  kart.bodyRoll += (targetRoll - kart.bodyRoll) * damp;
  kart.bodyPitch += (targetPitch - kart.bodyPitch) * damp;

  return hitWall;
}

function resolveSoftBorder(kart: KartState, dt: number): boolean {
  const sdf = queryTrackSDF(kart.x, kart.y);
  const maxOffset = TRACK.roadHalfWidth - KART_SPEC.collisionRadius;

  if (Math.abs(sdf.offset) <= maxOffset) {
    return false;
  }

  // Inward normal pointing back toward track centreline
  const outerHit = sdf.offset > maxOffset;
  const pen = outerHit ? sdf.offset - maxOffset : -maxOffset - sdf.offset;
  const nx = outerHit ? -sdf.outwardX : sdf.outwardX;
  const ny = outerHit ? -sdf.outwardY : sdf.outwardY;

  // Clean push-out along inward normal
  kart.x += nx * pen;
  kart.y += ny * pen;

  const fwdX = Math.cos(kart.yaw);
  const fwdY = Math.sin(kart.yaw);
  const vx = fwdX * kart.v + kart.bounceVx;
  const vy = fwdY * kart.v + kart.bounceVy;
  const vn = vx * nx + vy * ny;

  // Choose preferred wall tangent: match forward direction unless nearly perpendicular,
  // in which case guide gently along CCW track tangent so kids curve back onto track
  const fwdDotN = fwdX * nx + fwdY * ny;
  const fwdDotT = fwdX * sdf.tangentX + fwdY * sdf.tangentY;
  const nearPerp = Math.abs(fwdDotN) > KART_SPEC.perpAlignDot;
  const tanSign = nearPerp ? 1.0 : fwdDotT >= 0 ? 1.0 : -1.0;
  const tx = sdf.tangentX * tanSign;
  const ty = sdf.tangentY * tanSign;
  const targetTanYaw = Math.atan2(ty, tx);
  const yawErr = normalizeAngle(targetTanYaw - kart.yaw);

  if (vn < 0) {
    const vtx = vx - vn * nx;
    const vty = vy - vn * ny;

    // Soft foam reflection: 0.35 restitution + 0.75 tangential retention
    const nvx =
      vtx * KART_SPEC.borderTangentialRetention -
      nx * (vn * KART_SPEC.borderRestitution);
    const nvy =
      vty * KART_SPEC.borderTangentialRetention -
      ny * (vn * KART_SPEC.borderRestitution);

    // Aligning yaw nudge prevents pinning nose-first into a barrier
    const alignStep = nearPerp
      ? clamp(yawErr, -0.42, 0.42)
      : clamp(yawErr * 0.45, -0.26, 0.26);
    kart.yaw = normalizeAngle(kart.yaw + alignStep);

    const newFwdX = Math.cos(kart.yaw);
    const newFwdY = Math.sin(kart.yaw);
    const projFwd = nvx * newFwdX + nvy * newFwdY;
    // Keep bounce impulse in planar bounceVx/Vy while preventing nose-first wall hits
    // from forcing forward throttle into negative reverse oscillation
    const forwardAfter =
      kart.v >= 0 ? Math.max(0, projFwd) : Math.min(0, projFwd);
    kart.v = forwardAfter;
    kart.bounceVx = nvx - newFwdX * forwardAfter;
    kart.bounceVy = nvy - newFwdY * forwardAfter;

    if (kart.wallBumpCooldown <= 0) {
      kart.wallBumps += 1;
      kart.wallBumpCooldown = 0.25;
    }
  } else if (nearPerp && Math.abs(kart.v) > 0.1) {
    // Still leaning nose-first into wall at low speed: continue gentle curve-out
    kart.yaw = normalizeAngle(
      kart.yaw + clamp(yawErr, -3.5 * dt, 3.5 * dt)
    );
  }

  return true;
}

function crossedGate(
  gate: CheckpointGate,
  prevX: number,
  prevY: number,
  currX: number,
  currY: number
): boolean {
  const prevAxis = gate.axis === "x" ? prevX : prevY;
  const currAxis = gate.axis === "x" ? currX : currY;
  const prevPerp = gate.axis === "x" ? prevY : prevX;
  const currPerp = gate.axis === "x" ? currY : currX;

  if (gate.direction === 1) {
    if (!(prevAxis < gate.threshold && currAxis >= gate.threshold)) return false;
  } else {
    if (!(prevAxis > gate.threshold && currAxis <= gate.threshold)) return false;
  }

  const denom = currAxis - prevAxis;
  if (Math.abs(denom) < 1e-8) return false;
  const t = (gate.threshold - prevAxis) / denom;
  const crossPerp = prevPerp + (currPerp - prevPerp) * t;
  return crossPerp >= gate.perpMin && crossPerp <= gate.perpMax;
}

export function updateCheckpoints(
  laps: LapTracker,
  prevX: number,
  prevY: number,
  currX: number,
  currY: number
): boolean {
  const gate = CHECKPOINTS[laps.nextCheckpoint];
  if (!gate) return false;

  if (!crossedGate(gate, prevX, prevY, currX, currY)) {
    return false;
  }

  if (gate.isStartFinish) {
    // Only reaches here when nextCheckpoint === 3 (East, North, West all cleared in order)
    laps.lastLapTime = laps.lapTimer;
    if (laps.bestLapTime === null || laps.lapTimer < laps.bestLapTime) {
      laps.bestLapTime = laps.lapTimer;
    }
    laps.completedLaps += 1;
    laps.lap += 1;
    laps.lapTimer = 0;
    laps.nextCheckpoint = 0;
    laps.checkpointsPassed = 0;
    return true;
  }

  laps.checkpointsPassed += 1;
  laps.nextCheckpoint += 1;
  return false;
}

/**
 * Project any 2D position (x, y) onto the closest CCW arc-length progress s along the oval.
 */
export function projectOntoOvalProgress(x: number, y: number): number {
  const halfStr = TRACK.halfStraight;
  const r = TRACK.arcRadius;
  const arcLen = Math.PI * r;

  if (x > halfStr) {
    const theta = Math.atan2(y, x - halfStr); // [-pi/2, +pi/2]
    return halfStr + (theta + Math.PI * 0.5) * r;
  }
  if (x < -halfStr) {
    let theta = Math.atan2(y, x + halfStr);
    if (theta < 0) theta += Math.PI * 2; // [pi/2, 3*pi/2]
    return halfStr + arcLen + TRACK.straightLength + (theta - Math.PI * 0.5) * r;
  }
  if (y >= 0) {
    // North straight (+9 -> -9)
    return halfStr + arcLen + (halfStr - x);
  }
  // South straight (-9 -> +9): x >= 0 is [0, 9], x < 0 is [perimeter - 9, perimeter)
  return x >= 0 ? x : TRACK_PERIMETER + x;
}

function computeAiInput(state: SimState): ControlInput {
  // Pure-pursuit Ackermann driver locked to true projected oval progress
  const ai = state.ai;
  const lookAheadDist = 4.6;
  const paceSpeed = 6.2;

  state.aiProgress = projectOntoOvalProgress(ai.x, ai.y);
  const target = sampleOvalPoint(state.aiProgress + lookAheadDist, -1.05);
  const dx = target.x - ai.x;
  const dy = target.y - ai.y;
  const desiredYaw = Math.atan2(dy, dx);
  const yawErr = normalizeAngle(desiredYaw - ai.yaw);

  // Positive yawErr means target is to car's LEFT -> negative steerInput
  const steer = clamp(-yawErr * 1.5, -1.0, 1.0);
  const speedRatio = clamp((paceSpeed - ai.v) * 0.65, -0.3, 1.0);
  return { throttle: clamp(speedRatio, 0.25, 0.9), steer };
}

function resolveKartToKartBump(a: KartState, b: KartState): void {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  const dist = Math.hypot(dx, dy);
  const minDist = KART_SPEC.collisionRadius * 2.05;
  if (dist >= minDist || dist < 1e-6) return;

  const nx = dx / dist;
  const ny = dy / dist;
  const overlap = (minDist - dist) * 0.5;
  a.x -= nx * overlap;
  a.y -= ny * overlap;
  b.x += nx * overlap;
  b.y += ny * overlap;

  // Soft playful elastic nudge
  const push = 1.4;
  a.bounceVx -= nx * push;
  a.bounceVy -= ny * push;
  b.bounceVx += nx * push;
  b.bounceVy += ny * push;
}

export function stepSimulation(
  state: SimState,
  playerInput: ControlInput,
  dt = FIXED_DT
): void {
  const prevX = state.player.x;
  const prevY = state.player.y;

  const playerGov = getGovernor(state);
  stepKartPhysics(state.player, playerInput, playerGov, dt);

  const aiInput = computeAiInput(state);
  // AI runs on Backyard Cruiser pace stop so it stays friendly and passable
  stepKartPhysics(state.ai, aiInput, GOVERNOR_STOPS[1]!, dt);

  resolveKartToKartBump(state.player, state.ai);

  state.tick += 1;
  state.simTime += dt;
  state.laps.lapTimer += dt;

  updateCheckpoints(state.laps, prevX, prevY, state.player.x, state.player.y);
  state.orientation = classifyOrientation(state.player.yaw);
  state.lastInput = {
    throttle: clamp(playerInput.throttle, -1, 1),
    steer: clamp(playerInput.steer, -1, 1),
  };
}
