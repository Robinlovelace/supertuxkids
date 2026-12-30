#!/usr/bin/env bash
# Super Tux Kids (STK) automated 4-platform package verification suite.
# Verifies exported Linux, Windows, macOS, and Android artifacts in dist/.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

DIST_DIR="$REPO_ROOT/dist"
PLATFORMS="all"
RUN_SMOKE_FLAG=1

PASS_COUNT=0
FAIL_COUNT=0

usage() {
  cat <<'EOF'
Usage: packaging/verify_packages.sh [OPTIONS]

Options:
  --platform <target>   Target to verify: linux, windows, macos, android, or all
                        (default: all; comma-separated values also accepted)
  --dist-dir <dir>      Directory containing exported artifacts (default: <repo>/dist)
  --smoke-test          Run --headless -- --smoke-test on the exported Linux binary (enabled by default)
  --skip-smoke-test     Skip --headless -- --smoke-test on the exported Linux binary
  -h, --help            Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform)
      [[ $# -ge 2 ]] || { echo "Error: --platform requires a value" >&2; exit 2; }
      PLATFORMS="$2"
      shift 2
      ;;
    --dist-dir)
      [[ $# -ge 2 ]] || { echo "Error: --dist-dir requires a value" >&2; exit 2; }
      DIST_DIR="$(cd "$2" && pwd)"
      shift 2
      ;;
    --smoke-test)
      RUN_SMOKE_FLAG=1
      shift
      ;;
    --skip-smoke-test)
      RUN_SMOKE_FLAG=0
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

CHECK_LINUX=0
CHECK_WINDOWS=0
CHECK_MACOS=0
CHECK_ANDROID=0

IFS=',' read -r -a TARGET_ARRAY <<< "$PLATFORMS"
for item in "${TARGET_ARRAY[@]}"; do
  case "${item,,}" in
    all)
      CHECK_LINUX=1
      CHECK_WINDOWS=1
      CHECK_MACOS=1
      CHECK_ANDROID=1
      ;;
    linux) CHECK_LINUX=1 ;;
    windows) CHECK_WINDOWS=1 ;;
    macos) CHECK_MACOS=1 ;;
    android) CHECK_ANDROID=1 ;;
    *)
      echo "Error: Unknown platform '$item'." >&2
      exit 2
      ;;
  esac
done

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  echo "  [PASS] $1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  echo "  [FAIL] $1" >&2
}

find_android_tool() {
  local tool_name="$1"
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  if [[ -z "$sdk" ]]; then
    for sdk_candidate in \
      "$HOME/Android/Sdk" \
      "$HOME/Library/Android/sdk" \
      "/usr/local/lib/android/sdk"; do
      if [[ -d "$sdk_candidate" ]]; then
        sdk="$sdk_candidate"
        break
      fi
    done
  fi
  if [[ -n "$sdk" && -d "$sdk/build-tools" ]]; then
    local latest
    latest="$(ls -1 "$sdk/build-tools" | sort -V | tail -n 1)"
    if [[ -n "$latest" && -x "$sdk/build-tools/$latest/$tool_name" ]]; then
      echo "$sdk/build-tools/$latest/$tool_name"
      return 0
    fi
  fi
  if command -v "$tool_name" >/dev/null 2>&1; then
    command -v "$tool_name"
    return 0
  fi
  return 1
}

