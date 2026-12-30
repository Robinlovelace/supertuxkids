# SuperKidsKarts Packaging and Distribution Guide

SuperKidsKarts exports native packages for Linux (`x86_64`), Windows (`x86_64`), macOS (universal `arm64` + `x86_64`), and Android (`arm64-v8a` + `x86_64`) from one Godot `4.8-stable` project configuration (`game/export_presets.cfg`).

## 1. Prerequisites

To build all four platforms locally on Linux:

1. Godot `4.8-stable` Linux editor binary (`Godot_v4.8-stable_linux.x86_64`).
2. Official Godot `4.8-stable` export templates (`Godot_v4.8-stable_export_templates.tpz`, ~1.25 GiB) unpacked into `~/.local/share/godot/export_templates/4.8.stable/`.
3. OpenJDK 21 (`java` and `keytool`).
4. Android SDK (`ANDROID_HOME`) with `platform-tools`, `platforms;android-36`, and `build-tools;36.1.0` installed.
5. Standard host utilities: `tar`, `zip`, `unzip`, `file`, `ldd`, `python3`, and optionally `desktop-file-validate`.

To install the export templates on a fresh machine:

```bash
curl -fL -o /tmp/Godot_v4.8-stable_export_templates.tpz \
  "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz"
mkdir -p ~/.local/share/godot/export_templates/4.8.stable /tmp/godot_tpl_stage
unzip -q /tmp/Godot_v4.8-stable_export_templates.tpz -d /tmp/godot_tpl_stage
mv /tmp/godot_tpl_stage/templates/* ~/.local/share/godot/export_templates/4.8.stable/
rm -rf /tmp/godot_tpl_stage /tmp/Godot_v4.8-stable_export_templates.tpz
```

To install the required Android SDK build-tools package:

```bash
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-36" "build-tools;36.1.0"
```

## 2. Building Packages

Run the build script from the repository root. Outputs are written to `dist/` (gitignored):

```bash
# Export all four platforms
./packaging/build_all.sh

# Export a single platform (linux, windows, macos, android, or all)
./packaging/build_all.sh --platform linux
./packaging/build_all.sh --platform android

# Override Godot binary or build mode
./packaging/build_all.sh --mode debug --godot /path/to/Godot_v4.8-stable_linux.x86_64
```

Artifacts produced in `dist/`:

- `dist/linux/superkidskarts.x86_64` and `dist/linux/SuperKidsKarts-linux-x86_64.tar.gz` (binary, udev rule, desktop entry, icon, README)
- `dist/windows/SuperKidsKarts.exe` and `dist/windows/SuperKidsKarts-windows-x86_64.zip`
- `dist/macos/SuperKidsKarts-macOS.zip` (contains `SuperKidsKarts.app`)
- `dist/android/SuperKidsKarts.apk` (signed APK with `arm64-v8a` and `x86_64` native libraries)
- `dist/SHA256SUMS.txt`

### Android Signing Keystores

Never commit `.keystore` or `.jks` files to git. For local development and CI builds, `build_all.sh` isolates Godot editor settings inside a temporary `XDG_CONFIG_HOME` (never modifying `~/.config/godot/editor_settings-4.8.tres`), reads keystore environment variables when set, and falls back to `~/.local/share/godot/debug.keystore`, `~/.android/debug.keystore`, or an ephemeral debug keystore inside the temporary build directory (deleted on exit):

```bash
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/path/to/release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=your-key-alias
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=your-password
./packaging/build_all.sh --platform android
```

To generate a local debug keystore outside the repo:

```bash
keytool -genkeypair -v \
  -keystore ~/.local/share/godot/debug.keystore \
  -storepass android \
  -alias androiddebugkey \
  -keypass android \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Android Debug,O=Android,C=US"
```

## 3. Verifying Exported Packages

Run the automated verification suite after building:

```bash
./packaging/verify_packages.sh
./packaging/verify_packages.sh --platform android
./packaging/verify_packages.sh --platform linux --smoke-test
```

What `verify_packages.sh` checks:

- Linux: `file` confirms ELF 64-bit `x86-64`, embedded `GDPC` PCK header, `ldd` confirms zero missing shared libraries, tarball integrity and required files (`70-edgetx-t12.rules`, `superkidskarts.desktop`, `README.md`), `udevadm verify` on `70-edgetx-t12.rules`, `desktop-file-validate`, and live `--headless --quit` plus `--headless -- --smoke-test` (`SMOKE_TEST_OK`) execution on the exported binary.
- Windows: `file` confirms `PE32+` GUI `x86-64`, binary size > 30 MB, embedded Godot `GDPC` magic header, and `unzip -t` archive integrity.
- macOS: `unzip -t` archive integrity, `SuperKidsKarts.app/Contents/Info.plist` containing `org.superkidskarts.game`, universal Mach-O binary (`arm64` + `x86_64`), and valid `GDPC` `.pck` file in `Contents/Resources/`.
- Android: `aapt2 dump badging` confirms package `org.superkidskarts.game`, label `SuperKidsKarts`, `INTERNET` / `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE` permissions, and `arm64-v8a` + `x86_64` ABIs. `AndroidManifest.xml` confirms landscape orientation, `apksigner verify` confirms a valid APK signature, and `unzip -l` confirms `libgodot_android.so` and `assets/` scripts.

