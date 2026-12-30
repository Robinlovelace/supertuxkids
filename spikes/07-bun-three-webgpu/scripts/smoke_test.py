#!/usr/bin/env python3
"""
Reproducible Playwright verification, virtual T12 Gamepad API test,
10-second steady-state FPS/frame-time benchmark, and 1280x720 screenshot
capture for Spike 7 (07-bun-three-webgpu).
"""

from __future__ import annotations

import functools
import http.server
import json
import math
import os
import pathlib
import socketserver
import subprocess
import sys
import threading
import time
from playwright.sync_api import sync_playwright

SPIKE_DIR = pathlib.Path(__file__).resolve().parent.parent
DIST_DIR = SPIKE_DIR / "dist"
SCREENSHOT_PATH = SPIKE_DIR / "screenshot.png"
RESULTS_PATH = SPIKE_DIR / "smoke_results.json"


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args: object) -> None:
        pass


class ReusableTCPServer(socketserver.TCPServer):
    allow_reuse_address = True


def start_static_server(directory: pathlib.Path) -> tuple[ReusableTCPServer, int]:
    handler = functools.partial(QuietHandler, directory=str(directory))
    httpd = ReusableTCPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, port


def ensure_dist_built() -> None:
    if not (DIST_DIR / "index.html").exists():
        subprocess.run(
            ["bun", "run", "build"],
            cwd=str(SPIKE_DIR),
            check=True,
        )


