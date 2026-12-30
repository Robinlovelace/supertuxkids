import {
  clamp,
  conditionAxis,
  DEFAULT_STEER_CONFIG,
  DEFAULT_THROTTLE_CONFIG,
  type AxisConfig,
  type ControlInput,
} from "./sim.ts";

export interface InputActions {
  cycleCamera: boolean;
  cycleGovernor: boolean;
  setGovernorIndex: number | null;
  reset: boolean;
}

export interface InputSnapshot {
  control: ControlInput;
  rawThrottle: number;
  rawSteer: number;
  actions: InputActions;
  sourceLabel: string;
  gamepadName: string | null;
  touchActive: boolean;
}

interface TouchStickState {
  pointerId: number | null;
  value: number;
}

export class InputManager {
  private keys = new Set<string>();
  private queuedActions: InputActions = {
    cycleCamera: false,
    cycleGovernor: false,
    setGovernorIndex: null,
    reset: false,
  };

  private throttleCfg: AxisConfig = { ...DEFAULT_THROTTLE_CONFIG };
  private steerCfg: AxisConfig = { ...DEFAULT_STEER_CONFIG };

  private prevGamepadButtons = new Map<number, boolean[]>();
  private prevAuxGovStop: number | null = null;

  private leftTouch: TouchStickState = { pointerId: null, value: 0 };
  private rightTouch: TouchStickState = { pointerId: null, value: 0 };
  private scriptOverride: ControlInput | null = null;

  private onKeyDownBound: (e: KeyboardEvent) => void;
  private onKeyUpBound: (e: KeyboardEvent) => void;
  private onBlurBound: () => void;

  constructor(
    leftGimbalEl: HTMLElement | null,
    rightGimbalEl: HTMLElement | null
  ) {
    this.onKeyDownBound = (e) => this.handleKeyDown(e);
    this.onKeyUpBound = (e) => this.handleKeyUp(e);
    this.onBlurBound = () => this.keys.clear();

    window.addEventListener("keydown", this.onKeyDownBound);
    window.addEventListener("keyup", this.onKeyUpBound);
    window.addEventListener("blur", this.onBlurBound);

    if (leftGimbalEl) {
      this.bindTouchWell(leftGimbalEl, this.leftTouch, "vertical");
    }
    if (rightGimbalEl) {
      this.bindTouchWell(rightGimbalEl, this.rightTouch, "horizontal");
    }
  }

  public setAxisConfigs(
    throttle?: Partial<AxisConfig>,
    steer?: Partial<AxisConfig>
  ): void {
    if (throttle) Object.assign(this.throttleCfg, throttle);
    if (steer) Object.assign(this.steerCfg, steer);
  }

  public setScriptOverride(input: ControlInput | null): void {
    this.scriptOverride = input;
  }

  public triggerCycleCamera(): void {
    this.queuedActions.cycleCamera = true;
  }

  public triggerCycleGovernor(): void {
    this.queuedActions.cycleGovernor = true;
  }

  public triggerReset(): void {
    this.queuedActions.reset = true;
  }

  private handleKeyDown(e: KeyboardEvent): void {
    const code = e.code;
    if (
      code === "ArrowUp" ||
      code === "ArrowDown" ||
      code === "ArrowLeft" ||
      code === "ArrowRight" ||
      code === "Space"
    ) {
      e.preventDefault();
    }

    if (!e.repeat) {
      if (code === "KeyC") this.queuedActions.cycleCamera = true;
      else if (code === "KeyG") this.queuedActions.cycleGovernor = true;
      else if (code === "KeyR") this.queuedActions.reset = true;
      else if (code === "Digit1") this.queuedActions.setGovernorIndex = 0;
      else if (code === "Digit2") this.queuedActions.setGovernorIndex = 1;
      else if (code === "Digit3") this.queuedActions.setGovernorIndex = 2;
      else if (code === "Digit4") this.queuedActions.setGovernorIndex = 3;
    }

    this.keys.add(code);
  }

  private handleKeyUp(e: KeyboardEvent): void {
    this.keys.delete(e.code);
  }

