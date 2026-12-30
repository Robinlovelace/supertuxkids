# Local Development Environment Audit

Audit date: 2026-12-30 on host `wsp24`.
Workspace root: `/home/robin/.gemini/antigravity/scratch/superkidskarts`.

## 1. Host Hardware and OS

- OS: Ubuntu 26.04.1 LTS (Resolute Raccoon), Linux kernel `7.0.0-56-generic` (`x86_64`)
- CPU: Intel Core i9-14900K (1 socket, 24 cores, 32 threads)
- Memory: 123 GiB RAM (~71 GiB available at audit time), 63 GiB swap
- Storage: NVMe `/dev/nvme0n1p2` mounted at `/mnt/secondary` (3.6 TiB total, 1.1 TiB free)
- GPU: NVIDIA GeForce RTX 5060 Ti (GB206), 16,311 MiB VRAM, NVIDIA driver `595.112.13`
- DRM devices: `/dev/dri/card1` (video) and `/dev/dri/renderD128` (render)
- User groups (`robin`): `robin`, `adm`, `cdrom`, `sudo`, `dip`, `plugdev`, `users`, `lpadmin`, `lxd`, `docker`

## 2. Graphics, Display, and Headless Visual Testing

Active desktop session is Wayland (`XDG_SESSION_TYPE=wayland`, `WAYLAND_DISPLAY=wayland-0`) with XWayland (`DISPLAY=:0`).

| Component | Runtime | Dev Headers / pkg-config | Notes |
| --- | --- | --- | --- |
| Mesa | `26.2.4-1ubuntu1~26.04.1` | `mesa-common-dev` installed | Includes `libgl1-mesa-dri`, `libglx-mesa0`, `mesa-vulkan-drivers` |
| OpenGL / EGL / GLES | `libGL.so.1`, `libEGL.so.1`, `libGLESv2.so.2` (NVIDIA + Mesa) | `libgl-dev`, `libegl-dev`, `libgles-dev` (`gl` 1.2, `egl` 1.5, `glesv2` 3.2) | `glxinfo` and `eglinfo` (`mesa-utils`) are not installed |
| Vulkan | `libvulkan1` `1.4.341.0-1` (`dlopen` works) | `libvulkan-dev` MISSING (`/usr/include/vulkan/vulkan.h` absent) | ICDs in `/usr/share/vulkan/icd.d/`: `nvidia_icd.json` (hardware) and `lvp_icd.json` (Mesa Lavapipe software) plus Intel/Radeon/Nouveau/Virtio. `vulkaninfo` not installed |
| Wayland | `libwayland-client0` `1.24.0`, `libwayland-egl1` | `libwayland-dev` (`wayland-client` 1.24.0, `wayland-egl` 18.1.0), `libxkbcommon-dev` 1.13.1 | Ready for native Wayland windowing |
| X11 | `libX11.so.6` `1.8.13` | `libx11-dev`, `libxcursor-dev`, `libxi-dev`, `libxrandr-dev`, `libxinerama-dev` | Ready for native X11 windowing |
| GTK / WebKit | `libgtk-3` `3.24.52` | `libgtk-3-dev` installed, `libwebkit2gtk-4.1-dev` MISSING | Missing WebKit2GTK blocks local Linux Tauri v2 builds until installed |
| Xvfb | `/usr/bin/xvfb-run` and `/usr/bin/Xvfb` installed | n/a | Verified `xvfb-run` loads `libGL.so.1` cleanly. Wayland headless compositors (`weston`, `cage`, `sway`, `gamescope`) are not installed |
| Playwright / Browsers | Python Playwright `1.62.0`, Google Chrome `159.0.8154.112`, Firefox `161.0` | n/a | Cached browsers in `~/.cache/ms-playwright`: `chromium-1234`, `chromium_headless_shell-1234`, `ffmpeg-1011`. Avoid `/snap/bin/chromium` (fails with snap mount-namespace error in sandboxed shells) |
| Image / Video Tools | `ffmpeg` `8.0.1`, ImageMagick `7.1.2-18`, Blender `4.2.0` | n/a | Ready for screenshot diffing, GIF/MP4 capture, and procedural asset export |

Headless browser verification using Playwright Python + bundled Chromium (`--enable-webgl --use-gl=angle --use-angle=swiftshader`):

- WebGL 2.0 works headless via ANGLE SwiftShader (`WebGL 2.0 (OpenGL ES 3.0 Chromium)`)
- Gamepad API (`navigator.getGamepads`) is exposed in headless Chromium for synthetic controller tests
- WebGPU (`navigator.gpu`) returned `false` under headless SwiftShader (even with `--enable-unsafe-webgpu`), so browser-based spikes targeting automated visual tests should support WebGL 2.0 or Canvas 2D as default or fallback

## 3. SDL, Audio, and Joystick / USB-HID Support