## 4. Platform Installation Instructions

### Linux (`x86_64`)

1. Unpack the release archive:
   ```bash
   tar -xzf SuperKidsKarts-linux-x86_64.tar.gz
   cd superkidskarts-linux-x86_64
   ```
2. Install the binary and desktop entry for your user:
   ```bash
   mkdir -p ~/.local/bin ~/.local/share/applications ~/.local/share/icons/hicolor/scalable/apps
   cp superkidskarts.x86_64 ~/.local/bin/
   chmod +x ~/.local/bin/superkidskarts.x86_64
   cp superkidskarts.desktop ~/.local/share/applications/
   [ -f superkidskarts.svg ] && cp superkidskarts.svg ~/.local/share/icons/hicolor/scalable/apps/superkidskarts.svg
   ```
3. Install the RadioMaster / Jumper T12 (EdgeTX / OpenTX) USB HID udev rule so non-root users can plug in a transmitter without `sudo` (numbered `70-` so it runs before `/usr/lib/udev/rules.d/73-seat-late.rules` and applies `TAG+="uaccess"` ACLs plus `ID_INPUT_JOYSTICK=1` without requiring a `plugdev` group):
   ```bash
   sudo cp 70-edgetx-t12.rules /etc/udev/rules.d/
   sudo udevadm control --reload-rules
   sudo udevadm trigger
   ```
   Unplug and reconnect your T12 transmitter over USB-C and select "USB Joystick (HID)" on the radio screen. The rule covers USB IDs `0483:5710`, `1209:4f54`, `0483:5720`, and `1209:4f55`.
4. Launch via your application menu or run `superkidskarts.x86_64`.

### Windows (`x86_64`)

1. Right-click `SuperKidsKarts-windows-x86_64.zip` and choose "Extract All".
2. Open the extracted folder and double-click `SuperKidsKarts.exe`.
3. For unsigned development builds, Windows SmartScreen may show a warning. Choose "More info" -> "Run anyway".
4. Connect a RadioMaster / Jumper T12 transmitter over USB-C and choose "USB Joystick (HID)" on the radio. Windows recognises standard EdgeTX/OpenTX HID joysticks automatically with no extra driver.

### macOS (Universal `arm64` + `x86_64`)

1. Double-click `SuperKidsKarts-macOS.zip` to extract `SuperKidsKarts.app`.
2. Drag `SuperKidsKarts.app` into `/Applications`.
3. Unsigned cross-exported builds from Linux require removing the quarantine attribute or applying a local ad-hoc signature before first launch:
   ```bash
   xattr -dr com.apple.quarantine /Applications/SuperKidsKarts.app
   codesign --force --deep --sign - /Applications/SuperKidsKarts.app
   ```
4. Plug in a RadioMaster / Jumper T12 over USB-C ("USB Joystick (HID)") or a standard Bluetooth/USB gamepad and launch SuperKidsKarts.

### Android (`arm64-v8a` and `x86_64`)

1. Enable "Install unknown apps" for your file manager or connect the tablet over USB debugging.
2. Install via `adb` from a laptop:
   ```bash
   adb install -r SuperKidsKarts.apk
   ```
   Or copy `SuperKidsKarts.apk` to the Android tablet and tap it to install.
3. Launch in landscape mode. You can drive using the on-screen multi-touch twin-stick RC gimbals or connect a RadioMaster / Jumper T12 transmitter via a USB-C OTG cable ("USB Joystick (HID)").
4. Network permissions (`INTERNET`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`) are used strictly for local Wi-Fi LAN multiplayer discovery and host-on-device racing between family devices. No cloud accounts or external servers are required.

## 5. GitHub Actions CI/CD

`.github/workflows/ci-and-package.yml` automates:

- Headless Godot `4.8-stable` unit tests and packaging lint (`bash -n`, `udevadm verify`, `desktop-file-validate`) on every push and pull request.
- Four-platform package export (`Linux`, `Windows Desktop`, `macOS`, `Android`) with separate debug and release Android keystores and automated verification via `packaging/verify_packages.sh --platform all --smoke-test`.
- Native `--headless --quit` and `--headless -- --smoke-test` (`SMOKE_TEST_OK`) checks on `windows-latest` and `macos-latest` runners (including macOS `lipo` universal check and ad-hoc signing).
- Automatic GitHub Release publication with all four packages and `SHA256SUMS.txt` on `v*` git tags.

Optional repository secrets for signed production Android releases on `v*` tags:
- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_USER`
- `ANDROID_KEYSTORE_PASSWORD`
