# Super Tux Kids (STK) v0.1.0 Release Verification

Verification date: 2026-12-30
Base commit: `3343d32` (plus uncommitted Super Tux Kids v0.1.0 updates: First-Person cockpit camera mode, STK branding and vector Tux icon, 3D Tux penguins on tracks and karts, 9 refreshed showcase PNGs, 4-platform STK packaging, and root MIT `LICENSE`)
Godot binary: `4.8.stable.official.6b1d9928d`

All automated test suites, graphical leak checks, 9 visual showcase captures, 4-platform release packages, static packaging linters, and pre-public security and hygiene audits passed with zero blockers.

## 1. Automated Tests and Graphical Smoke Check

### Unified Headless Test Suite

Command:

```sh
"$GODOT_BIN" --headless --verbose --path game --script res://tests/run_tests.gd
```

| Suite | Script | Passed | Failed | Duration |
| :--- | :--- | :---: | :---: | :---: |
| Simulation Engine | `res://tests/test_sim.gd` | 87 | 0 | 544 ms |
| Input & Procedural Audio | `res://tests/test_input.gd` | 76 | 0 | 345 ms |
| Lessons & LAN Multiplayer | `res://tests/test_lessons_net.gd` | 56 | 0 | 1558 ms |
| Full AppMain Integration | `res://tests/test_integration.gd` | 52 | 0 | 1584 ms |
| **Total** | **`res://tests/run_tests.gd`** | **271** | **0** | **4031 ms** |

Exit code was `0`. Full `--verbose` log inspection confirmed 0 warnings, 0 script errors, 0 orphaned SceneTree nodes, and 0 ObjectDB or RID leaks. Coverage includes all 4 camera modes (including `MODE_FIRST_PERSON`), 3D Tux driver FPV mesh hiding and restoration, Lesson 3 follow-cam exclusion, LAN client FPV focus, and default STK character names (`Tux`, `Penny`, `Wilber`, `Puffy`, `Konqi`).

### Graphical Smoke Test (Xvfb)

Command:

```sh
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT_BIN" --verbose --path game -- --ci-fast --smoke-test
```

Result:

- Exit code: `0`
- Renderer: `OpenGL API 4.6 (Core Profile) Mesa 26.2.4-1ubuntu1~26.04.1 - Compatibility - Using Device: Mesa - llvmpipe (LLVM 22.1.2, 256 bits)`
- Output: `SMOKE_TEST_OK frames=120 moved=14.90 cam_mode=Elevated Driver's Stand gov=70%`
- Leak and error check: 0 script errors, 0 game warnings, and 0 ObjectDB or RID leaks on exit (only standard Xvfb/llvmpipe platform notices for missing XIM server and unsupported V-Sync toggling).

## 2. Visual Showcase Capture and Inspection (9/9 PASS)

All 9 showcase PNGs were captured in `tests/screenshots/` (`VISUAL_CAPTURE_OK 9/9`) and verified for exact dimensions and file sizes. Direct visual inspection was completed on `01_title.png`, `02_lesson1_straight.png`, `06_race_4p_powerups.png`, and `09_first_person.png`:

