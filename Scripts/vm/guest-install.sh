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
WAIT_SECS=40

info() { echo "[INFO]  $1"; }
die() {
  echo "[FAIL]  $1" >&2
  echo "RESULT: FAIL"
  exit 1
}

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
install_name_tool -id "@loader_path/AppFadersDriver" "$BIN" 2>/dev/null
install_name_tool -change "@rpath/libAppFadersDriver.dylib" "@loader_path/AppFadersDriver" "$BIN" 2>/dev/null
codesign --force --sign - "$BIN" 2>/dev/null || die "codesign failed"
[[ -f "$WORK/$DRIVER/Contents/Info.plist" ]] || die "Info.plist missing from bundle"
info "Driver bundle assembled and ad-hoc signed"

# ─── Helper + LaunchDaemon ──────────────────────────────────────────

sudo -n launchctl bootout system "$DAEMONS/$PLIST" 2>/dev/null || true
sudo -n mkdir -p "$HELPER_DIR"
sudo -n cp "$WORK/$HELPER" "$HELPER_DIR/"
sudo -n chown root:wheel "$HELPER_DIR/$HELPER"
sudo -n chmod 755 "$HELPER_DIR/$HELPER"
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
sudo -n killall coreaudiod 2>/dev/null || true
info "Restarted coreaudiod (old pid ${OLD_PID:-none}); waiting up to ${WAIT_SECS}s for AppFaders device..."

deadline=$((SECONDS + WAIT_SECS))
while ((SECONDS < deadline)); do
  NEW_PID=$(pgrep -x coreaudiod || true)
  # only trust system_profiler once a fresh coreaudiod is up, so a re-deploy can't pass on the old instance
  if [[ -n "$NEW_PID" && "$NEW_PID" != "$OLD_PID" ]] &&
    system_profiler SPAudioDataType 2>/dev/null | grep -qi appfaders; then
    info "AppFaders device registered after $((SECONDS - deadline + WAIT_SECS))s"
    echo "RESULT: PASS"
    exit 0
  fi
  sleep 2
done

echo "[FAIL]  AppFaders device not registered after ${WAIT_SECS}s" >&2
echo "--- coreaudiod + driver logs (last 60s) ---"
log show --last 60s --style compact \
  --predicate 'process == "coreaudiod" OR subsystem == "com.fbreidenbach.appfaders.driver"' 2>/dev/null | tail -80
echo "RESULT: FAIL"
exit 1