  private bindTouchWell(
    el: HTMLElement,
    state: TouchStickState,
    axis: "vertical" | "horizontal"
  ): void {
    const updateFromEvent = (e: PointerEvent): void => {
      const rect = el.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return;
      if (axis === "vertical") {
        const ny = ((rect.top + rect.height * 0.5 - e.clientY) / (rect.height * 0.42));
        state.value = clamp(ny, -1, 1);
      } else {
        const nx = ((e.clientX - (rect.left + rect.width * 0.5)) / (rect.width * 0.42));
        state.value = clamp(nx, -1, 1);
      }
    };

    el.addEventListener("pointerdown", (e) => {
      if (state.pointerId !== null) return;
      e.preventDefault();
      state.pointerId = e.pointerId;
      try {
        el.setPointerCapture(e.pointerId);
      } catch {
        // Synthetic pointer events may not support capture
      }
      updateFromEvent(e);
    });

    el.addEventListener("pointermove", (e) => {
      if (state.pointerId !== e.pointerId) return;
      e.preventDefault();
      updateFromEvent(e);
    });

    const release = (e: PointerEvent): void => {
      if (state.pointerId !== e.pointerId) return;
      state.pointerId = null;
      state.value = 0;
    };

    el.addEventListener("pointerup", release);
    el.addEventListener("pointercancel", release);
  }

  private pollGamepad(): {
    active: boolean;
    name: string | null;
    rawThrottle: number;
    rawSteer: number;
    isT12: boolean;
  } {
    if (typeof navigator === "undefined" || !navigator.getGamepads) {
      return {
        active: false,
        name: null,
        rawThrottle: 0,
        rawSteer: 0,
        isT12: false,
      };
    }

    const pads = navigator.getGamepads();
    let pad: Gamepad | null = null;
    for (let i = 0; i < pads.length; i++) {
      const candidate = pads[i];
      if (candidate && candidate.connected) {
        pad = candidate;
        break;
      }
    }

    if (!pad) {
      this.prevAuxGovStop = null;
      return {
        active: false,
        name: null,
        rawThrottle: 0,
        rawSteer: 0,
        isT12: false,
      };
    }

    const idLower = (pad.id || "").toLowerCase();
    const isT12 =
      idLower.includes("t12") ||
      idLower.includes("radiomaster") ||
      idLower.includes("jumper") ||
      idLower.includes("edgetx") ||
      idLower.includes("opentx") ||
      idLower.includes("frsky") ||
      idLower.includes("stm32");

    // Standard twin-stick mapping (Mode 2 RC car default):
    // Left stick Y (axes[1], inverted up = +1) for throttle;
    // Right stick X (axes[2] or axes[0] fallback on 2-axis HID) for steering.
    // On EdgeTX/OpenTX AETR radios, Ch3 throttle is commonly axes[2] and Ch1 aileron is axes[0],
    // while Mode 2 twin-stick gamepad uses axes[1] (left Y) and axes[2] (right X).
    let rawThrottle = 0;
    let rawSteer = 0;

    if (isT12 && pad.axes.length >= 4 && pad.mapping !== "standard") {
      // Raw OpenTX/EdgeTX AETR USB-HID joystick default:
      // axes[0] = Ch1 right stick X (steer), axes[2] = Ch3 left stick Y (throttle)
      rawSteer = pad.axes[0] ?? 0;
      rawThrottle = pad.axes[2] ?? 0;
    } else {
      // Standard Gamepad / Twin-Stick Mode 2:
      // Left stick vertical (-axes[1]) = throttle, Right stick horizontal (axes[2]) = steer
      const leftY = -(pad.axes[1] ?? 0);
      const rightX = pad.axes.length >= 3 ? (pad.axes[2] ?? 0) : (pad.axes[0] ?? 0);
      const leftX = pad.axes[0] ?? 0;
      // Optional RT/LT triggers (buttons 7 / 6) on Xbox/PS pads
      const rt = pad.buttons[7]?.value ?? 0;
      const lt = pad.buttons[6]?.value ?? 0;
      const triggerThr = rt - lt;

      rawThrottle =
        Math.abs(leftY) >= Math.abs(triggerThr) ? leftY : triggerThr;
      rawSteer = Math.abs(rightX) >= Math.abs(leftX) ? rightX : leftX;
    }

    // T12 Aux 3-position switch (axes[4] = Ch5) maps directly to speed governor stops (25/45/70%)
    if (pad.axes.length >= 5) {
      const aux = pad.axes[4] ?? 0;
      const stop = aux < -0.4 ? 0 : aux > 0.4 ? 2 : 1;
      if (this.prevAuxGovStop !== null && stop !== this.prevAuxGovStop) {
        this.queuedActions.setGovernorIndex = stop;
      }
      this.prevAuxGovStop = stop;
    }

    // Edge-triggered gamepad buttons
    const prev = this.prevGamepadButtons.get(pad.index) ?? [];
    const curr = pad.buttons.map((b) => Boolean(b && b.pressed));
    const justPressed = (idx: number): boolean =>
      Boolean(curr[idx]) && !Boolean(prev[idx]);

    if (justPressed(3)) this.queuedActions.cycleCamera = true; // Y / Triangle
    if (justPressed(5)) this.queuedActions.cycleGovernor = true; // RB
    if (justPressed(4)) {
      // LB steps down (cycle cleanly)
      this.queuedActions.cycleGovernor = true;
    }
    if (justPressed(9) || justPressed(1)) this.queuedActions.reset = true; // Start / B

    this.prevGamepadButtons.set(pad.index, curr);

    return {
      active: true,
      name: pad.id || "USB Gamepad",
      rawThrottle,
      rawSteer,
      isT12,
    };
  }

