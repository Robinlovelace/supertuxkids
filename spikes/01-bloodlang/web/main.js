// Thin zero-dependency HTML5 host driving pure-Blood WASM (`skk.wasm`).
// Wires Keyboard + Web Gamepad API (T12 USB HID) + Multi-Touch Twin-Stick Gimbals -> Blood WASM -> WebGL2 + Canvas2D HUD.

import { Renderer3D } from "./renderer3d.js";
import { HudOverlay } from "./hud.js";

const FIXED_DT = 1.0 / 60.0;
const MAX_FRAME_DT = 0.05;

async function loadBloodWasm(url) {
  const resp = await fetch(url);
  if (!resp.ok) throw new Error(`Failed to fetch ${url}: ${resp.status}`);
  const bytes = await resp.arrayBuffer();
  const { instance } = await WebAssembly.instantiate(bytes, {});
  const e = instance.exports;
  if (typeof e.__wasm_call_ctors === "function") {
    e.__wasm_call_ctors();
  }
  return e;
}

class BloodSimBridge {
  constructor(exports) {
    this.e = exports;
    this.h = exports.skk_new();
    this.snapLen = exports.skk_snapshot_len() >>> 0;
    this.snapBytes = this.snapLen * 4;
    this.snapPtr = exports.blood_alloc(this.snapBytes, 16) >>> 0;
    this.snap = new Float32Array(this.snapLen);
    this.sampleCap = 256;
    this.samplePtr = exports.blood_alloc(this.sampleCap * 4 * 4, 16) >>> 0;
    this._syncSnapshot();
  }

  _syncSnapshot() {
    this.e.skk_snapshot(this.h, this.snapPtr, this.snapLen);
    // Always re-wrap view from e.memory.buffer in case WASM memory grew
    const view = new Float32Array(this.e.memory.buffer, this.snapPtr, this.snapLen);
    this.snap.set(view);
    return this.snap;
  }

  step(kbT, kbS, joyT, joyS, joyActive, touchT, touchS, touchActive) {
    this.e.skk_step(
      this.h,
      kbT, kbS,
      joyT, joyS, joyActive ? 1 : 0,
      touchT, touchS, touchActive ? 1 : 0
    );
    return this._syncSnapshot();
  }

  reset() {
    this.e.skk_reset(this.h);
    return this._syncSnapshot();
  }

  cycleCamera() {
    this.e.skk_cycle_camera(this.h);
    return this._syncSnapshot();
  }

  setCamera(mode) {
    this.e.skk_set_camera(this.h, mode >>> 0);
    return this._syncSnapshot();
  }

  cycleGovernor() {
    this.e.skk_cycle_governor(this.h);
    return this._syncSnapshot();
  }

  setGovernor(level) {
    this.e.skk_set_governor(this.h, level >>> 0);
    return this._syncSnapshot();
  }

  toggleTrack() {
    this.e.skk_toggle_track(this.h);
    return this._syncSnapshot();
  }

  configureAxis(axisId, minV, centerV, maxV, deadzone, expo, invert) {
    this.e.skk_configure_axis(this.h, axisId >>> 0, minV, centerV, maxV, deadzone, expo, invert ? 1 : 0);
  }

  getTrackSamples(trackMode, count) {
    const n = Math.min(count, this.sampleCap);
    const written = this.e.skk_track_samples(trackMode >>> 0, n >>> 0, this.samplePtr, n * 4) >>> 0;
    const view = new Float32Array(this.e.memory.buffer, this.samplePtr, written);
    return new Float32Array(view);
  }
}