| File | Resolution | Size (bytes) | Visual Inspection Notes |
| :--- | :---: | :---: | :--- |
| `tests/screenshots/01_title.png` | 1280x720 | 277,571 | PASS (directly inspected). Crisp vector Tux face with red racing goggles and gold-bordered `STK / TUX RACING` pill above `Super Tux Kids`, `Tux RC School (Learn to Drive!)` CTA, `Junior Tux Driver` badge copy, and animated Backyard Oval with 3D Tux kart drivers and driver's stand penguins. |
| `tests/screenshots/02_lesson1_straight.png` | 1280x720 | 309,918 | PASS (directly inspected). Compact `TUX SCHOOL | LESSON 1` HUD header with zero clipping, crisp `[Tux] STK * TUX SCHOOL` infield crest mat, two 3D Tux penguins on the timber driver's stand, 3D Tux driver in red kart #1 with Blue/Orange turn arcs, green stop pads, and neutral white beacons. |
| `tests/screenshots/03_lesson3_flip.png` | 1280x720 | 310,037 | PASS (captured in 9/9 run). Lesson 3 orientation-reversal training frame with `TOWARD - FLIP!` HUD banner and dual-stick ghost ring. |
| `tests/screenshots/04_track2_sunny_park.png` | 1280x720 | 478,887 | PASS (captured in 9/9 run). Elevated Driver's Stand camera over Sunny Park Courtyard with 3D Tux drivers and `[Tux] STK` gantry banner. |
| `tests/screenshots/05_track3_toyroom.png` | 1280x720 | 302,425 | PASS (captured in 9/9 run). Toyroom Circuit overhead frame with 4 STK karts. |
| `tests/screenshots/06_race_4p_powerups.png` | 1280x720 | 361,995 | PASS (directly inspected). Backyard Figure-8 4P race displaying `P1 Tux`, `P2 Penny`, `P3 Wilber`, and `P4 Puffy` cards, 3D Tux drivers in all 4 karts, `[Tux] STK` gantry banner, and all 4 simultaneous power-up VFX (Bubble Shield, Turbo Star rainbow trail, Confetti Slow + patch, Friendly Magnet energy arc). |
| `tests/screenshots/07_lesson5_parking.png` | 1280x720 | 312,409 | PASS (captured in 9/9 run). Lesson 5 Cone Slalom and unobstructed Garage Bay with south Driver's Stand penguins. |
| `tests/screenshots/08_android_touch_hud.png` | 1600x720 | 479,719 | PASS (captured in 9/9 run). Android 20:9 multi-touch twin-stick HUD and single thumb power-up button. |
| `tests/screenshots/09_first_person.png` | 1280x720 | 410,709 | PASS (directly inspected). Unobstructed First-Person bonnet/cockpit camera showing red nose, flush white stripe, turning front tyres, white headlights and subtle asphalt beams, `[Tux] STK` gantry banner with blue/gold pennants, 3D Tux penguin holding a mini T12 transmitter on the right driver's stand, rival karts ahead with intact 3D Tux drivers and roll bars, green `AWAY` pill, and cleanly centred `[C] First Person` HUD badge. |

## 3. Four-Platform Release Packaging Build and Verification (37/37 PASS)

### Commands Run

```sh
rm -rf dist/
./packaging/build_all.sh --platform all --mode release
./packaging/verify_packages.sh --platform all --smoke-test
(cd dist && sha256sum -c SHA256SUMS.txt)
```

Note on script flags: `packaging/verify_packages.sh` inspects all exported artifacts in `--dist-dir` directly and does not require a `--mode` flag.

### Release Artifact Table

`sha256sum -c dist/SHA256SUMS.txt` confirmed all 6 release artifacts `OK`.

| Platform / Mode | Artifact Path | Exact Size | SHA-256 | Checks Passed |
| :--- | :--- | ---: | :--- | :--- |
| Linux x86_64 (Release binary) | `dist/linux/supertuxkids.x86_64` | 76,383,448 B (72.8 MiB) | `89f46efef58973f9a001eece98fe78cd8eb1b2c54655fe87fc3e3e36e823de6e` | 15/15 Linux checks (ELF 64-bit, embedded GDPC, `ldd` 0 missing libs, `--headless --quit`, `--headless -- --smoke-test`) |
| Linux x86_64 (Release bundle) | `dist/linux/SuperTuxKids-linux-x86_64.tar.gz` | 30,912,979 B (29.5 MiB) | `863cd46304e8934d8a6cd23b79a37c076c81083299ece1d60824bf5f084ac2d4` | `tar -tzf` OK, contains `supertuxkids.x86_64`, `70-edgetx-t12.rules`, `supertuxkids.desktop`, `README.md`, `supertuxkids.svg` |
| Windows x86_64 (Release binary) | `dist/windows/SuperTuxKids.exe` | 105,057,752 B (100.2 MiB) | `a1b4f235aec5b225d6ea5ed4e1397b5fe3b2dc2927ff883bf29f268a80844e70` | 6/6 Windows checks (PE32+ GUI x86-64, > 30 MB, embedded GDPC magic) |
| Windows x86_64 (Release zip) | `dist/windows/SuperTuxKids-windows-x86_64.zip` | 38,102,312 B (36.3 MiB) | `c585bfcfdf8a693962ba9c22219f058b2049b261c3793cf22d7875c3bad55f3e` | `unzip -t` OK, contains `SuperTuxKids.exe` and `README.md` |
| macOS Universal (Release zip) | `dist/macos/SuperTuxKids-macOS.zip` | 59,482,253 B (56.7 MiB) | `d1fc4bf49f68521542342aeb54a4efc9c6d4cac043d01b6eba4e09c82ef5a61c` | 5/5 macOS checks (`unzip -t`, `Super Tux Kids.app/Contents/Info.plist` with `org.supertuxkids.game`, universal Mach-O `arm64` + `x86_64`, valid GDPC `Super Tux Kids.pck`) |
| Android APK (Release) | `dist/android/SuperTuxKids.apk` | 51,924,069 B (49.5 MiB) | `c81da7d59afe6cdea4337a513ee862cccfe1ea08e90e07b4cafee620404d89b6` | 11/11 Android checks (`aapt2`, `org.supertuxkids.game`, label `Super Tux Kids`, landscape manifest, `apksigner` v2+v3, `arm64-v8a` + `x86_64`, `assets/`) |

