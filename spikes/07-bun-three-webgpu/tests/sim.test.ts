import { describe, expect, test } from "bun:test";
import {
  applyDeadzone,
  applyExpo,
  calibrateAxis,
  classifyOrientation,
  conditionAxis,
  createInitialSimState,
  cycleCameraMode,
  cycleGovernor,
  DEFAULT_STEER_CONFIG,
  FIXED_DT,
  getCameraMode,
  getGovernor,
  GOVERNOR_STOPS,
  KART_SPEC,
  queryTrackSDF,
  setGovernorIndex,
  stepKartPhysics,
  stepSimulation,
  TRACK,
  updateCheckpoints,
  type AxisConfig,
} from "../src/sim.ts";

describe("T12 RC signal conditioning pipeline", () => {
  test("calibration normalises asymmetric radio trim min/centre/max", () => {
    // Simulated drifted gimbal: min=-0.92, centre=0.04, max=0.96
    expect(calibrateAxis(0.04, -0.92, 0.04, 0.96)).toBeCloseTo(0.0, 6);
    expect(calibrateAxis(0.96, -0.92, 0.04, 0.96)).toBeCloseTo(1.0, 6);
    expect(calibrateAxis(-0.92, -0.92, 0.04, 0.96)).toBeCloseTo(-1.0, 6);
    expect(calibrateAxis(0.5, -0.92, 0.04, 0.96)).toBeCloseTo(0.5, 6);
  });

  test("smooth 6% deadzone zeroes centre noise without edge jump", () => {
    expect(applyDeadzone(0.0, 0.06)).toBe(0);
    expect(applyDeadzone(0.059, 0.06)).toBe(0);
    expect(applyDeadzone(-0.06, 0.06)).toBe(0);
    // Just outside deadzone starts continuously near zero
    const justOutside = applyDeadzone(0.061, 0.06);
    expect(justOutside).toBeGreaterThan(0);
    expect(justOutside).toBeLessThan(0.002);
    // Full deflection preserves 1.0
    expect(applyDeadzone(1.0, 0.06)).toBeCloseTo(1.0, 6);
    expect(applyDeadzone(-1.0, 0.06)).toBeCloseTo(-1.0, 6);
  });

  test("30% RC expo softens mid-stick while keeping 100% full lock", () => {
    // y = 0.7 * x + 0.3 * x^3 -> at x=0.5: 0.35 + 0.0375 = 0.3875
    expect(applyExpo(0.5, 0.3)).toBeCloseTo(0.3875, 6);
    expect(applyExpo(-0.5, 0.3)).toBeCloseTo(-0.3875, 6);
    expect(applyExpo(1.0, 0.3)).toBeCloseTo(1.0, 6);
    expect(applyExpo(-1.0, 0.3)).toBeCloseTo(-1.0, 6);
  });

  test("full 5-stage pipeline applies calibrate -> invert -> deadzone -> expo -> dualRate", () => {
    const cfg: AxisConfig = {
      ...DEFAULT_STEER_CONFIG,
      min: -0.9,
      centre: 0.1,
      max: 0.9,
      invert: true,
      deadzone: 0.06,
      expo: 0.3,
      dualRate: 0.8,
    };

    // At resting trim centre -> 0
    expect(conditionAxis(0.1, cfg)).toBe(0);
    // Inside deadzone around centre -> 0
    expect(conditionAxis(0.14, cfg)).toBe(0);
    // Full positive raw -> inverted to -1.0 -> dual-rate -0.8
    expect(conditionAxis(0.9, cfg)).toBeCloseTo(-0.8, 6);
    // Full negative raw -> inverted to +1.0 -> dual-rate +0.8
    expect(conditionAxis(-0.9, cfg)).toBeCloseTo(0.8, 6);
  });
});