// Poll real USB HID Gamepad / RadioMaster T12 via Web Gamepad API,
// with optional `window.__skkVirtualGamepad` test harness override for automated verification.
function pollGamepadInput(prevAux) {
  if (window.__skkVirtualGamepad && window.__skkVirtualGamepad.active) {
    const vg = window.__skkVirtualGamepad;
    return {
      active: true,
      throttle: vg.throttle ?? 0,
      steer: vg.steer ?? 0,
      label: vg.id || "Virtual T12 USB HID",
      auxCycleGov: false,
      auxCycleCam: false,
      auxReset: false,
    };
  }
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  for (const gp of pads) {
    if (!gp || !gp.connected) continue;
    const idLower = (gp.id || "").toLowerCase();
    const isT12 =
      idLower.includes("edgetx") ||
      idLower.includes("opentx") ||
      idLower.includes("radiomaster") ||
      idLower.includes("jumper") ||
      idLower.includes("t12") ||
      idLower.includes("frsky");

    let throttle = 0;
    let steer = 0;
    if (isT12) {
      // EdgeTX / OpenTX AETR Mode 2 Twin-Stick Surface default:
      // Ch3 (axis 2) = Left Stick Vertical Throttle, Ch1 (axis 0) = Right Stick Horizontal Steering
      throttle = gp.axes.length > 2 ? gp.axes[2] : (gp.axes[1] || 0);
      steer = gp.axes.length > 0 ? gp.axes[0] : 0;
    } else {
      // Standard Gamepad (Xbox/PS/Switch): Left Stick Y (inverted up=-1 -> +1) or triggers, Right/Left Stick X
      const ly = gp.axes.length > 1 ? -gp.axes[1] : 0;
      const rx = gp.axes.length > 2 ? gp.axes[2] : 0;
      const lx = gp.axes.length > 0 ? gp.axes[0] : 0;
      throttle = ly;
      steer = Math.abs(rx) > Math.abs(lx) ? rx : lx;
    }

    // Aux switch/button rising edges (Y=camera, RB=governor, Start/Back=reset)
    const btnCam = Boolean(gp.buttons[3] && gp.buttons[3].pressed);
    const btnGov = Boolean(gp.buttons[5] && gp.buttons[5].pressed);
    const btnReset = Boolean(gp.buttons[8] && gp.buttons[8].pressed);
    const auxCycleCam = btnCam && !prevAux.cam;
    const auxCycleGov = btnGov && !prevAux.gov;
    const auxReset = btnReset && !prevAux.reset;
    prevAux.cam = btnCam;
    prevAux.gov = btnGov;
    prevAux.reset = btnReset;

    return {
      active: true,
      throttle,
      steer,
      label: isT12 ? "T12 HID" : "GAMEPAD",
      auxCycleCam,
      auxCycleGov,
      auxReset,
    };
  }
  return { active: false, throttle: 0, steer: 0, label: null, auxCycleCam: false, auxCycleGov: false, auxReset: false };
}

