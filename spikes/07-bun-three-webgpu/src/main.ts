import { TrainerHud } from "./hud.ts";
import { InputManager } from "./input.ts";
import { BackyardScene } from "./scene.ts";
import {
  CAMERA_MODES,
  createInitialSimState,
  cycleCameraMode,
  cycleGovernor,
  FIXED_DT,
  getCameraMode,
  getGovernor,
  MAX_FRAME_DT,
  resetSimState,
  setGovernorIndex,
  stepSimulation,
  type ControlInput,
  type SimState,
} from "./sim.ts";

interface PerfTracker {
  frameDeltasMs: number[];
  maxSamples: number;
  smoothedFps: number;
  smoothedMs: number;
}

interface DebugBridge {
  getState: () => {
    tick: number;
    simTime: number;
    player: SimState["player"];
    ai: SimState["ai"];
    laps: SimState["laps"];
    orientation: SimState["orientation"];
    governorPercent: number;
    governorName: string;
    cameraMode: string;
    cameraLabel: string;
    lastInput: ControlInput;
    rendererLabel: string;
    backendInfo: string;
  };
  getPerfStats: () => {
    samples: number;
    avgFps: number;
    avgMs: number;
    p99Ms: number;
  };
  resetPerfStats: () => void;
  setScriptInput: (input: ControlInput | null) => void;
  stepDeterministic: (ticks: number, input: ControlInput, shouldRender?: boolean) => void;
  setCameraMode: (index: number) => void;
  setGovernor: (index: number) => void;
  setPaused: (paused: boolean) => void;
  reset: () => void;
  placePlayer: (x: number, y: number, yaw: number, v?: number) => void;
}

declare global {
  interface Window {
    __superkidskarts?: DebugBridge;
  }
}