verify_linux() {
  echo ""
  echo "==> Verifying Linux x86_64 package..."
  local bin_path="$DIST_DIR/linux/supertuxkids.x86_64"
  local tar_path="$DIST_DIR/linux/SuperTuxKids-linux-x86_64.tar.gz"

  if [[ -x "$bin_path" ]]; then
    pass "Linux binary exists and is executable ($bin_path)"
  else
    fail "Linux binary missing or not executable: $bin_path"
    return
  fi

  local file_out
  file_out="$(file "$bin_path")"
  if [[ "$file_out" == *"ELF 64-bit"* && "$file_out" == *"x86-64"* ]]; then
    pass "file confirms ELF 64-bit x86-64 executable"
  else
    fail "Unexpected Linux binary format: $file_out"
  fi

  local size_bytes
  size_bytes="$(stat -c%s "$bin_path")"
  if (( size_bytes > 30000000 )); then
    pass "Linux binary size is $((size_bytes / 1048576)) MiB (> 30 MB with embedded PCK)"
  else
    fail "Linux binary unexpectedly small: $size_bytes bytes"
  fi

  if python3 - "$bin_path" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
sys.exit(0 if data.rfind(b"GDPC") > 0 else 1)
PY
  then
    pass "Linux binary contains embedded Godot GDPC PCK header"
  else
    fail "Linux binary missing embedded Godot GDPC PCK header"
  fi

  local missing_libs
  missing_libs="$(ldd "$bin_path" | grep "not found" || true)"
  if [[ -z "$missing_libs" ]]; then
    pass "ldd confirms zero missing shared libraries"
  else
    fail "Missing shared libraries reported by ldd: $missing_libs"
  fi

  if [[ -f "$tar_path" ]]; then
    local tar_list
    if tar_list="$(tar -tzf "$tar_path")"; then
      pass "Linux tarball integrity verified ($tar_path)"
      for expected in "supertuxkids.x86_64" "70-edgetx-t12.rules" "supertuxkids.desktop" "README.md"; do
        if grep -q "$expected" <<< "$tar_list"; then
          pass "Linux tarball contains $expected"
        else
          fail "Linux tarball missing $expected"
        fi
      done
    else
      fail "Linux tarball failed tar -tzf check: $tar_path"
    fi
  else
    fail "Linux tarball missing: $tar_path"
  fi

  # Validate udev rule (numbered 70- so TAG+="uaccess" runs before 73-seat-late.rules) and .desktop file
  local udev_file="$SCRIPT_DIR/70-edgetx-t12.rules"
  local legacy_udev_file="$SCRIPT_DIR/99-edgetx-t12.rules"
  local desktop_file="$SCRIPT_DIR/supertuxkids.desktop"
  local legacy_desktop_file="$SCRIPT_DIR/superkidskarts.desktop"
  if [[ -e "$legacy_udev_file" ]]; then
    fail "Legacy udev rule still present (must be replaced by 70-edgetx-t12.rules): $legacy_udev_file"
  fi
  if [[ -e "$legacy_desktop_file" ]]; then
    fail "Legacy desktop file still present (must be replaced by supertuxkids.desktop): $legacy_desktop_file"
  fi
  if [[ -f "$udev_file" ]]; then
    local udev_ok=1
    for token in "0483" "5710" "1209" "4f54" "5720" "4f55" "uaccess" "ID_INPUT_JOYSTICK" "event*|js*"; do
      if ! grep -Fq "$token" "$udev_file"; then
        fail "udev rule missing token: $token"
        udev_ok=0
      fi
    done
    if grep -Fq 'GROUP="plugdev"' "$udev_file"; then
      fail "udev rule must not require distro-specific GROUP=\"plugdev\""
      udev_ok=0
    fi
    [[ "$udev_ok" -eq 1 ]] && pass "70-edgetx-t12.rules covers all 4 EdgeTX/OpenTX VID:PIDs with uaccess and ID_INPUT_JOYSTICK"
    if command -v udevadm >/dev/null 2>&1 && udevadm verify --help >/dev/null 2>&1; then
      if udevadm verify "$udev_file" >/dev/null 2>&1; then
        pass "udevadm verify passed for 70-edgetx-t12.rules"
      else
        fail "udevadm verify failed for $udev_file"
      fi
    fi
  else
    fail "udev rule file missing: $udev_file"
  fi

  if command -v desktop-file-validate >/dev/null 2>&1 && [[ -f "$desktop_file" ]]; then
    if desktop-file-validate "$desktop_file"; then
      pass "desktop-file-validate passed for supertuxkids.desktop"
    else
      fail "desktop-file-validate failed for $desktop_file"
    fi
  fi

  # Execute exported Linux binary headless (--quit and --smoke-test)
  if timeout 20s "$bin_path" --headless --quit >/dev/null 2>&1; then
    pass "Exported Linux binary launched cleanly (--headless --quit)"
  else
    fail "Exported Linux binary failed headless launch (--headless --quit)"
  fi

  if [[ "$RUN_SMOKE_FLAG" -eq 1 ]]; then
    local smoke_out=""
    local smoke_rc=0
    smoke_out="$(timeout 45s "$bin_path" --headless -- --smoke-test 2>&1)" || smoke_rc=$?
    if [[ "$smoke_rc" -eq 0 ]] && grep -q "SMOKE_TEST_OK" <<< "$smoke_out"; then
      local smoke_line
      smoke_line="$(grep -m 1 "SMOKE_TEST_OK" <<< "$smoke_out")"
      pass "Exported Linux binary passed --headless -- --smoke-test ($smoke_line)"
    else
      fail "Exported Linux binary failed --headless -- --smoke-test (rc=$smoke_rc, expected SMOKE_TEST_OK)"
      if [[ -n "$smoke_out" ]]; then
        tail -n 20 <<< "$smoke_out" >&2
      fi
    fi
  fi
}

