#!/usr/bin/env bash
# SuperKidsKarts 4-platform reproducible build and packaging script (Godot 4.8)
# Exports Linux x86_64, Windows x86_64, macOS universal, and signed Android APK.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PROJECT_DIR="$REPO_ROOT/game"
DIST_DIR="$REPO_ROOT/dist"
GODOT_BIN="${GODOT_BIN:-}"
MODE="release"
PLATFORMS="all"
SKIP_IMPORT=0

usage() {
  cat <<'EOF'
Usage: packaging/build_all.sh [OPTIONS]

Options:
  --platform <target>   Target platform: linux, windows, macos, android, or all
                        (default: all; comma-separated values also accepted)
  --mode <mode>         Export mode: release or debug (default: release)
  --project-dir <dir>   Godot project directory (default: <repo>/game)
  --dist-dir <dir>      Output dist directory (default: <repo>/dist)
  --godot <path>        Path to Godot 4.8 binary (default: $GODOT_BIN or auto-detected)
  --skip-import         Skip initial headless --import pass
  -h, --help            Show this help text

Environment overrides:
  GODOT_BIN                               Path to Godot 4.8 binary
  ANDROID_HOME / ANDROID_SDK_ROOT         Android SDK root (needs build-tools;36.1.0)
  JAVA_HOME                               JDK 21+ installation path
  GODOT_ANDROID_KEYSTORE_RELEASE_PATH     Android release signing keystore path
  GODOT_ANDROID_KEYSTORE_RELEASE_USER     Android release keystore alias
  GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD Android release keystore password
  GODOT_ANDROID_KEYSTORE_DEBUG_PATH       Android debug signing keystore path
  GODOT_ANDROID_KEYSTORE_DEBUG_USER       Android debug keystore alias
  GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD   Android debug keystore password
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform)
      [[ $# -ge 2 ]] || { echo "Error: --platform requires a value" >&2; exit 2; }
      PLATFORMS="$2"
      shift 2
      ;;
    --mode)
      [[ $# -ge 2 ]] || { echo "Error: --mode requires a value" >&2; exit 2; }
      MODE="$2"
      shift 2
      ;;
    --project-dir)
      [[ $# -ge 2 ]] || { echo "Error: --project-dir requires a value" >&2; exit 2; }
      PROJECT_DIR="$(cd "$2" && pwd)"
      shift 2
      ;;
    --dist-dir)
      [[ $# -ge 2 ]] || { echo "Error: --dist-dir requires a value" >&2; exit 2; }
      mkdir -p "$2"
      DIST_DIR="$(cd "$2" && pwd)"
      shift 2
      ;;
    --godot)
      [[ $# -ge 2 ]] || { echo "Error: --godot requires a value" >&2; exit 2; }
      GODOT_BIN="$2"
      shift 2
      ;;
    --skip-import)
      SKIP_IMPORT=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown argument '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "$MODE" != "release" && "$MODE" != "debug" ]]; then
  echo "Error: --mode must be 'release' or 'debug' (got '$MODE')" >&2
  exit 2
fi

resolve_godot() {
  if [[ -n "$GODOT_BIN" ]]; then
    if [[ ! -x "$GODOT_BIN" ]]; then
      echo "Error: GODOT_BIN is not executable: $GODOT_BIN" >&2
      exit 1
    fi
    return
  fi
  for candidate in godot4 godot Godot_v4.8-stable_linux.x86_64; do
    if command -v "$candidate" >/dev/null 2>&1; then
      GODOT_BIN="$(command -v "$candidate")"
      return
    fi
  done
  for candidate_path in \
    "$HOME/.local/bin/Godot_v4.8-stable_linux.x86_64" \
    "$HOME/.cache/godot-bin/Godot_v4.8-stable_linux.x86_64"; do
    if [[ -x "$candidate_path" ]]; then
      GODOT_BIN="$candidate_path"
      return
    fi
  done
  echo "Error: Godot 4.8 binary not found in PATH or \$HOME/.local/bin. Pass --godot or set GODOT_BIN." >&2
  exit 1
}

resolve_godot

if [[ ! -f "$PROJECT_DIR/project.godot" ]]; then
  echo "Error: project.godot not found in $PROJECT_DIR" >&2
  exit 1
fi
if [[ ! -f "$PROJECT_DIR/export_presets.cfg" ]]; then
  echo "Error: export_presets.cfg not found in $PROJECT_DIR" >&2
  exit 1
fi

# Parse requested platforms
BUILD_LINUX=0
BUILD_WINDOWS=0
BUILD_MACOS=0
BUILD_ANDROID=0

IFS=',' read -r -a TARGET_ARRAY <<< "$PLATFORMS"
for item in "${TARGET_ARRAY[@]}"; do
  case "${item,,}" in
    all)
      BUILD_LINUX=1
      BUILD_WINDOWS=1
      BUILD_MACOS=1
      BUILD_ANDROID=1
      ;;
    linux) BUILD_LINUX=1 ;;
    windows) BUILD_WINDOWS=1 ;;
    macos) BUILD_MACOS=1 ;;
    android) BUILD_ANDROID=1 ;;
    *)
      echo "Error: Unknown platform '$item'. Expected linux, windows, macos, android, or all." >&2
      exit 2
      ;;
  esac
