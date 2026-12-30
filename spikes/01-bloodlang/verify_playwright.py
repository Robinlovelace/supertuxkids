#!/usr/bin/env python3
"""Automated headless Playwright verification, 10s FPS benchmark, and 1280x720 screenshot capture for Spike 1 (01-bloodlang)."""

import functools
import http.server
import json
import math
import os
import shutil
import socketserver
import sys
import threading
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

SPIKE_DIR = Path(__file__).resolve().parent
WEB_DIR = SPIKE_DIR / "web"
SCREENSHOT_PATH = SPIKE_DIR / "screenshot.png"
BRAIN_SCREENSHOT = Path(
    "/home/robin/.gemini/antigravity/brain/b89b3be6-411c-4cf4-bb58-8e4e854bb6d4/spike_01_bloodlang.png"
)


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def start_server():
    handler = functools.partial(QuietHandler, directory=str(WEB_DIR))
    httpd = socketserver.TCPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, port


def main():
    httpd, port = start_server()
    url = f"http://127.0.0.1:{port}/index.html"
    errors = []

    try:
        with sync_playwright() as p:
            browser = p.chromium.launch(
                headless=True,
                args=[
                    "--use-gl=angle",
                    "--use-angle=swiftshader",
                    "--enable-unsafe-swiftshader",
                    "--ignore-gpu-blocklist",
                ],
            )
            page = browser.new_page(viewport={"width": 1280, "height": 720}, device_scale_factor=1)
            page.on("pageerror", lambda err: errors.append(f"pageerror: {err}"))
            page.on(
                "console",
                lambda msg: errors.append(f"console.{msg.type}: {msg.text}")
                if msg.type == "error"
                else None,
            )

            page.goto(url, wait_until="networkidle")
            page.wait_for_function("() => Boolean(window.__skkApp)", timeout=10000)

            gl_info = page.evaluate("() => window.__skkApp.rendererInfo")
            snap0 = page.evaluate("() => window.__skkApp.getSnapshot()")

            # 1. Verify default launch state (Fixed Overhead, 45% Cruiser, Oval)
            assert round(snap0[27]) == 0, f"Expected Fixed Overhead (0), got {snap0[27]}"
            assert round(snap0[25]) == 45, f"Expected 45% governor, got {snap0[25]}"
            assert round(snap0[41]) == 0, f"Expected Oval track (0), got {snap0[41]}"

            # 2. Verify camera mode cycling via keyboard 'C'
            page.keyboard.press("KeyC")
            cam1 = round(page.evaluate("() => window.__skkApp.getSnapshot()[27]"))
            assert cam1 == 1, f"Expected Driver's Stand (1), got {cam1}"

            page.keyboard.press("KeyC")
            cam2 = round(page.evaluate("() => window.__skkApp.getSnapshot()[27]"))
            assert cam2 == 2, f"Expected Chase Cam (2), got {cam2}"

            page.keyboard.press("KeyC")
            cam0 = round(page.evaluate("() => window.__skkApp.getSnapshot()[27]"))
            assert cam0 == 0, f"Expected wrap back to Fixed Overhead (0), got {cam0}"

            # 3. Verify speed governor keys 1/2/3/4 and G
            for key, expected_pct in [("Digit1", 25), ("Digit2", 45), ("Digit3", 70), ("Digit4", 100)]:
                page.keyboard.press(key)
                pct = round(page.evaluate("() => window.__skkApp.getSnapshot()[25]"))
                assert pct == expected_pct, f"Key {key} expected {expected_pct}%, got {pct}%"
            page.keyboard.press("KeyG")
            pct_wrap = round(page.evaluate("() => window.__skkApp.getSnapshot()[25]"))
            assert pct_wrap == 25, f"KeyG wrap expected 25%, got {pct_wrap}"
            page.keyboard.press("Digit2")  # Back to default 45%

            # 4. Verify Figure-8 track toggle 'F' and back to Oval
            page.keyboard.press("KeyF")
            assert round(page.evaluate("() => window.__skkApp.getSnapshot()[41]")) == 1
            page.keyboard.press("KeyF")
            assert round(page.evaluate("() => window.__skkApp.getSnapshot()[41]")) == 0

            # 5. Verify Virtual T12 USB HID Gamepad pipeline (6% deadzone + 30% cubic expo in Blood WASM)
            page.evaluate("""() => {
                window.__skkApp.sim.reset();
                window.__skkVirtualGamepad = { active: true, throttle: 0.04, steer: -0.04, id: "RadioMaster T12 Virtual" };
            }""")
            snap_dz = page.evaluate("() => window.__skkApp.stepFixed(20, 0, 0, 0.04, -0.04, true)")
            assert abs(snap_dz[18]) < 1e-5 and abs(snap_dz[19]) < 1e-5, f"Deadzone failed: {snap_dz[18]}, {snap_dz[19]}"
            assert abs(snap_dz[3]) < 1e-4, f"Kart moved inside deadzone: speed={snap_dz[3]}"

            snap_expo = page.evaluate("() => window.__skkApp.stepFixed(30, 0, 0, 0.53, 0.53, true)")
            # Expected: (0.53 - 0.06) / 0.94 = 0.5 -> 0.7*0.5 + 0.3*0.125 = 0.3875
            assert abs(snap_expo[18] - 0.3875) < 0.002, f"Throttle expo mismatch: {snap_expo[18]}"
            assert abs(snap_expo[19] - 0.3875) < 0.002, f"Steer expo mismatch: {snap_expo[19]}"
            assert round(snap_expo[43]) == 1, f"Expected T12 HID input source (1), got {snap_expo[43]}"

            # 6. Verify Keyboard driving + Reset 'R'
            page.evaluate("() => { window.__skkVirtualGamepad = null; window.__skkApp.sim.reset(); }")
            page.keyboard.down("KeyW")
            page.wait_for_timeout(350)
            page.keyboard.up("KeyW")
            spd_kb = page.evaluate("() => window.__skkApp.getSnapshot()[3]")
            assert spd_kb > 1.5, f"Keyboard W driving failed, speed={spd_kb}"
            page.keyboard.press("KeyR")
            snap_rst = page.evaluate("() => window.__skkApp.getSnapshot()")
            assert abs(snap_rst[3]) < 0.05 and abs(snap_rst[0] + 0.6) < 0.1, f"Reset failed: {snap_rst[:4]}"

            # 7. Drive an exciting deterministic demo arc around the Oval into the West turn heading TOWARD the camera!
            # Follow centreline via gentle scripted T12 steering to pass CP1 (East) & CP2 (North) and enter West curve
            hero_snap = page.evaluate("""() => {
                window.__skkApp.sim.reset();
                window.__skkApp.sim.setCamera(0);
                window.__skkApp.sim.setGovernor(1);
                // Smooth autopilot for 560 ticks (~9.3s) to reach West turn heading TOWARD the driver's stand
                // passing CP1 (East) and CP2 (North) cleanly, with active steering deflection for visual clarity!
                const sim = window.__skkApp.sim;
                let targetU = 0.05;
                const samples = sim.getTrackSamples(0, 128);
                for (let t = 0; t < 565; t++) {
                    const s = sim.snap;
                    const px = s[0], py = s[1], pyaw = s[2];
                    // Find closest sample in forward window
                    let bestIdx = Math.floor(targetU * 128) % 128;
                    let bestD = 1e9;
                    for (let k = 0; k < 20; k++) {
                        const idx = (Math.floor(targetU * 128) + k) % 128;
                        const dx = samples[idx * 4] - px;
                        const dy = samples[idx * 4 + 1] - py;
                        const d = Math.hypot(dx, dy);
                        if (d < bestD) { bestD = d; bestIdx = idx; }
                    }
                    targetU = bestIdx / 128;
                    const lookIdx = (bestIdx + 7) % 128;
                    const lx = samples[lookIdx * 4], ly = samples[lookIdx * 4 + 1];
                    const desYaw = Math.atan2(ly - py, lx - px);
                    let err = desYaw - pyaw;
                    while (err > Math.PI) err -= Math.PI * 2;
                    while (err < -Math.PI) err += Math.PI * 2;
                    const steer = Math.max(-1, Math.min(1, -err * 1.6));
                    sim.step(0, 0, 0.92, steer, true, 0, 0, false);
                }
                window.__skkVirtualGamepad = {
                    active: true,
                    throttle: 0.92,
                    steer: sim.snap[21],
                    id: "RadioMaster T12"
                };
                window.__skkApp.renderNow("T12 HID");
                return Array.from(sim.snap);
            }""")

            print(
                f"Hero pose: pos=({hero_snap[0]:.2f}, {hero_snap[1]:.2f}), yaw={hero_snap[2]:.2f}, "
                f"spd={hero_snap[3]:.2f}, orient={round(hero_snap[22])} (dot={hero_snap[23]:.2f}), "
                f"cp={round(hero_snap[36])}/4, ai=({hero_snap[9]:.2f}, {hero_snap[10]:.2f})"
            )
            assert round(hero_snap[36]) >= 2, f"Expected at least CP 2/4 on hero shot, got {hero_snap[36]}"
            assert round(hero_snap[22]) == 2, f"Expected TOWARD - FLIP! (2) on hero shot, got {hero_snap[22]}"

            # Capture crisp 1280x720 hero screenshot in Fixed Overhead!
            page.screenshot(path=str(SCREENSHOT_PATH), full_page=False)
            shutil.copy2(SCREENSHOT_PATH, BRAIN_SCREENSHOT)

            # Also capture Driver's Stand & Chase Cam inspection shots into scratch (not repo) so we can verify all 3 cameras look clean!
            scratch_dir = BRAIN_SCREENSHOT.parent / "scratch"
            scratch_dir.mkdir(parents=True, exist_ok=True)
            page.evaluate("() => { window.__skkApp.sim.setCamera(1); window.__skkApp.stepFixed(20, 0, 0, 0.85, -0.35, true); }")
            page.screenshot(path=str(scratch_dir / "cam_drivers_stand.png"))
            page.evaluate("() => { window.__skkApp.sim.setCamera(2); window.__skkApp.stepFixed(20, 0, 0, 0.85, -0.35, true); }")
            page.screenshot(path=str(scratch_dir / "cam_chase.png"))

            # 8. Measure steady-state 10-second runtime FPS, avg ms, and p99 ms at 1280x720
            page.evaluate("""() => {
                window.__skkVirtualGamepad = { active: true, throttle: 0.75, steer: -0.32, id: "RadioMaster T12" };
                window.__skkApp.sim.reset();
                window.__skkApp.sim.setCamera(0);
                window.__skkApp.clearFrameTimes();
            }""")
            t_start = time.perf_counter()
            page.wait_for_timeout(10000)
            elapsed = time.perf_counter() - t_start
            fts = page.evaluate("() => window.__skkApp.getFrameTimes()")
            assert len(fts) > 30, f"Too few frames captured in 10s: {len(fts)}"

            fts_sorted = sorted(fts)
            avg_ms = sum(fts) / len(fts)
            avg_fps = 1000.0 / avg_ms if avg_ms > 0 else 0.0
            p99_idx = min(len(fts_sorted) - 1, int(math.floor(len(fts_sorted) * 0.99)))
            p99_ms = fts_sorted[p99_idx]

            browser.close()

        assert not errors, f"Browser runtime errors detected: {errors}"

        report = {
            "status": "PASS",
            "gl_vendor": gl_info.get("vendor"),
            "gl_renderer": gl_info.get("renderer"),
            "duration_s": round(elapsed, 2),
            "frames": len(fts),
            "avg_fps": round(avg_fps, 2),
            "avg_ms": round(avg_ms, 2),
            "p99_ms": round(p99_ms, 2),
            "screenshot": str(SCREENSHOT_PATH),
            "brain_screenshot": str(BRAIN_SCREENSHOT),
        }
        print(json.dumps(report, indent=2))
    finally:
        httpd.shutdown()


if __name__ == "__main__":
    main()
