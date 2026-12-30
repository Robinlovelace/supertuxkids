import {
  CAMERA_MODES,
  getGovernor,
  type SimState,
} from "./sim.ts";

export interface HudPerf {
  fps: number;
  frameMs: number;
  rendererLabel: string;
}

export class TrainerHud {
  private speedEl: HTMLElement;
  private lapEl: HTMLElement;
  private cpEl: HTMLElement;
  private timerEl: HTMLElement;
  private orientEl: HTMLElement;
  private govEl: HTMLElement;
  private govDotsEl: HTMLElement;
  private camEl: HTMLElement;
  private fpsEl: HTMLElement;
  private rendererLabelEl: HTMLElement;
  private inputSrcEl: HTMLElement;
  private thrValEl: HTMLElement;
  private strValEl: HTMLElement;

  private leftCtx: CanvasRenderingContext2D;
  private rightCtx: CanvasRenderingContext2D;
  private leftCanvas: HTMLCanvasElement;
  private rightCanvas: HTMLCanvasElement;

  public readonly govButton: HTMLElement;
  public readonly camButton: HTMLElement;
  public readonly leftGimbalCanvas: HTMLCanvasElement;
  public readonly rightGimbalCanvas: HTMLCanvasElement;

  constructor() {
    this.speedEl = this.mustGet("hud-speed");
    this.lapEl = this.mustGet("hud-lap");
    this.cpEl = this.mustGet("hud-cp");
    this.timerEl = this.mustGet("hud-timer");
    this.orientEl = this.mustGet("orientation-badge");
    this.govEl = this.mustGet("hud-gov");
    this.govDotsEl = this.mustGet("hud-gov-dots");
    this.camEl = this.mustGet("hud-cam");
    this.fpsEl = this.mustGet("hud-fps");
    this.rendererLabelEl = this.mustGet("hud-renderer-label");
    this.inputSrcEl = this.mustGet("hud-input-src");
    this.thrValEl = this.mustGet("hud-thr-val");
    this.strValEl = this.mustGet("hud-str-val");

    this.govButton = this.mustGet("btn-governor");
    this.camButton = this.mustGet("btn-camera");

    this.leftCanvas = this.mustGet("gimbal-left") as HTMLCanvasElement;
    this.rightCanvas = this.mustGet("gimbal-right") as HTMLCanvasElement;
    this.leftGimbalCanvas = this.leftCanvas;
    this.rightGimbalCanvas = this.rightCanvas;

    const lCtx = this.leftCanvas.getContext("2d");
    const rCtx = this.rightCanvas.getContext("2d");
    if (!lCtx || !rCtx) {
      throw new Error("Could not acquire 2D canvas context for gimbal HUD");
    }
    this.leftCtx = lCtx;
    this.rightCtx = rCtx;
  }

  private mustGet(id: string): HTMLElement {
    const el = document.getElementById(id);
    if (!el) throw new Error(`Missing HUD element #${id}`);
    return el;
  }

  private formatLapTime(seconds: number): string {
    const mins = Math.floor(seconds / 60);
    const secs = Math.floor(seconds % 60);
    const tenths = Math.floor((seconds * 10) % 10);
    const mm = String(mins).padStart(2, "0");
    const ss = String(secs).padStart(2, "0");
    return `${mm}:${ss}.${tenths}`;
  }