done

ORIG_XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_DATA_HOME="$ORIG_XDG_DATA_HOME"

TEMPLATE_DIR="$XDG_DATA_HOME/godot/export_templates/4.8.stable"
if [[ ! -d "$TEMPLATE_DIR" ]]; then
  echo "Error: Godot 4.8 export templates directory not found at $TEMPLATE_DIR" >&2
  echo "Download Godot_v4.8-stable_export_templates.tpz and unpack templates/ into $TEMPLATE_DIR" >&2
  exit 1
fi

# Isolate Godot editor config so build_all.sh never mutates the user's global
# ~/.config/godot/editor_settings-4.8.tres or drops temporary keystores in dist/.
BUILD_TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/skk-build.XXXXXX")"
cleanup() {
  rm -rf "$BUILD_TMP_DIR"
}
trap cleanup EXIT

ISOLATED_XDG_CONFIG_HOME="$BUILD_TMP_DIR/xdg-config"
mkdir -p "$ISOLATED_XDG_CONFIG_HOME/godot"
export XDG_CONFIG_HOME="$ISOLATED_XDG_CONFIG_HOME"

echo "==> Godot binary: $GODOT_BIN ($("$GODOT_BIN" --version))"
echo "==> Project dir:  $PROJECT_DIR"
echo "==> Dist dir:     $DIST_DIR"
echo "==> Export mode:  $MODE"
echo "==> Targets:      $PLATFORMS"

mkdir -p "$DIST_DIR"

if [[ "$SKIP_IMPORT" -eq 0 ]]; then
  echo "==> Running headless Godot resource import pass..."
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" --import
fi

EXPORT_FLAG="--export-release"
if [[ "$MODE" == "debug" ]]; then
  EXPORT_FLAG="--export-debug"
fi