async function bootstrap(): Promise<void> {
  const viewport = document.getElementById("viewport");
  if (!viewport) throw new Error("Missing #viewport container");

  const params = new URLSearchParams(window.location.search);
  const preferWebGPU = params.get("renderer") === "webgpu";

  const hud = new TrainerHud();
  const input = new InputManager(hud.leftGimbalCanvas, hud.rightGimbalCanvas);
  const scene = await BackyardScene.create(viewport, preferWebGPU);
  const state = createInitialSimState();

  hud.govButton.addEventListener("click", () => input.triggerCycleGovernor());
  hud.camButton.addEventListener("click", () => input.triggerCycleCamera());
  window.addEventListener("resize", () => scene.resize());

  const perf: PerfTracker = {
    frameDeltasMs: [],
    maxSamples: 1200,
    smoothedFps: 60,
    smoothedMs: 16.67,
  };

  let accumulator = 0;
  let lastTimeMs = performance.now();
  let lastSourceLabel = "Keyboard";
  let lastRawThrottle = 0;
  let lastRawSteer = 0;
  let paused = false;

  window.__superkidskarts = {
    getState: () => {
      const gov = getGovernor(state);
      const cam = CAMERA_MODES[state.cameraModeIndex] ?? CAMERA_MODES[0]!;
      return {
        tick: state.tick,
        simTime: state.simTime,
        player: { ...state.player },
        ai: { ...state.ai },
        laps: { ...state.laps },
        orientation: state.orientation,
        governorPercent: gov.percent,
        governorName: gov.name,
        cameraMode: getCameraMode(state),
        cameraLabel: cam.label,
        lastInput: { ...state.lastInput },
        rendererLabel: scene.getRendererLabel(),
        backendInfo: scene.getBackendInfo(),
      };
    },
    getPerfStats: () => {
      const arr = perf.frameDeltasMs;
      if (arr.length === 0) {
        return { samples: 0, avgFps: 0, avgMs: 0, p99Ms: 0 };
      }
      const sum = arr.reduce((a, b) => a + b, 0);
      const avgMs = sum / arr.length;
      const sorted = [...arr].sort((a, b) => a - b);
      const p99Idx = Math.min(
        sorted.length - 1,
        Math.floor(sorted.length * 0.99)
      );
      return {
        samples: arr.length,
        avgFps: avgMs > 0 ? 1000 / avgMs : 0,
        avgMs,
        p99Ms: sorted[p99Idx] ?? avgMs,
      };
    },
    resetPerfStats: () => {
      perf.frameDeltasMs = [];
    },
    setScriptInput: (override) => {
      input.setScriptOverride(override);
    },
    stepDeterministic: (ticks, ctl, shouldRender = true) => {
      for (let i = 0; i < ticks; i++) {
        stepSimulation(state, ctl, FIXED_DT);
      }
      lastRawThrottle = ctl.throttle;
      lastRawSteer = ctl.steer;
      if (shouldRender) {
        scene.render(state, FIXED_DT);
        hud.update(state, lastRawThrottle, lastRawSteer, "Scripted Drive", {
          fps: perf.smoothedFps,
          frameMs: perf.smoothedMs,
          rendererLabel: scene.getRendererLabel(),
        });
      }
    },
    setCameraMode: (index) => {
      state.cameraModeIndex =
        ((index % CAMERA_MODES.length) + CAMERA_MODES.length) %
        CAMERA_MODES.length;
      scene.render(state, FIXED_DT);
    },
    setGovernor: (index) => {
      setGovernorIndex(state, index);
    },
    setPaused: (nextPaused) => {
      paused = nextPaused;
      if (!paused) {
        lastTimeMs = performance.now();
        requestAnimationFrame(frameLoop);
      }
    },
    reset: () => {
      resetSimState(state);
    },
    placePlayer: (x, y, yaw, v = 0) => {
      state.player.x = x;
      state.player.y = y;
      state.player.yaw = yaw;
      state.player.v = v;
      state.player.bounceVx = 0;
      state.player.bounceVy = 0;
    },
  };

  // Initial synchronous render before first rAF tick
  scene.render(state, FIXED_DT);
  hud.update(state, 0, 0, lastSourceLabel, {
    fps: 60,
    frameMs: 16.7,
    rendererLabel: scene.getRendererLabel(),
  });

  const frameLoop = (nowMs: number): void => {
    if (paused) return;
    const rawDeltaMs = Math.max(0.1, nowMs - lastTimeMs);
    lastTimeMs = nowMs;

    perf.frameDeltasMs.push(rawDeltaMs);
    if (perf.frameDeltasMs.length > perf.maxSamples) {
      perf.frameDeltasMs.shift();
    }
    perf.smoothedMs += (rawDeltaMs - perf.smoothedMs) * 0.12;
    perf.smoothedFps = 1000 / Math.max(0.5, perf.smoothedMs);

    const frameDt = Math.min(rawDeltaMs / 1000, MAX_FRAME_DT);
    accumulator += frameDt;

    const snap = input.poll();
    lastSourceLabel = snap.sourceLabel;
    lastRawThrottle = snap.rawThrottle;
    lastRawSteer = snap.rawSteer;

    if (snap.actions.cycleCamera) cycleCameraMode(state);
    if (snap.actions.cycleGovernor) cycleGovernor(state);
    if (snap.actions.setGovernorIndex !== null) {
      setGovernorIndex(state, snap.actions.setGovernorIndex);
    }
    if (snap.actions.reset) resetSimState(state);

    while (accumulator >= FIXED_DT) {
      stepSimulation(state, snap.control, FIXED_DT);
      accumulator -= FIXED_DT;
    }

    scene.render(state, frameDt);
    hud.update(state, lastRawThrottle, lastRawSteer, lastSourceLabel, {
      fps: perf.smoothedFps,
      frameMs: perf.smoothedMs,
      rendererLabel: scene.getRendererLabel(),
    });

    requestAnimationFrame(frameLoop);
  };

  requestAnimationFrame(frameLoop);
}

bootstrap().catch((err) => {
  console.error("SuperKidsKarts bootstrap failed:", err);
});