  public update(
    state: SimState,
    rawThrottle: number,
    rawSteer: number,
    sourceLabel: string,
    perf: HudPerf
  ): void {
    const speedAbs = Math.abs(state.player.v);
    const speedSign = state.player.v < -0.15 ? "-" : "";
    this.speedEl.textContent = `${speedSign}${speedAbs.toFixed(1)} u/s`;

    this.lapEl.textContent = String(state.laps.lap);
    this.cpEl.textContent = `CP ${state.laps.checkpointsPassed}/4`;
    this.timerEl.textContent = this.formatLapTime(state.laps.lapTimer);

    // Orientation badge
    if (state.orientation === "TOWARD") {
      this.orientEl.textContent = "TOWARD - FLIP!";
      this.orientEl.className = "toward";
    } else if (state.orientation === "AWAY") {
      this.orientEl.textContent = "AWAY";
      this.orientEl.className = "away";
    } else {
      this.orientEl.textContent = "SIDEWAYS";
      this.orientEl.className = "sideways";
    }

    // Governor readout + 4 indicator dots
    const gov = getGovernor(state);
    this.govEl.textContent = `${gov.percent}% ${gov.shortName}`;
    const dots = this.govDotsEl.children;
    for (let i = 0; i < dots.length; i++) {
      dots[i]?.classList.toggle("active", i <= state.governorIndex);
    }

    // Camera mode
    const cam = CAMERA_MODES[state.cameraModeIndex] ?? CAMERA_MODES[0]!;
    this.camEl.textContent = cam.label;

    // Performance & renderer
    this.rendererLabelEl.textContent = perf.rendererLabel;
    this.fpsEl.textContent = `${Math.round(perf.fps)} FPS | ${perf.frameMs.toFixed(1)} ms`;
    this.inputSrcEl.textContent = sourceLabel;

    // Numeric stick % readouts
    const thrPct = Math.round(state.lastInput.throttle * 100);
    const strPct = Math.round(state.lastInput.steer * 100);
    this.thrValEl.textContent = `${thrPct > 0 ? "+" : ""}${thrPct}%`;
    this.strValEl.textContent =
      strPct < 0 ? `L ${Math.abs(strPct)}%` : strPct > 0 ? `R ${strPct}%` : "0%";

    this.drawThrottleGimbal(state.lastInput.throttle, rawThrottle);
    this.drawSteerGimbal(state.lastInput.steer, rawSteer);
  }

