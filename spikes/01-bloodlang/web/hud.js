// Crisp zero-dependency Canvas2D RC Trainer HUD & Dual-Stick T12 Gimbal Visualiser.

const GOV_META = [
  { name: "TURTLE", pct: 25, color: "#22c55e" },
  { name: "CRUISER", pct: 45, color: "#38bdf8" },
  { name: "CLUB", pct: 70, color: "#f59e0b" },
  { name: "TURBO", pct: 100, color: "#f43f5e" },
];

const CAM_NAMES = ["FIXED OVERHEAD", "DRIVER'S STAND", "CHASE CAM"];
const INPUT_NAMES = ["KB", "T12 HID", "TOUCH"];

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function formatTime(sec) {
  if (!Number.isFinite(sec) || sec <= 0) return "--:--.-";
  const mins = Math.floor(sec / 60);
  const rem = sec - mins * 60;
  const whole = Math.floor(rem);
  const tenths = Math.floor((rem - whole) * 10);
  return `${String(mins).padStart(2, "0")}:${String(whole).padStart(2, "0")}.${tenths}`;
}

export class HudOverlay {
  constructor(canvas) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    // Logical design space is 1280x720; scales cleanly to any canvas size
    this.W = 1280;
    this.H = 720;
    // Interactive touch/click hitboxes in 1280x720 logical coordinates
    this.throttleBox = { x: 20, y: 536, w: 162, h: 164 };
    this.steerBox = { x: 1098, y: 536, w: 162, h: 164 };
    this.govPill = { x: 1060, y: 22, w: 192, h: 28 };
    this.camPill = { x: 904, y: 58, w: 152, h: 24 };
  }

  render(snap, perf, gamepadLabel) {
    const ctx = this.ctx;
    const cw = this.canvas.width;
    const ch = this.canvas.height;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, cw, ch);
    ctx.scale(cw / this.W, ch / this.H);

    const speed = Math.abs(snap[3]);
    const cmdThrottle = snap[18];
    const cmdSteer = snap[19];
    const rawThrottle = snap[20];
    const rawSteer = snap[21];
    const orientCode = Math.round(snap[22]);
    const govIdx = Math.max(0, Math.min(3, Math.round(snap[24])));
    const camIdx = Math.max(0, Math.min(2, Math.round(snap[27])));
    const laps = Math.round(snap[35]);
    const cpCount = Math.round(snap[36]);
    const lapTimer = snap[37];
    const bestLap = snap[39];
    const trackMode = Math.round(snap[41]);
    const inputSource = Math.max(0, Math.min(2, Math.round(snap[43])));
    const cpMask = Math.round(snap[46]);

    // 1. TOP-LEFT CARD: Race / Lap / Checkpoint Progress
    this._drawPanel(ctx, 16, 14, 336, 80, 14);
    ctx.fillStyle = "#f8fafc";
    ctx.font = "800 13px system-ui, sans-serif";
    ctx.textAlign = "left";
    ctx.fillText("SUPERKIDSKARTS", 30, 35);

    // Track mode tag
    roundRect(ctx, 158, 21, 56, 19, 6);
    ctx.fillStyle = trackMode === 0 ? "rgba(56, 189, 248, 0.24)" : "rgba(168, 85, 247, 0.28)";
    ctx.fill();
    ctx.fillStyle = trackMode === 0 ? "#7dd3fc" : "#d8b4fe";
    ctx.font = "700 11px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.fillText(trackMode === 0 ? "OVAL" : "FIG-8", 186, 34);

    // Lap counter + CP x/4
    ctx.textAlign = "left";
    ctx.fillStyle = "#ffffff";
    ctx.font = "800 20px system-ui, sans-serif";
    ctx.fillText(`LAP ${laps + 1}`, 30, 62);

    ctx.fillStyle = "#cbd5e1";
    ctx.font = "700 14px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(`CP ${cpCount}/4`, 112, 60);

    // 4 checkpoint pips (CP1..CP3 + Finish)
    for (let i = 0; i < 4; i++) {
      const lit = i < 3 ? (cpMask & (1 << i)) !== 0 : false;
      ctx.beginPath();
      ctx.arc(192 + i * 18, 55, 5.5, 0, Math.PI * 2);
      ctx.fillStyle = lit ? "#22c55e" : "rgba(148, 163, 184, 0.35)";
      ctx.fill();
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = lit ? "#86efac" : "rgba(148, 163, 184, 0.55)";
      ctx.stroke();
    }

    // Lap timer & best lap
    ctx.fillStyle = "#94a3b8";
    ctx.font = "600 12px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(`TIME ${formatTime(lapTimer)}   BEST ${formatTime(bestLap)}`, 30, 82);

    // 2. TOP-CENTER ORIENTATION BADGE
    this._drawOrientationBadge(ctx, orientCode, snap[23]);

    // 3. TOP-RIGHT CARD: Speed, Governor, Camera, Input, FPS
    this._drawPanel(ctx, 892, 14, 372, 80, 14);
    ctx.textAlign = "left";
    ctx.fillStyle = "#ffffff";
    ctx.font = "800 24px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(`${speed.toFixed(1)}`, 908, 46);
    ctx.fillStyle = "#94a3b8";
    ctx.font = "700 12px system-ui, sans-serif";
    ctx.fillText("u/s", 978, 46);

    // Governor badge
    const gov = GOV_META[govIdx];
    const gp = this.govPill;
    roundRect(ctx, gp.x, gp.y, gp.w, gp.h, 8);
    ctx.fillStyle = `${gov.color}28`;
    ctx.fill();
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = gov.color;
    ctx.stroke();
    ctx.fillStyle = "#f8fafc";
    ctx.font = "800 12px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.fillText(`[${govIdx + 1}] ${gov.pct}% ${gov.name}`, gp.x + gp.w * 0.5, gp.y + 18);

    // Camera pill
    const cp = this.camPill;
    roundRect(ctx, cp.x, cp.y, cp.w, cp.h, 6);
    ctx.fillStyle = "rgba(148, 163, 184, 0.16)";
    ctx.fill();
    ctx.fillStyle = "#e2e8f0";
    ctx.font = "700 11px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.fillText(`[C] ${CAM_NAMES[camIdx]}`, cp.x + cp.w * 0.5, cp.y + 16);

    // Input source + FPS/ms
    ctx.textAlign = "right";
    const inTag = gamepadLabel ? "T12 HID" : INPUT_NAMES[inputSource];
    ctx.fillStyle = inputSource === 1 ? "#34d399" : "#94a3b8";
    ctx.font = "700 11px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(`${inTag}  ${Math.round(perf.fps)} FPS ${perf.avgMs.toFixed(1)}ms`, 1252, 74);

    // 4. BOTTOM-LEFT: T12 Throttle Gimbal Visualiser
    this._drawThrottleGimbal(ctx, this.throttleBox, cmdThrottle, rawThrottle);

    // 5. BOTTOM-RIGHT: T12 Blue/Orange Steering Gimbal Visualiser
    this._drawSteerGimbal(ctx, this.steerBox, cmdSteer, rawSteer);

    // 6. BOTTOM-CENTER: Clean Controls Strip
    this._drawPanel(ctx, 320, 676, 640, 28, 10);
    ctx.textAlign = "center";
    ctx.fillStyle = "#cbd5e1";
    ctx.font = "600 12px system-ui, sans-serif";
    ctx.fillText(
      "WASD / Arrows: Drive   |   1-4 / G: Speed Cap   |   C: Camera   |   F: Track   |   R: Reset   |   Blood WASM",
      640,
      694
    );
  }

  _drawPanel(ctx, x, y, w, h, r) {
    roundRect(ctx, x, y, w, h, r);
    ctx.fillStyle = "rgba(15, 23, 42, 0.78)";
    ctx.fill();
    ctx.lineWidth = 1.25;
    ctx.strokeStyle = "rgba(148, 163, 184, 0.28)";
    ctx.stroke();
  }

  _drawOrientationBadge(ctx, code, dot) {
    const isFlip = code === 2;
    const isAway = code === 1;
    const w = isFlip ? 372 : 268;
    const h = 48;
    const x = (this.W - w) * 0.5;
    const y = 14;

    roundRect(ctx, x, y, w, h, 14);
    if (isFlip) {
      ctx.fillStyle = "rgba(220, 38, 38, 0.90)";
      ctx.strokeStyle = "#fde047";
    } else if (isAway) {
      ctx.fillStyle = "rgba(15, 118, 110, 0.86)";
      ctx.strokeStyle = "#5eead4";
    } else {
      ctx.fillStyle = "rgba(30, 41, 59, 0.86)";
      ctx.strokeStyle = "#38bdf8";
    }
    ctx.fill();
    ctx.lineWidth = isFlip ? 2.5 : 1.5;
    ctx.stroke();

    ctx.textAlign = "center";
    ctx.fillStyle = "#ffffff";
    ctx.font = "800 16px system-ui, sans-serif";
    const title = isFlip
      ? "TOWARD - FLIP!"
      : isAway
      ? "AWAY"
      : "SIDEWAYS";
    ctx.fillText(title, this.W * 0.5, y + 23);

    ctx.fillStyle = isFlip ? "#fef08a" : "#cbd5e1";
    ctx.font = "700 11px system-ui, sans-serif";
    const sub = isFlip
      ? "STEER TOWARD CAR BLUE / ORANGE ARCS"
      : isAway
      ? `NORMAL CAR-RELATIVE STEER  (dot ${dot.toFixed(2)})`
      : `WATCH HEADLIGHTS  (dot ${dot.toFixed(2)})`;
    ctx.fillText(sub, this.W * 0.5, y + 39);
  }

  _drawThrottleGimbal(ctx, box, cmd, raw) {
    this._drawPanel(ctx, box.x, box.y, box.w, box.h, 16);
    const cx = box.x + box.w * 0.5;
    const cy = box.y + box.h * 0.5 + 8;
    const r = 46;

    ctx.textAlign = "center";
    ctx.fillStyle = "#e2e8f0";
    ctx.font = "800 11px system-ui, sans-serif";
    ctx.fillText("THROTTLE (L STICK)", cx, box.y + 18);

    // Circular gimbal well
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.fillStyle = "rgba(30, 41, 59, 0.92)";
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = "rgba(148, 163, 184, 0.42)";
    ctx.stroke();

    // Green forward upper half, amber brake/reverse lower half
    ctx.save();
    ctx.beginPath();
    ctx.arc(cx, cy, r - 3, 0, Math.PI * 2);
    ctx.clip();
    ctx.fillStyle = "rgba(34, 197, 94, 0.24)";
    ctx.fillRect(cx - r, cy - r, r * 2, r);
    ctx.fillStyle = "rgba(245, 158, 11, 0.24)";
    ctx.fillRect(cx - r, cy, r * 2, r);
    ctx.restore();

    // Neutral bar & centre vertical track
    ctx.strokeStyle = "rgba(226, 232, 240, 0.35)";
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(cx - r + 10, cy);
    ctx.lineTo(cx + r - 10, cy);
    ctx.moveTo(cx, cy - r + 10);
    ctx.lineTo(cx, cy + r - 10);
    ctx.stroke();

    // External FWD / REV labels beside the ring (never covered by puck!)
    ctx.fillStyle = "#86efac";
    ctx.font = "800 10px system-ui, sans-serif";
    ctx.fillText("FWD", cx, cy - r - 6);
    ctx.fillStyle = "#fcd34d";
    ctx.fillText("REV", cx, cy + r + 13);

    // Ghost raw ring (shows deadzone/expo delta if active)
    const travel = r - 14;
    const rawY = cy - raw * travel;
    ctx.beginPath();
    ctx.arc(cx, rawY, 10, 0, Math.PI * 2);
    ctx.strokeStyle = "rgba(250, 204, 21, 0.50)";
    ctx.lineWidth = 1.5;
    ctx.stroke();

    // Active conditioned throttle puck
    const puckY = cy - cmd * travel;
    ctx.beginPath();
    ctx.arc(cx, puckY, 10, 0, Math.PI * 2);
    ctx.fillStyle = cmd > 0.05 ? "#22c55e" : cmd < -0.05 ? "#f59e0b" : "#38bdf8";
    ctx.fill();
    ctx.lineWidth = 2.5;
    ctx.strokeStyle = "#ffffff";
    ctx.stroke();
  }

  _drawSteerGimbal(ctx, box, cmd, raw) {
    this._drawPanel(ctx, box.x, box.y, box.w, box.h, 16);
    const cx = box.x + box.w * 0.5;
    const cy = box.y + box.h * 0.5 + 8;
    const r = 46;

    ctx.textAlign = "center";
    ctx.fillStyle = "#e2e8f0";
    ctx.font = "800 11px system-ui, sans-serif";
    ctx.fillText("STEER (R STICK)", cx, box.y + 18);

    // Circular gimbal well
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.fillStyle = "rgba(30, 41, 59, 0.92)";
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = "rgba(148, 163, 184, 0.42)";
    ctx.stroke();

    // Blue Left half & Orange Right half matching the car's ground turn arcs!
    ctx.save();
    ctx.beginPath();
    ctx.arc(cx, cy, r - 3, 0, Math.PI * 2);
    ctx.clip();
    ctx.fillStyle = "rgba(37, 150, 255, 0.36)";
    ctx.fillRect(cx - r, cy - r, r, r * 2);
    ctx.fillStyle = "rgba(255, 140, 26, 0.36)";
    ctx.fillRect(cx, cy - r, r, r * 2);
    ctx.restore();

    // Crosshairs & centre notch
    ctx.strokeStyle = "rgba(226, 232, 240, 0.35)";
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(cx - r + 10, cy);
    ctx.lineTo(cx + r - 10, cy);
    ctx.moveTo(cx, cy - r + 10);
    ctx.lineTo(cx, cy + r - 10);
    ctx.stroke();

    // External Blue L and Orange R labels flanking the ring (never covered by puck!)
    ctx.textAlign = "center";
    ctx.fillStyle = "#60a5fa";
    ctx.font = "900 13px system-ui, sans-serif";
    ctx.fillText("L", cx - r - 16, cy + 4);
    ctx.fillStyle = "#fb923c";
    ctx.fillText("R", cx + r + 16, cy + 4);

    // Ghost raw ring
    const travel = r - 14;
    const rawX = cx + raw * travel;
    ctx.beginPath();
    ctx.arc(rawX, cy, 10, 0, Math.PI * 2);
    ctx.strokeStyle = "rgba(250, 204, 21, 0.50)";
    ctx.lineWidth = 1.5;
    ctx.stroke();

    // Active conditioned steer puck
    const puckX = cx + cmd * travel;
    ctx.beginPath();
    ctx.arc(puckX, cy, 10, 0, Math.PI * 2);
    ctx.fillStyle = cmd < -0.05 ? "#2596ff" : cmd > 0.05 ? "#ff8c1a" : "#e2e8f0";
    ctx.fill();
    ctx.lineWidth = 2.5;
    ctx.strokeStyle = "#ffffff";
    ctx.stroke();
  }
}