ensure_android_env() {
  if [[ -z "${ANDROID_HOME:-}" ]]; then
    if [[ -n "${ANDROID_SDK_ROOT:-}" ]]; then
      export ANDROID_HOME="$ANDROID_SDK_ROOT"
    else
      for sdk_candidate in \
        "$HOME/Android/Sdk" \
        "$HOME/Library/Android/sdk" \
        "/usr/local/lib/android/sdk"; do
        if [[ -d "$sdk_candidate" ]]; then
          export ANDROID_HOME="$sdk_candidate"
          break
        fi
      done
    fi
  fi
  if [[ -z "${ANDROID_HOME:-}" || ! -d "$ANDROID_HOME" ]]; then
    echo "Error: ANDROID_HOME is not set or does not exist." >&2
    exit 1
  fi
  export ANDROID_SDK_ROOT="$ANDROID_HOME"

  if [[ -z "${JAVA_HOME:-}" ]]; then
    if command -v java >/dev/null 2>&1; then
      JAVA_REAL="$(readlink -f "$(command -v java)")"
      export JAVA_HOME="$(dirname "$(dirname "$JAVA_REAL")")"
    elif [[ -d "/usr/lib/jvm/java-21-openjdk-amd64" ]]; then
      export JAVA_HOME="/usr/lib/jvm/java-21-openjdk-amd64"
    elif [[ -d "/usr/lib/jvm/default-java" ]]; then
      export JAVA_HOME="/usr/lib/jvm/default-java"
    fi
  fi
  if [[ -z "${JAVA_HOME:-}" || ! -d "$JAVA_HOME" ]]; then
    echo "Error: JAVA_HOME is not set or does not exist." >&2
    exit 1
  fi

  local keytool_bin=""
  if [[ -x "$JAVA_HOME/bin/keytool" ]]; then
    keytool_bin="$JAVA_HOME/bin/keytool"
  elif command -v keytool >/dev/null 2>&1; then
    keytool_bin="$(command -v keytool)"
  else
    echo "Error: keytool not found in JAVA_HOME/bin or PATH." >&2
    exit 1
  fi

  # Resolve Android debug keystore cleanly without committing secrets or writing into dist/.
  local debug_ks="${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:-}"
  local debug_user="${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-androiddebugkey}"
  local debug_pass="${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-android}"

  if [[ -z "$debug_ks" ]]; then
    if [[ -f "$XDG_DATA_HOME/godot/debug.keystore" ]]; then
      debug_ks="$XDG_DATA_HOME/godot/debug.keystore"
    elif [[ -f "$HOME/.android/debug.keystore" ]]; then
      debug_ks="$HOME/.android/debug.keystore"
    else
      debug_ks="$BUILD_TMP_DIR/ephemeral-debug.keystore"
      echo "==> Generating ephemeral Android debug keystore in temporary build directory..."
      "$keytool_bin" -genkeypair -noprompt \
        -keystore "$debug_ks" \
        -storepass "$debug_pass" \
        -alias "$debug_user" \
        -keypass "$debug_pass" \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
    fi
  elif [[ ! -f "$debug_ks" ]]; then
    echo "Error: GODOT_ANDROID_KEYSTORE_DEBUG_PATH does not exist: $debug_ks" >&2
    exit 1
  fi

  export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$debug_ks"
  export GODOT_ANDROID_KEYSTORE_DEBUG_USER="$debug_user"
  export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="$debug_pass"

  # Resolve Android release keystore. When a custom release keystore is given, require explicit
  # matching alias and password rather than falling back to debug credentials.
  if [[ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ]]; then
    if [[ ! -f "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" ]]; then
      echo "Error: GODOT_ANDROID_KEYSTORE_RELEASE_PATH does not exist: $GODOT_ANDROID_KEYSTORE_RELEASE_PATH" >&2
      exit 1
    fi
    if [[ -z "${GODOT_ANDROID_KEYSTORE_RELEASE_USER:-}" || -z "${GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD:-}" ]]; then
      echo "Error: GODOT_ANDROID_KEYSTORE_RELEASE_USER and GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD must be set when GODOT_ANDROID_KEYSTORE_RELEASE_PATH is set." >&2
      exit 1
    fi
  else
    export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$GODOT_ANDROID_KEYSTORE_DEBUG_PATH"
    export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$GODOT_ANDROID_KEYSTORE_DEBUG_USER"
    export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD"
  fi

  # Write isolated editor_settings-4.8.tres under $ISOLATED_XDG_CONFIG_HOME so the user's
  # global ~/.config/godot/editor_settings-4.8.tres is never modified.
  local cfg_file="$ISOLATED_XDG_CONFIG_HOME/godot/editor_settings-4.8.tres"
  python3 - "$cfg_file" "$ANDROID_HOME" "$JAVA_HOME" "$GODOT_ANDROID_KEYSTORE_DEBUG_PATH" "$GODOT_ANDROID_KEYSTORE_DEBUG_USER" "$GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD" <<'PY'
import json, sys

cfg_file, sdk, jdk, ks_path, ks_user, ks_pass = sys.argv[1:7]
lines = [
    '[gd_resource type="EditorSettings" format=3]',
    "",
    "[resource]",
    f"export/android/android_sdk_path = {json.dumps(sdk)}",
    f"export/android/java_sdk_path = {json.dumps(jdk)}",
    f"export/android/debug_keystore = {json.dumps(ks_path)}",
    f"export/android/debug_keystore_user = {json.dumps(ks_user)}",
    f"export/android/debug_keystore_pass = {json.dumps(ks_pass)}",
]
with open(cfg_file, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
PY
}

build_linux() {
  echo ""
  echo "==> [1/4] Exporting Linux (x86_64)..."
  local out_dir="$DIST_DIR/linux"
  local bin_path="$out_dir/superkidskarts.x86_64"
  local tar_path="$out_dir/SuperKidsKarts-linux-x86_64.tar.gz"
  local stage_root="$out_dir/.stage"
  local bundle_dir="$stage_root/superkidskarts-linux-x86_64"

  mkdir -p "$out_dir"
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" "$EXPORT_FLAG" "Linux" "$bin_path"
  chmod +x "$bin_path"

  rm -rf "$stage_root"
  mkdir -p "$bundle_dir"
  cp "$bin_path" "$bundle_dir/superkidskarts.x86_64"
  cp "$SCRIPT_DIR/70-edgetx-t12.rules" "$bundle_dir/70-edgetx-t12.rules"
  cp "$SCRIPT_DIR/superkidskarts.desktop" "$bundle_dir/superkidskarts.desktop"
  if [[ -f "$SCRIPT_DIR/README.md" ]]; then
    cp "$SCRIPT_DIR/README.md" "$bundle_dir/README.md"
  fi
  if [[ -f "$PROJECT_DIR/icon.svg" ]]; then
    cp "$PROJECT_DIR/icon.svg" "$bundle_dir/superkidskarts.svg"
  fi

  tar -czf "$tar_path" -C "$stage_root" "superkidskarts-linux-x86_64"
  rm -rf "$stage_root"
  echo "    Built: $bin_path"
  echo "    Bundled: $tar_path"
}

build_windows() {
  echo ""
  echo "==> [2/4] Exporting Windows Desktop (x86_64)..."
  local out_dir="$DIST_DIR/windows"
  local exe_path="$out_dir/SuperKidsKarts.exe"
  local zip_path="$out_dir/SuperKidsKarts-windows-x86_64.zip"
  local stage_root="$out_dir/.stage"
  local bundle_dir="$stage_root/SuperKidsKarts-windows-x86_64"

  mkdir -p "$out_dir"
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" "$EXPORT_FLAG" "Windows Desktop" "$exe_path"

  rm -rf "$stage_root" "$zip_path"
  mkdir -p "$bundle_dir"
  cp "$exe_path" "$bundle_dir/SuperKidsKarts.exe"
  if [[ -f "$SCRIPT_DIR/README.md" ]]; then
    cp "$SCRIPT_DIR/README.md" "$bundle_dir/README.md"
  fi

  (cd "$stage_root" && zip -q -r "$zip_path" "SuperKidsKarts-windows-x86_64")
  rm -rf "$stage_root"
  echo "    Built: $exe_path"
  echo "    Bundled: $zip_path"
}

build_macos() {
  echo ""
  echo "==> [3/4] Exporting macOS (universal arm64 + x86_64)..."
  local out_dir="$DIST_DIR/macos"
  local zip_path="$out_dir/SuperKidsKarts-macOS.zip"

  mkdir -p "$out_dir"
  rm -f "$zip_path"
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" "$EXPORT_FLAG" "macOS" "$zip_path"
  echo "    Built: $zip_path"
}

build_android() {
  echo ""
  echo "==> [4/4] Exporting Android (arm64-v8a + x86_64 signed APK)..."
  ensure_android_env

  local out_dir="$DIST_DIR/android"
  local apk_path="$out_dir/SuperKidsKarts.apk"

  mkdir -p "$out_dir"
  rm -f "$apk_path" "$apk_path.idsig"
  "$GODOT_BIN" --headless --path "$PROJECT_DIR" "$EXPORT_FLAG" "Android" "$apk_path"
  echo "    Built: $apk_path"
}

[[ "$BUILD_LINUX" -eq 1 ]] && build_linux
[[ "$BUILD_WINDOWS" -eq 1 ]] && build_windows
[[ "$BUILD_MACOS" -eq 1 ]] && build_macos
[[ "$BUILD_ANDROID" -eq 1 ]] && build_android

echo ""
echo "==> Generating SHA-256 checksums..."
SUMS_FILE="$DIST_DIR/SHA256SUMS.txt"
rm -f "$SUMS_FILE"
(
  cd "$DIST_DIR"
  for artifact in \
    "linux/superkidskarts.x86_64" \
    "linux/SuperKidsKarts-linux-x86_64.tar.gz" \
    "windows/SuperKidsKarts.exe" \
    "windows/SuperKidsKarts-windows-x86_64.zip" \
    "macos/SuperKidsKarts-macOS.zip" \
    "android/SuperKidsKarts.apk"; do
    if [[ -f "$artifact" ]]; then
      sha256sum "$artifact" >> "$SUMS_FILE"
    fi
  done
)

echo "==> Build summary:"
cat "$SUMS_FILE"
echo "==> Done."