describe("Ackermann steering and orientation reversal", () => {
  test("orientation classification relative to stationary +Y north camera", () => {
    expect(classifyOrientation(Math.PI * 0.5)).toBe("AWAY");
    expect(classifyOrientation(-Math.PI * 0.5)).toBe("TOWARD");
    expect(classifyOrientation(0)).toBe("SIDEWAYS");
    expect(classifyOrientation(Math.PI)).toBe("SIDEWAYS");
    // Boundary checks around +/- 0.25 (sin(yaw))
    expect(classifyOrientation(Math.asin(0.3))).toBe("AWAY");
    expect(classifyOrientation(Math.asin(-0.3))).toBe("TOWARD");
    expect(classifyOrientation(Math.asin(0.2))).toBe("SIDEWAYS");
    expect(classifyOrientation(Math.asin(-0.2))).toBe("SIDEWAYS");
  });

  test("steering right moves screen-right when AWAY and screen-left when TOWARD", () => {
    const gov = GOVERNOR_STOPS[1]!;

    // Case 1: Heading AWAY (North, yaw = +pi/2), push steer RIGHT (+1)
    const awayState = createInitialSimState();
    awayState.player.x = 18.0;
    awayState.player.y = -2.0;
    awayState.player.yaw = Math.PI * 0.5;
    awayState.player.v = 5.0;
    expect(classifyOrientation(awayState.player.yaw)).toBe("AWAY");

    const startX1 = awayState.player.x;
    for (let i = 0; i < 20; i++) {
      stepKartPhysics(awayState.player, { throttle: 0.6, steer: 1.0 }, gov, FIXED_DT);
    }
    // Steering right while moving North curves toward +X (screen RIGHT)
    expect(awayState.player.x).toBeGreaterThan(startX1 + 0.3);
    expect(awayState.player.omega).toBeLessThan(0);

    // Case 2: Heading TOWARD (South, yaw = -pi/2), push steer RIGHT (+1)
    const towardState = createInitialSimState();
    towardState.player.x = -18.0;
    towardState.player.y = 2.0;
    towardState.player.yaw = -Math.PI * 0.5;
    towardState.player.v = 5.0;
    expect(classifyOrientation(towardState.player.yaw)).toBe("TOWARD");

    const startX2 = towardState.player.x;
    for (let i = 0; i < 20; i++) {
      stepKartPhysics(towardState.player, { throttle: 0.6, steer: 1.0 }, gov, FIXED_DT);
    }
    // Same right-stick push while heading TOWARD camera curves toward -X (screen LEFT!)
    expect(towardState.player.x).toBeLessThan(startX2 - 0.3);
    expect(towardState.player.omega).toBeLessThan(0);
  });

  test("Ackermann reverse inverts yaw sign when backing up", () => {
    const state = createInitialSimState();
    state.player.x = 0;
    state.player.y = -9.0;
    state.player.yaw = Math.PI * 0.5;
    state.player.v = -3.0; // moving in reverse
    for (let i = 0; i < 12; i++) {
      stepKartPhysics(
        state.player,
        { throttle: -0.8, steer: 1.0 },
        GOVERNOR_STOPS[1]!,
        FIXED_DT
      );
    }
    // Wheels turned right (delta < 0) with v < 0 -> omega = (v / L) * tan(delta) > 0
    expect(state.player.steerAngle).toBeLessThan(0);
    expect(state.player.v).toBeLessThan(0);
    expect(state.player.omega).toBeGreaterThan(0);
  });
});