verify_windows() {
  echo ""
  echo "==> Verifying Windows x86_64 package..."
  local exe_path="$DIST_DIR/windows/SuperTuxKids.exe"
  local zip_path="$DIST_DIR/windows/SuperTuxKids-windows-x86_64.zip"

  if [[ -f "$exe_path" ]]; then
    pass "Windows executable exists ($exe_path)"
  else
    fail "Windows executable missing: $exe_path"
    return
  fi

  local file_out
  file_out="$(file "$exe_path")"
  if [[ "$file_out" == *"PE32+"* && "$file_out" == *"x86-64"* && "$file_out" == *"GUI"* ]]; then
    pass "file confirms PE32+ GUI x86-64 executable"
  else
    fail "Unexpected Windows executable format: $file_out"
  fi

  local size_bytes
  size_bytes="$(stat -c%s "$exe_path")"
  if (( size_bytes > 30000000 )); then
    pass "Windows executable size is $((size_bytes / 1048576)) MiB (> 30 MB with embedded PCK)"
  else
    fail "Windows executable too small (< 30 MB): $size_bytes bytes"
  fi

  if python3 - "$exe_path" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
idx = data.rfind(b"GDPC")
sys.exit(0 if idx > 0 else 1)
PY
  then
    pass "Windows executable contains embedded Godot GDPC magic header"
  else
    fail "Windows executable missing embedded Godot GDPC magic header"
  fi

  if [[ -f "$zip_path" ]]; then
    if unzip -tq "$zip_path"; then
      pass "Windows zip archive integrity passed (unzip -t)"
    else
      fail "Windows zip archive failed unzip -t: $zip_path"
    fi
    if unzip -l "$zip_path" | grep -q "SuperTuxKids.exe"; then
      pass "Windows zip contains SuperTuxKids.exe"
    else
      fail "Windows zip missing SuperTuxKids.exe"
    fi
  else
    fail "Windows zip archive missing: $zip_path"
  fi
}

verify_macos() {
  echo ""
  echo "==> Verifying macOS universal (.app) package..."
  local zip_path="$DIST_DIR/macos/SuperTuxKids-macOS.zip"

  if [[ ! -f "$zip_path" ]]; then
    fail "macOS zip archive missing: $zip_path"
    return
  fi

  if unzip -tq "$zip_path"; then
    pass "macOS zip archive integrity passed (unzip -t)"
  else
    fail "macOS zip archive failed unzip -t: $zip_path"
    return
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d /tmp/stk_verify_macos.XXXXXX)"
  trap 'rm -rf "$tmp_dir"' RETURN

  unzip -q "$zip_path" -d "$tmp_dir"

  local app_dir="$tmp_dir/Super Tux Kids.app"
  local plist="$app_dir/Contents/Info.plist"
  local mac_bin="$app_dir/Contents/MacOS/Super Tux Kids"

  if [[ -f "$plist" ]]; then
    pass "macOS bundle contains Super Tux Kids.app/Contents/Info.plist"
    if grep -q "org.supertuxkids.game" "$plist"; then
      pass "Info.plist contains bundle identifier org.supertuxkids.game"
    else
      fail "Info.plist missing org.supertuxkids.game"
    fi
  else
    fail "Super Tux Kids.app/Contents/Info.plist missing inside macOS zip"
  fi

  if [[ -f "$mac_bin" ]]; then
    local mac_file
    mac_file="$(file "$mac_bin")"
    if [[ "$mac_file" == *"Mach-O universal binary"* && "$mac_file" == *"arm64"* && "$mac_file" == *"x86_64"* ]]; then
      pass "macOS binary is universal Mach-O (arm64 + x86_64)"
    else
      fail "Unexpected macOS binary format: $mac_file"
    fi
  else
    fail "Super Tux Kids.app/Contents/MacOS/Super Tux Kids missing"
  fi

  local pck_file
  pck_file="$(find "$app_dir/Contents/Resources" -maxdepth 1 -name '*.pck' -type f | head -n 1 || true)"
  if [[ -n "$pck_file" && -s "$pck_file" ]]; then
    if python3 - "$pck_file" <<'PY'
import sys
hdr = open(sys.argv[1], "rb").read(4)
sys.exit(0 if hdr == b"GDPC" else 1)
PY
    then
      pass "macOS Contents/Resources contains valid GDPC resource pack ($(basename "$pck_file"))"
    else
      fail "macOS .pck file does not start with GDPC magic: $pck_file"
    fi
  else
    fail "macOS Contents/Resources missing .pck file"
  fi

  rm -rf "$tmp_dir"
  trap - RETURN
}