def main() -> int:
    ensure_dist_built()
    httpd, port = start_static_server(DIST_DIR)
    url = f"http://127.0.0.1:{port}/index.html"
    console_errors: list[str] = []
    page_errors: list[str] = []

    try:
        with sync_playwright() as p:
            browser = p.chromium.launch(
                headless=True,
                args=[
                    "--enable-webgl",
                    "--ignore-gpu-blocklist",
                    "--enable-unsafe-swiftshader",
                ],
            )
            context = browser.new_context(
                viewport={"width": 1280, "height": 720},
                device_scale_factor=1,
            )
            page = context.new_page()

            page.on(
                "console",
                lambda msg: console_errors.append(msg.text)
                if msg.type == "error"
                else None,
            )
            page.on("pageerror", lambda exc: page_errors.append(str(exc)))

            page.goto(url, wait_until="networkidle")
            page.wait_for_function("() => Boolean(window.__superkidskarts)", timeout=15000)

            def wait_frames(n: int = 2) -> None:
                page.evaluate(
                    f"""() => new Promise((resolve) => {{
                        let rem = {n};
                        const tick = () => (--rem <= 0 ? resolve(true) : requestAnimationFrame(tick));
                        requestAnimationFrame(tick);
                    }})"""
                )

            # 1. Verify default startup state (Fixed Overhead, 45% Backyard Cruiser)
            wait_frames(2)
            init_state = page.evaluate("() => window.__superkidskarts.getState()")
            assert init_state["cameraMode"] == "overhead", init_state
            assert init_state["governorPercent"] == 45, init_state

            # 2. Verify keyboard controls: 1/2/3/4, G, C camera cycle, R reset
            page.keyboard.press("Digit1")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().governorPercent") == 25
            page.keyboard.press("Digit4")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().governorPercent") == 100
            page.keyboard.press("KeyG")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().governorPercent") == 25
            page.keyboard.press("Digit2")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().governorPercent") == 45

            page.keyboard.press("KeyC")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().cameraMode") == "stand"
            page.keyboard.press("KeyC")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().cameraMode") == "chase"
            page.keyboard.press("KeyC")
            wait_frames(2)
            assert page.evaluate("() => window.__superkidskarts.getState().cameraMode") == "overhead"

            # 3. Virtual RadioMaster T12 Web Gamepad API test via real navigator.getGamepads()
            gp_result = page.evaluate(
                """async () => {
                    const waitFrames = (n) => new Promise((resolve) => {
                        let rem = n;
                        const tick = () => (--rem <= 0 ? resolve(true) : requestAnimationFrame(tick));
                        requestAnimationFrame(tick);
                    });
                    const origGetGamepads = navigator.getGamepads.bind(navigator);
                    let mockPad = {
                        id: "RadioMaster T12 EdgeTX USB Joystick (Vendor: 1209 Product: 4f54)",
                        index: 0,
                        connected: true,
                        mapping: "",
                        timestamp: performance.now(),
                        // AETR: axes[0] = Ch1 steer (+0.75 right), axes[2] = Ch3 throttle (+0.85 fwd), axes[4] = Ch5 aux (0.0 -> 45%)
                        axes: [0.75, 0.0, 0.85, 0.0, 0.0],
                        buttons: Array.from({ length: 12 }, () => ({ pressed: false, touched: false, value: 0 }))
                    };
                    Object.defineProperty(navigator, "getGamepads", {
                        configurable: true,
                        value: () => [mockPad, null, null, null]
                    });

                    // Advance several animation frames so pollGamepad reads initial aux state & drives kart
                    await waitFrames(8);
                    const mid = window.__superkidskarts.getState();

                    // Flip Ch5 aux 3-pos switch to HIGH (+0.9 -> 70% Club Racer)
                    mockPad = { ...mockPad, axes: [0.5, 0.0, 0.7, 0.0, 0.9], timestamp: performance.now() };
                    await waitFrames(4);
                    const afterAux = window.__superkidskarts.getState();
                    const srcText = document.getElementById("hud-input-src")?.textContent || "";

                    // Restore original navigator.getGamepads
                    Object.defineProperty(navigator, "getGamepads", {
                        configurable: true,
                        value: origGetGamepads
                    });

                    return { mid, afterAux, srcText };
                }"""
            )
            assert gp_result["mid"]["player"]["v"] > 0.5, f"Gamepad throttle failed: {gp_result}"
            assert gp_result["mid"]["lastInput"]["steer"] > 0.4, f"Gamepad steer failed: {gp_result}"
            assert gp_result["afterAux"]["governorPercent"] == 70, f"T12 Ch5 aux switch failed: {gp_result}"
            assert "T12" in gp_result["srcText"], f"Expected T12 badge, got {gp_result['srcText']}"

            # Reset cleanly to 45% Backyard Cruiser, Fixed Overhead
            page.keyboard.press("KeyR")
            page.keyboard.press("Digit2")
            wait_frames(2)

            # 4. Deterministic scripted drive around the oval verifying checkpoints + TOWARD-FLIP!
            drive_summary = page.evaluate(
                """() => {
                    const api = window.__superkidskarts;
                    api.reset();
                    api.setGovernor(1); // 45% Backyard Cruiser
                    api.setCameraMode(0); // Fixed Overhead

                    // Pure-pursuit scripted driver following the CCW oval so we verify real physics + checkpoints
                    const waypoints = [
                        { x: 11.0, y: -9.0 },
                        { x: 18.0, y: 0.0 },
                        { x: 11.0, y: 9.0 },
                        { x: 0.0, y: 9.0 },
                        { x: -11.0, y: 9.0 },
                        { x: -18.0, y: 0.0 },
                        { x: -15.5, y: -6.5 },
                        { x: 0.0, y: -9.0 },
                    ];
                    let wpIdx = 0;
                    let sawAway = false;
                    let sawToward = false;
                    let maxCp = 0;

                    let completedLap = false;
                    let afterLap = null;

                    // Drive 1 full lap + 2 checkpoints on Lap 2 (East -> North -> West curve heading TOWARD!)
                    for (let tick = 0; tick < 1600; tick++) {
                        const st = api.getState();
                        if (st.orientation === "AWAY") sawAway = true;
                        if (st.orientation === "TOWARD") sawToward = true;
                        maxCp = Math.max(maxCp, st.laps.checkpointsPassed);

                        const wp = waypoints[wpIdx % waypoints.length];
                        const dx = wp.x - st.player.x;
                        const dy = wp.y - st.player.y;
                        if (Math.hypot(dx, dy) < 2.6) {
                            wpIdx++;
                        }
                        const targetYaw = Math.atan2(dy, dx);
                        let err = targetYaw - st.player.yaw;
                        while (err > Math.PI) err -= Math.PI * 2;
                        while (err < -Math.PI) err += Math.PI * 2;
                        const steer = Math.max(-1, Math.min(1, -err * 1.35));
                        api.stepDeterministic(1, { throttle: 0.84, steer }, false);

                        const nextSt = api.getState();
                        if (!completedLap && nextSt.laps.completedLaps >= 1) {
                            completedLap = true;
                            afterLap = nextSt;
                        }
                        // Stop on Lap 2 right as kart enters West turn heading TOWARD the driver's stand (CP 2/4)!
                        if (
                            completedLap &&
                            nextSt.laps.checkpointsPassed === 2 &&
                            nextSt.orientation === "TOWARD" &&
                            nextSt.player.x < -15.0 &&
                            nextSt.player.y < 3.5
                        ) {
                            break;
                        }
                    }

                    // Nudge right-steer briefly so the screenshot shows active Orange R-stick + turned front wheels
                    api.stepDeterministic(12, { throttle: 0.78, steer: 0.58 }, true);
                    const shotState = api.getState();
                    return { sawAway, sawToward, maxCp, afterLap: afterLap || shotState, shotState };
                }"""
            )

            assert drive_summary["sawAway"], "Scripted drive never entered AWAY orientation"
            assert drive_summary["sawToward"], "Scripted drive never entered TOWARD orientation"
            assert drive_summary["afterLap"]["laps"]["completedLaps"] >= 1, (
                f"Expected >= 1 completed lap, got {drive_summary['afterLap']['laps']}"
            )
            assert drive_summary["shotState"]["orientation"] == "TOWARD", (
                f"Expected TOWARD orientation for screenshot, got {drive_summary['shotState']['orientation']}"
            )

            # Render one clean frame with active throttle/steer, then pause rAF briefly for crisp screenshot capture
            page.evaluate(
                """() => {
                    window.__superkidskarts.setScriptInput({ throttle: 0.78, steer: 0.55 });
                    window.__superkidskarts.stepDeterministic(1, { throttle: 0.78, steer: 0.55 });
                    window.__superkidskarts.setPaused(true);
                }"""
            )
            page.wait_for_timeout(120)
            page.screenshot(
                path=str(SCREENSHOT_PATH),
                full_page=False,
                animations="disabled",
            )

            # Verify screenshot dimensions & non-blank pixels
            from PIL import Image
            import numpy as np

            img = Image.open(SCREENSHOT_PATH)
            assert img.size == (1280, 720), f"Unexpected screenshot size: {img.size}"
            arr = np.asarray(img)
            assert float(arr.std()) > 25.0, f"Screenshot looks flat/blank (std={arr.std():.2f})"

            # 5. Steady-state 10-second FPS & frame-time benchmark at 1280x720
            page.evaluate(
                """() => {
                    window.__superkidskarts.setScriptInput({ throttle: 0.65, steer: -0.25 });
                    window.__superkidskarts.resetPerfStats();
                    window.__superkidskarts.setPaused(false);
                }"""
            )
            t0 = time.monotonic()
            page.wait_for_timeout(10000)
            elapsed = time.monotonic() - t0
            perf_stats = page.evaluate("() => window.__superkidskarts.getPerfStats()")
            final_state = page.evaluate("() => window.__superkidskarts.getState()")

            browser.close()

        assert not console_errors, f"Console errors detected: {console_errors}"
        assert not page_errors, f"Page errors detected: {page_errors}"

        results = {
            "status": "PASS",
            "viewport": "1280x720",
            "rendererLabel": final_state["rendererLabel"],
            "backendInfo": final_state["backendInfo"],
            "scriptedCompletedLaps": drive_summary["afterLap"]["laps"]["completedLaps"],
            "lastLapTimeSec": drive_summary["afterLap"]["laps"]["lastLapTime"],
            "sawAway": drive_summary["sawAway"],
            "sawToward": drive_summary["sawToward"],
            "gamepadT12Verified": True,
            "gamepadSourceLabel": gp_result["srcText"],
            "benchmarkDurationSec": round(elapsed, 2),
            "perf": {
                "samples": perf_stats["samples"],
                "avgFps": round(perf_stats["avgFps"], 2),
                "avgMs": round(perf_stats["avgMs"], 2),
                "p99Ms": round(perf_stats["p99Ms"], 2),
            },
            "screenshotPath": str(SCREENSHOT_PATH),
        }
        RESULTS_PATH.write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(results, indent=2))
        return 0
    finally:
        httpd.shutdown()
        httpd.server_close()


if __name__ == "__main__":
    sys.exit(main())