describe("Checkpoint anti-cheat order", () => {
  test("backing over Start/Finish or skipping gates never increments lap", () => {
    const state = createInitialSimState();

    // Drive forward past Start/Finish (x=0, y=-9) without clearing East/North/West
    expect(updateCheckpoints(state.laps, -1, -9, 1, -9)).toBe(false);
    expect(state.laps.lap).toBe(1);
    expect(state.laps.completedLaps).toBe(0);

    // Reverse backwards over Start/Finish
    expect(updateCheckpoints(state.laps, 1, -9, -1, -9)).toBe(false);
    expect(state.laps.lap).toBe(1);

    // Cross East (CP 1/4), then turn back and cross South without North/West
    expect(updateCheckpoints(state.laps, 18, -1, 18, 1)).toBe(false);
    expect(state.laps.checkpointsPassed).toBe(1);
    expect(updateCheckpoints(state.laps, -1, -9, 1, -9)).toBe(false);
    expect(state.laps.lap).toBe(1);

    // Try skipping North and crossing West directly
    expect(updateCheckpoints(state.laps, -18, 1, -18, -1)).toBe(false);
    expect(state.laps.checkpointsPassed).toBe(1);
  });

  test("crossing East -> North -> West -> South in order completes lap and records time", () => {
    const state = createInitialSimState();
    state.laps.lapTimer = 14.25;

    // 1. East heading North (+y)
    expect(updateCheckpoints(state.laps, 18, -0.5, 18, 0.5)).toBe(false);
    expect(state.laps.checkpointsPassed).toBe(1);

    // 2. North heading West (-x)
    expect(updateCheckpoints(state.laps, 0.5, 9, -0.5, 9)).toBe(false);
    expect(state.laps.checkpointsPassed).toBe(2);

    // 3. West heading South (-y)
    expect(updateCheckpoints(state.laps, -18, 0.5, -18, -0.5)).toBe(false);
    expect(state.laps.checkpointsPassed).toBe(3);

    // Backing over South Start/Finish still rejected even with 3/4 checkpoints cleared
    expect(updateCheckpoints(state.laps, 0.5, -9, -0.5, -9)).toBe(false);
    expect(state.laps.lap).toBe(1);

    // 4. Crossing South Start/Finish heading East (+x) completes the lap
    expect(updateCheckpoints(state.laps, -0.5, -9, 0.5, -9)).toBe(true);
    expect(state.laps.lap).toBe(2);
    expect(state.laps.completedLaps).toBe(1);
    expect(state.laps.checkpointsPassed).toBe(0);
    expect(state.laps.lastLapTime).toBeCloseTo(14.25, 5);
    expect(state.laps.bestLapTime).toBeCloseTo(14.25, 5);
    expect(state.laps.lapTimer).toBe(0);
  });
});

describe("Soft bouncy borders (zero wall sticking)", () => {
  const maxAllowedOffset = TRACK.roadHalfWidth - KART_SPEC.collisionRadius + 0.02;

  test("nose-first full-throttle impact on South outer wall bounces and glides without sticking", () => {
    const state = createInitialSimState();
    // Place kart aiming straight perpendicular into the South outer wall
    state.player.x = 0.0;
    state.player.y = -10.5;
    state.player.yaw = -Math.PI * 0.5; // straight South into outer rail
    state.player.v = 7.0;

    let minOffsetViolation = 0;
    const startX = state.player.x;
    for (let i = 0; i < 180; i++) {
      stepKartPhysics(
        state.player,
        { throttle: 1.0, steer: 0.0 },
        GOVERNOR_STOPS[1]!,
        FIXED_DT
      );
      const sdf = queryTrackSDF(state.player.x, state.player.y);
      minOffsetViolation = Math.max(minOffsetViolation, Math.abs(sdf.offset));
    }

    expect(minOffsetViolation).toBeLessThanOrEqual(maxAllowedOffset);
    expect(state.player.wallBumps).toBeGreaterThanOrEqual(1);
    // Kart aligned and glided forward along the straight rather than pinning nose-first
    expect(state.player.x).toBeGreaterThan(startX + 4.0);
    expect(state.player.v).toBeGreaterThan(3.0);
  });

  test("nose-first full-throttle impact on inner wall and East curved wall never sticks", () => {
    // Inner wall hit
    const innerState = createInitialSimState();
    innerState.player.x = 0.0;
    innerState.player.y = -7.2;
    innerState.player.yaw = Math.PI * 0.5; // straight North into inner rail
    innerState.player.v = 6.5;

    for (let i = 0; i < 180; i++) {
      stepKartPhysics(
        innerState.player,
        { throttle: 1.0, steer: 0.0 },
        GOVERNOR_STOPS[1]!,
        FIXED_DT
      );
      const sdf = queryTrackSDF(innerState.player.x, innerState.player.y);
      expect(Math.abs(sdf.offset)).toBeLessThanOrEqual(maxAllowedOffset);
    }
    expect(Math.hypot(innerState.player.x, innerState.player.y + 7.2)).toBeGreaterThan(4.0);

    // East semicircular outer curve hit
    const curveState = createInitialSimState();
    curveState.player.x = 19.2;
    curveState.player.y = 0.0;
    curveState.player.yaw = 0.0; // straight East into curved rail
    curveState.player.v = 7.5;

    for (let i = 0; i < 180; i++) {
      stepKartPhysics(
        curveState.player,
        { throttle: 1.0, steer: 0.0 },
        GOVERNOR_STOPS[1]!,
        FIXED_DT
      );
      const sdf = queryTrackSDF(curveState.player.x, curveState.player.y);
      expect(Math.abs(sdf.offset)).toBeLessThanOrEqual(maxAllowedOffset);
    }
    expect(curveState.player.y).toBeGreaterThan(3.5);
  });
});