| Subsystem | Runtime Status | Dev Headers / pkg-config | Notes |
| --- | --- | --- | --- |
| SDL2 | `libsdl2-2.0-0` `2.32.10` (`dlopen` works) | `libsdl2-dev` MISSING | C/C++/Rust static-or-bindgen SDL2 builds need `libsdl2-dev` or vendored SDL2 |
| SDL3 | `libsdl3-0` `3.4.2` (`dlopen` works) | `libsdl3-dev` MISSING | Same as SDL2: runtime library exists, C headers missing |
| ALSA | `libasound2t64` `1.2.15.3` (`dlopen` works), Intel PCH ALC897 + NVIDIA HDMI playback cards present | `libasound2-dev` MISSING | Rust audio crates linking `alsa-sys` (such as `cpal` / `rodio` / `bevy_audio`) fail to link on Linux without `libasound2-dev` |
| PulseAudio | `libpulse0` `17.0` (`dlopen` works) | `libpulse-dev` MISSING | `pactl` is not installed |
| PipeWire | `pipewire` `1.6.2` daemon running (`pipewire-0`), `libpipewire-0.3-0t64` installed | `libpipewire-0.3-dev` MISSING | Active desktop audio server |
| OpenAL | `libopenal.so.1` installed | Headers not checked / not installed | Runtime present |
| Kernel Joystick / Input / HID | Kernel interfaces supported | `/usr/include/linux/joystick.h`, `/usr/include/linux/input.h`, `/usr/include/linux/hidraw.h` PRESENT | Direct `/dev/input/js*`, `evdev`, and `hidraw` ioctl access compiles with zero extra packages |
| Userspace HID / udev | `libudev.so.1` (`259.9`) installed | `libudev-dev`, `libhidapi-dev`, `libusb-1.0-0-dev` MISSING | Rust `gilrs` links `libudev-sys` on Linux and will require `libudev-dev` (or a direct `/dev/input/js*` backend) |

Connected input hardware at audit time:

- No RadioMaster/Jumper T12 transmitter or USB gamepad is plugged in (`/dev/input/js*` does not exist)
- Existing `/dev/hidraw0` through `/dev/hidraw6` devices are owned by `root:root` with mode `0600` (keyboard/mouse/audio/LED controllers)
- For Linux packaging of T12 USB-HID support, include a udev rule granting `uaccess` (and `plugdev`) access to OpenTX/EdgeTX STM32 joystick VID/PID (`0483:5710` / `1209:4f54`) so kids do not need root privileges

## 4. Compilers, Languages, and Toolchains

| Tool | Status | Version / Location |
| --- | --- | --- |
| GCC / G++ | Installed | `15.2.0` (`build-essential`) |
| CMake / Make / pkg-config | Installed | CMake `4.2.3`, GNU Make `4.4.1`, `pkg-config` `2.5.1` |
| Clang / LLD / Mold / Ninja | Missing (system) | Android NDK 27 bundles Clang `18.0.1` + `lld` for Android targets only |
| Rust (`rustc` / `cargo` / `rustup`) | Installed | `rustc 1.100.0`, `cargo 1.100.0`, `rustup 1.29.3` (`clippy`, `rustfmt`, `rust-src` installed) |
| Rust helpers | Partial | `wasm-pack 0.15.0`, `tokei 15.0.0` installed. Missing: `cargo-zigbuild`, `cargo-xwin`, `cargo-ndk`, `cargo-apk`, `cargo-tauri`, `cross`, `trunk` |
| Node.js / npm / Bun | Installed | Node `v26.2.0` (nvm), npm `11.13.0`, Bun `1.4.4`. Missing: `pnpm`, `deno` |
| Python / uv | Installed | Python `3.14.4` (also `3.11` and `3.13` in `~/.local/bin`), `pip 25.1.1`, `uv 0.13.17` |
| Java (JDK) | Installed | OpenJDK `21.0.13.1` (`JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64`), OpenJDK `25` also present |
| Gradle / Maven | Missing (global) | Use per-project Gradle Wrapper (`./gradlew`) for Android builds |
| Go / Zig / .NET / Godot / Emscripten | Missing | Can be downloaded user-space if selected for spikes |
| Docker | Installed | Docker `29.1.3` (daemon accessible, `robin` in `docker` group) |
| Git / GitHub CLI | Installed | `git 2.53.0`, `gh 2.46.0` (authenticated as `Robinlovelace`, HTTPS, `repo` and `workflow` scopes) |
| Claude CLI | Installed | `claude 2.1.358` (`/home/robin/.local/bin/claude`) |

Installed `rustup` targets (6):

- `x86_64-unknown-linux-gnu`
- `wasm32-unknown-unknown`
- `aarch64-linux-android`
- `armv7-linux-androideabi`
- `i686-linux-android`
- `x86_64-linux-android`

Notable Python 3.14 packages (162 total installed):