verify_android() {
  echo ""
  echo "==> Verifying Android signed APK package..."
  local apk_path="$DIST_DIR/android/SuperTuxKids.apk"

  if [[ ! -f "$apk_path" ]]; then
    fail "Android APK missing: $apk_path"
    return
  fi

  local aapt2_bin apksigner_bin
  if ! aapt2_bin="$(find_android_tool aapt2)"; then
    fail "aapt2 tool not found in ANDROID_HOME/build-tools or PATH"
    return
  fi
  if ! apksigner_bin="$(find_android_tool apksigner)"; then
    fail "apksigner tool not found in ANDROID_HOME/build-tools or PATH"
    return
  fi

  local badging
  badging="$("$aapt2_bin" dump badging "$apk_path" 2>/dev/null || true)"
  if grep -q "package: name='org.supertuxkids.game'" <<< "$badging"; then
    pass "aapt2 confirms package name org.supertuxkids.game"
  else
    fail "aapt2 badging missing package org.supertuxkids.game"
  fi

  if grep -q "application-label:'Super Tux Kids'" <<< "$badging"; then
    pass "aapt2 confirms application label Super Tux Kids"
  else
    fail "aapt2 badging missing application label Super Tux Kids"
  fi

  for perm in \
    "android.permission.INTERNET" \
    "android.permission.ACCESS_WIFI_STATE" \
    "android.permission.CHANGE_WIFI_MULTICAST_STATE"; do
    if grep -q "uses-permission: name='$perm'" <<< "$badging"; then
      pass "aapt2 confirms permission $perm"
    else
      fail "APK missing permission $perm"
    fi
  done

  if grep -q "native-code:.*'arm64-v8a'" <<< "$badging" && grep -q "native-code:.*'x86_64'" <<< "$badging"; then
    pass "aapt2 confirms native ABIs arm64-v8a and x86_64"
  else
    fail "APK missing expected native ABIs (arm64-v8a + x86_64)"
  fi

  # Verify landscape orientation in AndroidManifest.xml
  # Android ActivityInfo landscape constants: 0 (landscape), 6 (sensorLandscape),
  # 8 (reverseLandscape), 11 (userLandscape).
  local xmltree
  xmltree="$("$aapt2_bin" dump xmltree "$apk_path" --file AndroidManifest.xml 2>/dev/null || true)"
  local orient_line
  orient_line="$(grep -i "screenOrientation" <<< "$xmltree" | head -n 1 || true)"
  if [[ "$orient_line" =~ =(0|6|8|11)([^0-9]|$) ]] || [[ "${orient_line,,}" == *"landscape"* ]]; then
    pass "AndroidManifest confirms landscape orientation ($orient_line)"
  else
    fail "AndroidManifest screenOrientation is not landscape: ${orient_line:-<unset>}"
  fi

  if "$apksigner_bin" verify --verbose "$apk_path" >/dev/null 2>&1; then
    pass "apksigner verify confirms valid APK signature"
  else
    fail "apksigner verify failed for $apk_path"
  fi

  local apk_list
  apk_list="$(unzip -l "$apk_path")"
  if grep -q "lib/arm64-v8a/libgodot_android.so" <<< "$apk_list"; then
    pass "APK contains lib/arm64-v8a/libgodot_android.so"
  else
    fail "APK missing lib/arm64-v8a/libgodot_android.so"
  fi
  if grep -q "lib/x86_64/libgodot_android.so" <<< "$apk_list"; then
    pass "APK contains lib/x86_64/libgodot_android.so"
  else
    fail "APK missing lib/x86_64/libgodot_android.so"
  fi
  if grep -qE "assets/.*\.(gdc|gd)" <<< "$apk_list" && grep -q "assets/project.binary" <<< "$apk_list"; then
    pass "APK contains assets/ game scripts and project.binary"
  else
    fail "APK missing assets/ game scripts or project.binary"
  fi
}

[[ "$CHECK_LINUX" -eq 1 ]] && verify_linux
[[ "$CHECK_WINDOWS" -eq 1 ]] && verify_windows
[[ "$CHECK_MACOS" -eq 1 ]] && verify_macos
[[ "$CHECK_ANDROID" -eq 1 ]] && verify_android

echo ""
echo "========================================"
echo "Verification results: $PASS_COUNT passed, $FAIL_COUNT failed"
echo "========================================"

if (( FAIL_COUNT > 0 )); then
  exit 1
fi