  private drawThrottleGimbal(throttle: number, rawThrottle: number): void {
    const ctx = this.leftCtx;
    const w = this.leftCanvas.width;
    const h = this.leftCanvas.height;
    const cx = w * 0.5;
    const cy = h * 0.5;
    const pad = 26;
    const trackH = h - pad * 2;
    const trackW = 46;

    ctx.clearRect(0, 0, w, h);

    // Gimbal well plate
    ctx.fillStyle = "rgba(15, 23, 42, 0.92)";
    ctx.beginPath();
    ctx.roundRect(4, 4, w - 8, h - 8, 18);
    ctx.fill();
    ctx.strokeStyle = "rgba(148, 163, 184, 0.35)";
    ctx.lineWidth = 3;
    ctx.stroke();

    // Subtle concentric gimbal ring
    ctx.strokeStyle = "rgba(148, 163, 184, 0.16)";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.arc(cx, cy, w * 0.36, 0, Math.PI * 2);
    ctx.stroke();

    // Green forward upper zone + amber brake/reverse lower zone
    ctx.fillStyle = "rgba(34, 197, 94, 0.24)";
    ctx.beginPath();
    ctx.roundRect(cx - trackW * 0.5, pad, trackW, trackH * 0.5, [12, 12, 0, 0]);
    ctx.fill();

    ctx.fillStyle = "rgba(245, 158, 11, 0.24)";
    ctx.beginPath();
    ctx.roundRect(cx - trackW * 0.5, cy, trackW, trackH * 0.5, [0, 0, 12, 12]);
    ctx.fill();

    // Active throttle fill bar
    const maxTravel = trackH * 0.5 - 14;
    if (Math.abs(throttle) > 0.01) {
      const barH = Math.abs(throttle) * maxTravel;
      ctx.fillStyle =
        throttle > 0 ? "rgba(34, 197, 94, 0.72)" : "rgba(245, 158, 11, 0.76)";
      if (throttle > 0) {
        ctx.fillRect(cx - 14, cy - barH, 28, barH);
      } else {
        ctx.fillRect(cx - 14, cy, 28, barH);
      }
    }

    // Crosshairs & neutral bar
    ctx.strokeStyle = "rgba(226, 232, 240, 0.45)";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(pad, cy);
    ctx.lineTo(w - pad, cy);
    ctx.stroke();

    // Zone labels
    ctx.fillStyle = "#86efac";
    ctx.font = "bold 18px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.fillText("FWD", cx, pad + 20);
    ctx.fillStyle = "#fde68a";
    ctx.fillText("BRK/REV", cx, h - pad - 8);

    // Raw ghost ring if raw differs from conditioned (deadzone/expo feedback)
    if (Math.abs(rawThrottle - throttle) > 0.03) {
      const rawY = cy - rawThrottle * maxTravel;
      ctx.strokeStyle = "rgba(250, 204, 21, 0.75)";
      ctx.lineWidth = 3;
      ctx.beginPath();
      ctx.arc(cx, rawY, 17, 0, Math.PI * 2);
      ctx.stroke();
    }

    // Active stick dot
    const dotY = cy - throttle * maxTravel;
    ctx.save();
    ctx.shadowColor = throttle >= 0 ? "#4ade80" : "#fbbf24";
    ctx.shadowBlur = 16;
    ctx.fillStyle = "#ffffff";
    ctx.beginPath();
    ctx.arc(cx, dotY, 16, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = throttle >= 0 ? "#22c55e" : "#f59e0b";
    ctx.lineWidth = 5;
    ctx.stroke();
    ctx.restore();
  }

  private drawSteerGimbal(steer: number, rawSteer: number): void {
    const ctx = this.rightCtx;
    const w = this.rightCanvas.width;
    const h = this.rightCanvas.height;
    const cx = w * 0.5;
    const cy = h * 0.5;
    const pad = 26;
    const trackW = w - pad * 2;
    const trackH = 52;

    ctx.clearRect(0, 0, w, h);

    // Gimbal well plate
    ctx.fillStyle = "rgba(15, 23, 42, 0.92)";
    ctx.beginPath();
    ctx.roundRect(4, 4, w - 8, h - 8, 18);
    ctx.fill();
    ctx.strokeStyle = "rgba(148, 163, 184, 0.35)";
    ctx.lineWidth = 3;
    ctx.stroke();

    // Subtle concentric gimbal ring
    ctx.strokeStyle = "rgba(148, 163, 184, 0.16)";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.arc(cx, cy, w * 0.36, 0, Math.PI * 2);
    ctx.stroke();

    // Blue left (car-left) and Orange right (car-right) horizontal slot halves
    ctx.fillStyle = "rgba(56, 189, 248, 0.32)";
    ctx.beginPath();
    ctx.roundRect(pad, cy - trackH * 0.5, trackW * 0.5, trackH, [12, 0, 0, 12]);
    ctx.fill();

    ctx.fillStyle = "rgba(251, 146, 60, 0.34)";
    ctx.beginPath();
    ctx.roundRect(cx, cy - trackH * 0.5, trackW * 0.5, trackH, [0, 12, 12, 0]);
    ctx.fill();

    // Active deflection fill
    const maxTravel = trackW * 0.5 - 14;
    if (Math.abs(steer) > 0.01) {
      const barW = Math.abs(steer) * maxTravel;
      ctx.fillStyle =
        steer < 0 ? "rgba(56, 189, 248, 0.8)" : "rgba(251, 146, 60, 0.84)";
      if (steer < 0) {
        ctx.fillRect(cx - barW, cy - 14, barW, 28);
      } else {
        ctx.fillRect(cx, cy - 14, barW, 28);
      }
    }

    // Centre notch
    ctx.strokeStyle = "rgba(226, 232, 240, 0.5)";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(cx, pad);
    ctx.lineTo(cx, h - pad);
    ctx.stroke();

    // Blue L / Orange R labels matching car ground arrows
    ctx.font = "900 22px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.fillStyle = "#38bdf8";
    ctx.fillText("L", pad + 24, cy - trackH * 0.5 - 14);
    ctx.fillStyle = "#fb923c";
    ctx.fillText("R", w - pad - 24, cy - trackH * 0.5 - 14);

    ctx.font = "bold 14px system-ui, sans-serif";
    ctx.fillStyle = "#7dd3fc";
    ctx.fillText("CAR LEFT", pad + 44, h - 22);
    ctx.fillStyle = "#fdba74";
    ctx.fillText("CAR RIGHT", w - pad - 44, h - 22);

    // Raw ghost ring if expo/deadzone shifts dot
    if (Math.abs(rawSteer - steer) > 0.03) {
      const rawX = cx + rawSteer * maxTravel;
      ctx.strokeStyle = "rgba(250, 204, 21, 0.75)";
      ctx.lineWidth = 3;
      ctx.beginPath();
      ctx.arc(rawX, cy, 17, 0, Math.PI * 2);
      ctx.stroke();
    }

    // Active stick dot
    const dotX = cx + steer * maxTravel;
    const accent = steer < -0.02 ? "#38bdf8" : steer > 0.02 ? "#fb923c" : "#e2e8f0";
    ctx.save();
    ctx.shadowColor = accent;
    ctx.shadowBlur = 16;
    ctx.fillStyle = "#ffffff";
    ctx.beginPath();
    ctx.arc(dotX, cy, 16, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = accent;
    ctx.lineWidth = 5;
    ctx.stroke();
    ctx.restore();
  }
}