- Present: `pillow` `12.1.1`, `numpy` `2.3.5`, `matplotlib` `3.10.7`, `playwright` `1.62.0`
- Missing: `pytest`, `pygame`, `pygame-ce`, `pyglet`, `moderngl`, `pyopengl`, `opencv-python`, `imageio`, `hidapi`, `evdev` (install in isolated virtualenvs via `uv` if needed)

Android SDK and NDK (`/home/robin/Android/Sdk`):

- Env vars set: `ANDROID_HOME=/home/robin/Android/Sdk`, `ANDROID_SDK_ROOT=/home/robin/Android/Sdk`, `JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64`
- Env vars NOT set (export before native builds): `ANDROID_NDK_HOME=/home/robin/Android/Sdk/ndk/27.0.12077973`
- Installed platforms: `android-34`, `android-35`, `android-36`
- Installed build-tools: `34.0.0`, `35.0.0`
- Installed NDK: `27.0.12077973` (includes `clang` 18.0.1, `lld`, `llvm-ar`, `aarch64-linux-android34-clang`)
- Installed tools: `platform-tools` (`adb 1.0.41`, `fastboot 37.0.3`), `cmdline-tools/latest` (`sdkmanager`, `avdmanager`), `emulator`, `system-images/android-34`
- Missing from Android SDK: SDK `cmake` package

## 5. Cross-Platform Build and Packaging Readiness

| Target | Local Build Ready? | Local Packaging Tools | Gaps and Recommended Path |
| --- | --- | --- | --- |
| Linux (`x86_64`) | Yes (with caveats) | `dpkg-deb 1.23.7`, `flatpak 1.16.6` (`flathub` configured), `tar`, `zip` | Missing `appimagetool`, `linuxdeploy`, `flatpak-builder`, `rpmbuild`, `fpm`, `snapcraft`. For native C/Rust engines, missing `-dev` headers (`libasound2-dev`, `libudev-dev`, `libsdl2-dev`/`libsdl3-dev`, `libvulkan-dev`) must either be avoided (dynamic loading / pure Rust / WASM) or installed via `apt` / Docker |
| Windows (`x86_64`) | No (local cross-tools missing) | None (`makensis`/`nsis`, `iscc`, `wine` missing) | Missing `mingw-w64`, `clang`/`lld`, `cargo-xwin`, `cargo-zigbuild`, `wine`. Recommended: GitHub Actions `windows-latest` runner for signed/verified builds, or Docker / `zig` + `cargo-zigbuild` for local unsigned cross-compiles |
| macOS (`arm64` / `x86_64`) | No (Linux host) | None (`osxcross`, `dmgbuild`, `hdiutil` missing) | Recommended: GitHub Actions `macos-latest` runner to build universal `.app` and `.dmg` bundles |
| Android (`arm64-v8a` / `armeabi-v7a` / `x86_64`) | Yes (SDK + NDK + JDK + Rust targets installed) | `sdkmanager`, `adb`, Android Emulator (`android-34` image) | Export `ANDROID_NDK_HOME`, use `./gradlew` wrapper, and add `cargo-ndk` or `cargo-apk` / `xbuild` (for Rust) or Capacitor/TWA (for web stacks) to produce `.apk` / `.aab` |
| Web (WASM / HTML5) | Yes | `node`, `bun`, `wasm-pack`, `rustc` (`wasm32-unknown-unknown`), Playwright Chromium | Instant local builds and headless WebGL2 visual regression testing |

## 6. Practical Implications for Engine Spikes

1. Native Rust engines (such as Bevy or Macroquad): `rustc 1.100.0`, X11/Wayland/OpenGL/EGL headers, and `libvulkan.so.1` are ready, so `wgpu` and OpenGL rendering work locally. However, `libasound2-dev` and `libudev-dev` are absent. Spikes using Rust should either disable `bevy_audio`/ALSA and `gilrs` (reading `/dev/input/js*` directly or using Web/WASM audio) or document the exact `apt` packages needed (`libasound2-dev libudev-dev`).
2. C/C++ or SDL-based engines (Raylib, SDL2/SDL3, Odin, Zig): OpenGL/X11/Wayland headers are present, so Raylib (which compiles its own GLFW + `miniaudio` with runtime `dlopen`) compiles cleanly without extra `-dev` packages. Engines requiring system `libsdl2-dev` or `libvulkan-dev` will need vendored headers or package installs.
3. Browser / WebGL / WASM stacks (Bun/TypeScript, Rust+WASM, Bloodlang/Orc-Blood web output): Fully supported out of the box with zero missing system headers and verified headless WebGL2 screenshot testing via Playwright.
4. Android validation: Because Android SDK 34-36, NDK 27, JDK 21, Rust Android targets, and the `android-34` emulator image are already installed locally, we can verify real APK compilation locally during packaging.
5. Multi-OS release artifacts (Windows and macOS): Plan for GitHub Actions matrix workflows (`ubuntu-latest`, `windows-latest`, `macos-latest`) in `.github/workflows/` rather than relying on fragile Linux-to-macOS cross-linking.