async function boot() {
  const glCanvas = document.getElementById("gl");
  const hudCanvas = document.getElementById("hud");

  const wasmExports = await loadBloodWasm("./skk.wasm");
  const sim = new BloodSimBridge(wasmExports);
  const renderer = new Renderer3D(glCanvas);
  const hud = new HudOverlay(hudCanvas);

  // Sync backing canvas pixel size with viewport (exact 1280x720 at 1x DPR)
  function resize() {
    const rect = glCanvas.getBoundingClientRect();
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = Math.max(640, Math.round(rect.width * dpr));
    const h = Math.max(360, Math.round(rect.height * dpr));
    if (glCanvas.width !== w || glCanvas.height !== h) {
      glCanvas.width = w;
      glCanvas.height = h;
      hudCanvas.width = w;
      hudCanvas.height = h;
    }
  }
  window.addEventListener("resize", resize);
  resize();

  // Keyboard state
  const keys = new Set();
  window.addEventListener("keydown", (ev) => {
    if (["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Space"].includes(ev.code)) {
      ev.preventDefault();
    }
    if (!keys.has(ev.code)) {
      if (ev.code === "KeyC") sim.cycleCamera();
      else if (ev.code === "KeyG") sim.cycleGovernor();
      else if (ev.code === "Digit1") sim.setGovernor(0);
      else if (ev.code === "Digit2") sim.setGovernor(1);
      else if (ev.code === "Digit3") sim.setGovernor(2);
      else if (ev.code === "Digit4") sim.setGovernor(3);
      else if (ev.code === "KeyR") sim.reset();
      else if (ev.code === "KeyF") sim.toggleTrack();
    }
    keys.add(ev.code);
  });
  window.addEventListener("keyup", (ev) => keys.delete(ev.code));
  window.addEventListener("blur", () => keys.clear());

  // Multi-touch twin-stick gimbal pointers + clickable HUD pills
  const touchState = {
    throttleId: null,
    steerId: null,
    throttle: 0,
    steer: 0,
  };

  function toLogical(ev) {
    const rect = hudCanvas.getBoundingClientRect();
    return {
      x: ((ev.clientX - rect.left) / rect.width) * 1280,
      y: ((ev.clientY - rect.top) / rect.height) * 720,
    };
  }

  function inRect(pt, r) {
    return pt.x >= r.x && pt.x <= r.x + r.w && pt.y >= r.y && pt.y <= r.y + r.h;
  }

  function updateTouchFromPt(kind, pt) {
    if (kind === "throttle") {
      const b = hud.throttleBox;
      const cy = b.y + b.h * 0.5 + 8;
      touchState.throttle = Math.max(-1, Math.min(1, (cy - pt.y) / 42));
    } else {
      const b = hud.steerBox;
      const cx = b.x + b.w * 0.5;
      touchState.steer = Math.max(-1, Math.min(1, (pt.x - cx) / 42));
    }
  }

  hudCanvas.addEventListener("pointerdown", (ev) => {
    const pt = toLogical(ev);
    if (inRect(pt, hud.govPill)) {
      sim.cycleGovernor();
      return;
    }
    if (inRect(pt, hud.camPill)) {
      sim.cycleCamera();
      return;
    }
    if (inRect(pt, hud.throttleBox) && touchState.throttleId === null) {
      touchState.throttleId = ev.pointerId;
      hudCanvas.setPointerCapture(ev.pointerId);
      updateTouchFromPt("throttle", pt);
    } else if (inRect(pt, hud.steerBox) && touchState.steerId === null) {
      touchState.steerId = ev.pointerId;
      hudCanvas.setPointerCapture(ev.pointerId);
      updateTouchFromPt("steer", pt);
    }
  });

  hudCanvas.addEventListener("pointermove", (ev) => {
    if (ev.pointerId === touchState.throttleId) {
      updateTouchFromPt("throttle", toLogical(ev));
    } else if (ev.pointerId === touchState.steerId) {
      updateTouchFromPt("steer", toLogical(ev));
    }
  });

  const endPointer = (ev) => {
    if (ev.pointerId === touchState.throttleId) {
      touchState.throttleId = null;
      touchState.throttle = 0;
    }
    if (ev.pointerId === touchState.steerId) {
      touchState.steerId = null;
      touchState.steer = 0;
    }
  };
  hudCanvas.addEventListener("pointerup", endPointer);
  hudCanvas.addEventListener("pointercancel", endPointer);

  // Frame-time metrics ring buffer
  const frameTimes = [];
  const perf = { fps: 60, avgMs: 16.6, p99Ms: 16.6, frames: 0 };
  const prevAux = { cam: false, gov: false, reset: false };
  const getSamples = (mode, count) => sim.getTrackSamples(mode, count);

  let lastTs = performance.now();
  let accum = 0;

  function frame(now) {
    const rawDtMs = now - lastTs;
    lastTs = now;
    if (rawDtMs > 0 && rawDtMs < 1000) {
      frameTimes.push(rawDtMs);
      if (frameTimes.length > 600) frameTimes.shift();
      perf.frames++;
      let sum = 0;
      for (let i = 0; i < frameTimes.length; i++) sum += frameTimes[i];
      perf.avgMs = sum / frameTimes.length;
      perf.fps = perf.avgMs > 0.01 ? 1000 / perf.avgMs : 60;
    }

    const clampedDt = Math.min(Math.max(rawDtMs / 1000, 0), MAX_FRAME_DT);
    accum += clampedDt;

    const kbT =
      (keys.has("KeyW") || keys.has("ArrowUp") ? 1 : 0) -
      (keys.has("KeyS") || keys.has("ArrowDown") ? 1 : 0);
    const kbS =
      (keys.has("KeyD") || keys.has("ArrowRight") ? 1 : 0) -
      (keys.has("KeyA") || keys.has("ArrowLeft") ? 1 : 0);

    const gp = pollGamepadInput(prevAux);
    if (gp.auxCycleCam) sim.cycleCamera();
    if (gp.auxCycleGov) sim.cycleGovernor();
    if (gp.auxReset) sim.reset();

    const touchActive = touchState.throttleId !== null || touchState.steerId !== null;

    let steps = 0;
    while (accum >= FIXED_DT && steps < 4) {
      sim.step(kbT, kbS, gp.throttle, gp.steer, gp.active, touchState.throttle, touchState.steer, touchActive);
      accum -= FIXED_DT;
      steps++;
    }

    renderer.render(sim.snap, getSamples);
    hud.render(sim.snap, perf, gp.label);
    requestAnimationFrame(frame);
  }

  // Expose deterministic inspection/testing hook for automated Playwright benchmark & verification
  window.__skkApp = {
    sim,
    rendererInfo: renderer.rendererInfo,
    getSnapshot: () => Array.from(sim.snap),
    getFrameTimes: () => frameTimes.slice(),
    clearFrameTimes: () => { frameTimes.length = 0; },
    stepFixed: (n, kbT, kbS, joyT = 0, joyS = 0, joyActive = false) => {
      for (let i = 0; i < n; i++) {
        sim.step(kbT, kbS, joyT, joyS, joyActive, 0, 0, false);
      }
      renderer.render(sim.snap, getSamples);
      hud.render(sim.snap, perf, joyActive ? "T12 HID" : null);
      return Array.from(sim.snap);
    },
    renderNow: (gpLabel = null) => {
      renderer.render(sim.snap, getSamples);
      hud.render(sim.snap, perf, gpLabel);
    },
  };

  requestAnimationFrame(frame);
}

boot().catch((err) => {
  console.error(err);
  const el = document.createElement("pre");
  el.style.cssText = "color:#fecaca;background:#450a0a;padding:16px;font:14px monospace;position:fixed;inset:16px;overflow:auto;";
  el.textContent = `Boot failed:\n${err.stack || err}`;
  document.body.appendChild(el);
});