describe("Speed governor stops and camera cycling", () => {
  test("4 governor stops cap physics top speed immediately (25/45/70/100%)", () => {
    const state = createInitialSimState();
    expect(getGovernor(state).percent).toBe(45);

    const expectedCaps = [4.5, 7.5, 11.5, 15.5];
    for (let idx = 0; idx < 4; idx++) {
      // Reset onto the start of the south straight so full acceleration stays clear of the east curve
      state.player.x = -10.0;
      state.player.y = -9.0;
      state.player.yaw = 0.0;
      state.player.v = 0.0;
      state.player.bounceVx = 0.0;
      state.player.bounceVy = 0.0;
      setGovernorIndex(state, idx);
      for (let t = 0; t < 75; t++) {
        stepKartPhysics(
          state.player,
          { throttle: 1.0, steer: 0.0 },
          getGovernor(state),
          FIXED_DT
        );
      }
      expect(state.player.v).toBeLessThanOrEqual(expectedCaps[idx]! + 1e-6);
      expect(state.player.v).toBeGreaterThan(expectedCaps[idx]! * 0.92);
    }

    // Dropping from Turbo (100%) to Turtle (25%) immediately enforces cap
    setGovernorIndex(state, 0);
    expect(state.player.v).toBeLessThanOrEqual(4.5 + 1e-6);

    cycleGovernor(state);
    expect(getGovernor(state).percent).toBe(45);
  });

  test("camera mode cycles Fixed Overhead -> Driver's Stand -> Chase Cam", () => {
    const state = createInitialSimState();
    expect(getCameraMode(state)).toBe("overhead");
    expect(cycleCameraMode(state)).toBe("stand");
    expect(cycleCameraMode(state)).toBe("chase");
    expect(cycleCameraMode(state)).toBe("overhead");
  });

  test("AI pace kart loops smoothly inside road bounds without drifting off-track", () => {
    const state = createInitialSimState();
    let maxOffset = 0;
    for (let i = 0; i < 900; i++) {
      stepSimulation(state, { throttle: 0, steer: 0 }, FIXED_DT);
      const sdf = queryTrackSDF(state.ai.x, state.ai.y);
      maxOffset = Math.max(maxOffset, Math.abs(sdf.offset));
    }
    expect(maxOffset).toBeLessThan(TRACK.roadHalfWidth - KART_SPEC.collisionRadius + 0.05);
    expect(state.ai.v).toBeGreaterThan(4.5);
    expect(state.ai.wallBumps).toBe(0);
  });
});