  public poll(): InputSnapshot {
    const actions: InputActions = { ...this.queuedActions };
    this.queuedActions.cycleCamera = false;
    this.queuedActions.cycleGovernor = false;
    this.queuedActions.setGovernorIndex = null;
    this.queuedActions.reset = false;

    // 1. Keyboard digital input
    const kbFwd =
      this.keys.has("KeyW") || this.keys.has("ArrowUp") ? 1 : 0;
    const kbRev =
      this.keys.has("KeyS") || this.keys.has("ArrowDown") ? 1 : 0;
    const kbLeft =
      this.keys.has("KeyA") || this.keys.has("ArrowLeft") ? 1 : 0;
    const kbRight =
      this.keys.has("KeyD") || this.keys.has("ArrowRight") ? 1 : 0;
    const kbThrottle = kbFwd - kbRev;
    const kbSteer = kbRight - kbLeft;
    const kbActive = kbThrottle !== 0 || kbSteer !== 0;

    // 2. Touch twin-stick input
    const touchActive =
      this.leftTouch.pointerId !== null || this.rightTouch.pointerId !== null;

    // 3. Web Gamepad / T12 USB-HID input
    const gp = this.pollGamepad();
    const gpThrCond = gp.active
      ? conditionAxis(gp.rawThrottle, this.throttleCfg)
      : 0;
    const gpStrCond = gp.active
      ? conditionAxis(gp.rawSteer, this.steerCfg)
      : 0;
    const gpDeflected =
      Math.abs(gpThrCond) > 0.001 || Math.abs(gpStrCond) > 0.001;

    // Priority: script override > touch > deflected gamepad > keyboard
    let rawThrottle = 0;
    let rawSteer = 0;
    let throttle = 0;
    let steer = 0;
    let sourceLabel = gp.active
      ? gp.isT12
        ? `T12 HID: ${gp.name!.slice(0, 22)}`
        : `Gamepad: ${gp.name!.slice(0, 22)}`
      : "Keyboard";

    if (this.scriptOverride) {
      rawThrottle = this.scriptOverride.throttle;
      rawSteer = this.scriptOverride.steer;
      throttle = clamp(rawThrottle, -1, 1);
      steer = clamp(rawSteer, -1, 1);
      sourceLabel = "Scripted Drive";
    } else if (touchActive) {
      rawThrottle = this.leftTouch.value;
      rawSteer = this.rightTouch.value;
      throttle = conditionAxis(rawThrottle, this.throttleCfg);
      steer = conditionAxis(rawSteer, this.steerCfg);
      sourceLabel = "Touch Twin-Stick";
    } else if (gp.active && (gpDeflected || !kbActive)) {
      rawThrottle = gp.rawThrottle;
      rawSteer = gp.rawSteer;
      throttle = gpThrCond;
      steer = gpStrCond;
    } else {
      rawThrottle = kbThrottle;
      rawSteer = kbSteer;
      throttle = kbThrottle;
      steer = kbSteer;
    }

    return {
      control: { throttle, steer },
      rawThrottle,
      rawSteer,
      actions,
      sourceLabel,
      gamepadName: gp.name,
      touchActive,
    };
  }

  public dispose(): void {
    window.removeEventListener("keydown", this.onKeyDownBound);
    window.removeEventListener("keyup", this.onKeyUpBound);
    window.removeEventListener("blur", this.onBlurBound);
  }
}
