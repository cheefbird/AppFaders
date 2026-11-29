#!/bin/bash
# guest-install.sh — runs INSIDE the appfaders-dev VM (streamed in by Scripts/vm/deploy.sh).
# Installs a staged debug build (driver bundle, helper, LaunchDaemon), restarts
# coreaudiod, and checks the device registers. Idempotent: safe to run repeatedly.
#
# deploy.sh streams the artifacts into $WORK over `tart exec` stdin rather than
# reading them from the repo share: the VM's virtiofs share serves stale content
# for files the host replaces (new inode), which is exactly what a rebuild does.
#
# Expects in $WORK: libAppFadersDriver.dylib, AppFadersHelper, appfaders-ctl, AppFadersDriver.driver/,
# com.fbreidenbach.appfaders.helper.plist
# Exit: 0 = RESULT: PASS, 1 = RESULT: FAIL

set -euo pipefail

WORK="${1:-$HOME/appfaders-deploy}"
HAL_DIR="/Library/Audio/Plug-Ins/HAL"
DRIVER="AppFadersDriver.driver"
HELPER="AppFadersHelper"
HELPER_DIR="/Library/Application Support/AppFaders"
PLIST="com.fbreidenbach.appfaders.helper.plist"
DAEMONS="/Library/LaunchDaemons"
WAIT_SECS="${WAIT_SECS:-40}"

info() { echo "[INFO]  $1"; }
die() {
  echo "[FAIL]  $1" >&2
  echo "RESULT: FAIL"
  exit 1
}
# any other failing command (set -e) still ends with a reason and RESULT: FAIL
trap 'echo "[FAIL]  unexpected error at line $LINENO: $BASH_COMMAND" >&2; echo "RESULT: FAIL"' ERR

# ─── Check staged artifacts ─────────────────────────────────────────

for f in libAppFadersDriver.dylib "$HELPER" appfaders-ctl "$DRIVER/Contents/Info.plist" "$PLIST"; do
  [[ -e "$WORK/$f" ]] || die "staged artifact missing: $WORK/$f"
done
info "Staged artifacts present in $WORK"

# ─── Assemble + sign driver bundle ──────────────────────────────────

BIN="$WORK/$DRIVER/Contents/MacOS/AppFadersDriver"
rm -f "$WORK/$DRIVER/.bundle-ready"
cp "$WORK/libAppFadersDriver.dylib" "$BIN"
chmod 755 "$BIN"
install_name_tool -id "@loader_path/AppFadersDriver" "$BIN"
install_name_tool -change "@rpath/libAppFadersDriver.dylib" "@loader_path/AppFadersDriver" "$BIN"
codesign --force --sign - "$BIN" 2>/dev/null || die "codesign failed"
[[ -f "$WORK/$DRIVER/Contents/Info.plist" ]] || die "Info.plist missing from bundle"
info "Driver bundle assembled and ad-hoc signed"

# ─── Helper + LaunchDaemon ──────────────────────────────────────────

sudo -n launchctl bootout system "$DAEMONS/$PLIST" 2>/dev/null || true
sudo -n mkdir -p "$HELPER_DIR"
# install(1) writes a temp file and renames it: the helper gets a new inode, so the kernel's
# cached code signature for the old binary can't get the new one SIGKILLed on next launch
sudo -n install -m 755 -o root -g wheel "$WORK/$HELPER" "$HELPER_DIR/$HELPER"
sudo -n cp "$WORK/$PLIST" "$DAEMONS/"
sudo -n chown root:wheel "$DAEMONS/$PLIST"
sudo -n chmod 644 "$DAEMONS/$PLIST"

# bootout is async; retry bootstrap briefly until launchd lets go of the old job
for attempt in 1 2 3 4 5; do
  if sudo -n launchctl bootstrap system "$DAEMONS/$PLIST" 2>/dev/null; then
    break
  fi
  [[ $attempt -eq 5 ]] && die "launchctl bootstrap failed for $PLIST"
  sleep 1
done
info "Helper installed and LaunchDaemon bootstrapped"

# ─── appfaders-ctl ──────────────────────────────────────────────────

sudo -n mkdir -p /usr/local/bin
sudo -n install -m 755 "$WORK/appfaders-ctl" /usr/local/bin/appfaders-ctl
info "appfaders-ctl installed to /usr/local/bin"

# ─── Driver ─────────────────────────────────────────────────────────

sudo -n mkdir -p "$HAL_DIR"
sudo -n rm -rf "$HAL_DIR/$DRIVER"
sudo -n cp -R "$WORK/$DRIVER" "$HAL_DIR/"
sudo -n chown -R root:wheel "$HAL_DIR/$DRIVER"
sudo -n chmod -R 755 "$HAL_DIR/$DRIVER"
info "Driver installed to $HAL_DIR/$DRIVER"

# ─── Restart coreaudiod + verify ────────────────────────────────────

OLD_PID=$(pgrep -x coreaudiod || true)
# our driver runs in its own host process (titled "Core Audio Driver (AppFadersDriver.driver)").
# If a driver thread wedges there (e.g. a HAL call from inside the plug-in), coreaudiod ignores
# SIGTERM while it waits on it, and every later deploy would fail - so kill both hard if needed.
sudo -n pkill -9 -f 'Core Audio Driver \(AppFadersDriver' 2>/dev/null || true
sudo -n killall coreaudiod 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [[ -z "$OLD_PID" ]] || ! kill -0 "$OLD_PID" 2>/dev/null && break
  sleep 0.5
done
if [[ -n "$OLD_PID" ]] && kill -0 "$OLD_PID" 2>/dev/null; then
  info "coreaudiod ignored SIGTERM; sending SIGKILL"
  sudo -n kill -9 "$OLD_PID" 2>/dev/null || true
fi
info "Restarted coreaudiod (old pid ${OLD_PID:-none}); waiting up to ${WAIT_SECS}s for AppFaders device..."

deadline=$((SECONDS + WAIT_SECS))
while ((SECONDS < deadline)); do
  NEW_PID=$(pgrep -x coreaudiod || true)
  # only trust system_profiler once a fresh coreaudiod is up, so a re-deploy can't pass on the old instance
  if [[ -n "$NEW_PID" && "$NEW_PID" != "$OLD_PID" ]] &&
    system_profiler SPAudioDataType 2>/dev/null | grep -qi appfaders; then
    info "AppFaders device registered after $((SECONDS - deadline + WAIT_SECS))s"
    # the helper is launched on demand, so prove the freshly installed binary actually answers XPC
    for attempt in 1 2 3; do
      if /usr/local/bin/appfaders-ctl list >/dev/null 2>&1; then
        info "Helper responding over XPC"
        echo "RESULT: PASS"
        exit 0
      fi
      sleep 1
    done
    die "helper not responding over XPC (appfaders-ctl list failed 3x)"
  fi
  sleep 2
done

echo "[FAIL]  AppFaders device not registered after ${WAIT_SECS}s" >&2
# the driver loads in Core-Audio-Driver-Service.helper (macOS 26), not coreaudiod
log show --last 90s --style compact \
  --predicate 'process == "coreaudiod" OR process CONTAINS "Core-Audio-Driver-Service" OR subsystem BEGINSWITH "com.fbreidenbach.appfaders"' \
  >"$WORK/fail.log" 2>&1 || true
echo "--- relevant log lines (full log: $WORK/fail.log) ---"
grep -iE 'Core-Audio-Driver-Service|appfaders' "$WORK/fail.log" |
  grep -iE 'appfaders|error|fail|not load|plug-?in|factory' | tail -40 || true
echo "RESULT: FAIL"
exit 1