Total release package verification count: **37 passed, 0 failed**.

### Exported Linux Binary Smoke Test Output

Run inside `packaging/verify_packages.sh` via `dist/linux/supertuxkids.x86_64 --headless -- --smoke-test`:

```text
SMOKE_TEST_OK frames=120 moved=14.90 cam_mode=Elevated Driver's Stand gov=70%
```

### Static Packaging and Metadata Linters

- `bash -n packaging/*.sh`: PASS (0 syntax errors).
- `desktop-file-validate packaging/supertuxkids.desktop`: PASS (exit code 0, 0 warnings).
- `udevadm verify packaging/70-edgetx-t12.rules`: PASS (`1 udev rules files have been checked. Success: 1 Fail: 0`).
- PyYAML parse check on `.github/workflows/ci-and-package.yml`: PASS (`YAML_OK`).

### Android APK Metadata (`aapt2` and `apksigner`)

- Package: `org.supertuxkids.game`, `versionCode='1'`, `versionName='0.1.0'`, `compileSdkVersion='36'`, `application-label:'Super Tux Kids'`.
- Permissions: `android.permission.INTERNET`, `android.permission.ACCESS_WIFI_STATE`, `android.permission.CHANGE_WIFI_MULTICAST_STATE`.
- Orientation: `screenOrientation=11` (`userLandscape`).
- Native ABIs: `arm64-v8a`, `x86_64` (`libgodot_android.so` and `libc++_shared.so`).
- Signing (`apksigner verify --verbose`): Verified with APK Signature Scheme v2 (`true`) and v3 (`true`), 1 signer.

## 4. Pre-Public Security, Licence, and Hygiene Audit (PASS)

Full git history (`git log --all`) and working tree audit verdict: **SAFE TO PUBLISH PUBLICLY**.

- Secret and token scan (full git history + working tree): Scanned for `ghp_`, `github_pat_`, `sk-ant-`, `sk-`, `AKIA`, `AIza`, `Bearer`, `xox*`, `glpat-`, `npm_`, and `BEGIN ... PRIVATE KEY` blocks. Result: **0 matches**.
- Keystore and credential files (full git history + working tree): Scanned for `*.keystore`, `*.jks`, `*.p12`, `*.pfx`, `*.pem`, `*.key`, `.env*`, `id_rsa`, `id_ed25519`, and `credentials`. Result: **0 files** in history or working tree (only standard environment variable references and ephemeral build-script defaults such as Android's standard `androiddebugkey`/`android` debug store parameters).
- Hardcoded local paths in runtime/packaging files: `git grep "/home/" -- game/ packaging/ .github/ README.md` returned **0 matches**.
- Licence and clean-room origin: Root `LICENSE` present (MIT Licence, Copyright 2026 Robin Lovelace / Super Tux Kids contributors) with explicit clean-room note confirming zero copied SuperTuxKart source code or assets.
- Editor settings isolation: Global Godot `editor_settings-4.8.tres` SHA-256 remained bit-identical before and after all 4-platform release exports (`6b52a9802c32bb29d24928b4f41c8321728bff4c9447bedbad2d51dac9916ea5`).
- Gitignore coverage: `git check-ignore -v dist game/.godot` confirmed `.gitignore` excludes `dist/` (line 3) and `game/.godot/` (line 64).
- Verifier scope hygiene: Zero game source files or packaging scripts were edited during verification, and no `git commit`, `git push`, or repository visibility changes were executed.
