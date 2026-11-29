# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AppFaders is a per-app volume mixer for macOS 26+ (Apple Silicon): a menu bar app, a privileged XPC helper, and a CoreAudio HAL driver that exposes a virtual output device. It's a single SwiftPM package; there is no Xcode project.

## Commands

```bash
swift build                          # debug build (the driver needs DEBUG for its level meter)
swift test                           # all suites (Swift Testing)
swift test --filter LevelMeter       # one suite (--filter is a regex over Module.Type/testName())
swift test --filter "CtlCommandTests/.parses set with"   # one test; see exact IDs with --list-tests
                                     # (swiftformat rewrites test names to `raw identifiers`; a filter that
                                     #  matches nothing only warns and still exits 0)
swiftformat .                        # formatter, configured by .swiftformat (2-space indent, 100 cols); not enforced in CI
swift run AppFaders                  # menu bar app (needs the helper + driver installed to do anything)
```

Toolchain: `.swift-version` pins Swift 6.4.2 for swiftly; `Package.swift` declares tools 6.2, platform macOS 26.

CI (`.github/workflows/`):
- `ci.yml` runs on macos-26 using the runner's Xcode Swift (it doesn't read `.swift-version`). It does a debug build, `swift test`, then a release build, which catches DEBUG-only code that fails to compile out.
- `ci.yml` caches `.build`, keyed on the runner's `swift --version`. The cache is saved only from `main`.
- `shellcheck.yml` lints `Scripts/**/*.sh` (with `.shellcheckrc`).
- CodeQL is deliberately uncached, because it needs a full traced build.

### Driver/helper testing happens in a Tart VM, not on the host

Installing the driver means `sudo` and restarting `coreaudiod`, so all of that happens in the disposable `appfaders-dev` VM, driven from the host with `tart exec` (no SSH or GUI):

```bash
Scripts/vm/up.sh              # boot headless if needed (repo mounted read-only)
Scripts/vm/deploy.sh          # swift build on host → stream artifacts in → install → RESULT: PASS/FAIL
Scripts/vm/logs.sh --last 2m  # logs for subsystem com.fbreidenbach.appfaders*
Scripts/vm/tone.sh 3 0.5      # 3 s 440 Hz sine at amplitude 0.5, played straight to the "AppFaders" device
Scripts/vm/reset.sh           # re-clone appfaders-dev from the appfaders-dev-clean snapshot
tart exec appfaders-dev appfaders-ctl set com.apple.Music 0.5   # also: get <bundleID>, list
```

- The base image (`macos-tahoe-base`) has SIP disabled and passwordless sudo. `provision.sh` adds sox, and it's already in the `appfaders-dev-clean` snapshot. Ad-hoc signing (`codesign -s -`) is enough there; Developer ID signing only matters for Phase 4 packaging.
- `deploy.sh` streams artifacts over `tart exec` stdin on purpose. The VM's virtiofs share serves **stale content for files the host replaces** (new inode), which every rebuild does, so never install from `/Volumes/My Shared Files/appfaders`.
- Debug driver builds log `meter rms=… peak=… outCallbacks=… writeMixFrames=…` once per second while IO runs. That line is how you verify audio flow without listening: `outCallbacks` counts output IOProc calls and `writeMixFrames` counts frames that clients wrote into the device. No meter lines at all means passthrough never started. Check for `StartIO: PassthroughEngine.start() failed`, because `StartIO` still returns `noErr` in that case.
- Don't make AppFaders the VM's default output (see Current state). `tone.sh` targets the device by name instead.
- `Scripts/install-driver.sh` / `uninstall-driver.sh` install on the host itself. Use them only when the user asks for a real-speaker check.

## Architecture

Four processes are involved:

```
AppFaders (menu bar, user)  ──XPC──►  AppFadersHelper (LaunchDaemon, root)  ◄──XPC──  AppFadersDriver
     setVolume/getVolume                VolumeStore (in-memory)                      (loaded by
                                        Mach service:                                 Core-Audio-Driver-Service.helper,
                                        com.fbreidenbach.appfaders.helper             not coreaudiod)
```

- **Why XPC:** exposing volume control as custom AudioObject properties was tried and abandoned. coreaudiod rejects custom property writes (`'who?'`) and destabilised the system (`docs/integration-test-report-v0.2.0.md`). Volume state lives in the helper. The app writes it, and the driver reads it into a local cache.
- **Helper must be a LaunchDaemon** (system domain). The driver host process can't reach LaunchAgents. The helper accepts any client and exports the full read-write protocol to everyone, the driver included.
- **The XPC protocol is defined twice and must be kept identical by hand:** `Sources/AppFadersCore/HostProtocol.swift` (client side) and `Sources/AppFadersHelper/XPCProtocols.swift` (helper side).
- **Driver layering:**
  - `AppFadersDriverBridge/PlugInInterface.c` implements the COM-style `AudioServerPlugInDriverInterface` vtable and the CFPlugIn factory.
  - It forwards into Swift through `@_cdecl("AppFadersDriver_*")` functions spread across `DriverEntry`, `VirtualDevice`, `VirtualStream`, `PassthroughEngine` and `DeviceClock`.
  - Missing HAL constants are redeclared in Swift as private lets. Use the SDK constant whenever Swift imports it, and check every redeclared value against the SDK headers (`AudioServerPlugIn.h`, `AudioHardwareBase.h`). Two were wrong: WriteMix was `2` instead of `'rite'`, and `'clk#'` was treated as clock domain when it is `kAudioPlugInPropertyClockDeviceList`.
- **Driver binary type:** the dynamic library is linked with `-Xlinker -bundle`, because CFPlugIn needs `MH_BUNDLE`. A plain dylib "loads" but none of its code runs.
- **Driver bundle assembly:** the `BundleAssembler` plugin only creates the `.driver` skeleton and `Info.plist`. The install scripts then copy the dylib into `Contents/MacOS`, fix the install name, and codesign it.
- **Real-time code:** `GetZeroTimeStamp` (`DeviceClock`), `DoIOOperation` and the output IOProc run on real-time threads, so they never lock, allocate or log. They use lock-free structures (`AudioRingBuffer`, `LevelMeter`, `Synchronization.Atomic`). The driver's `HelperBridge` serves volumes from a cache that is refreshed off the IO thread.
- **No XPC during driver init:** XPC work at initialization blocks the load and leads to a 30 s "Not loading the driver plug-in" timeout. Defer it to a background queue.
- **Host app:**
  - `AppDelegate` owns `MenuBarController`, an `NSStatusItem` plus `NSPanel` (deliberately not a SwiftUI popover, for focus behaviour) hosting SwiftUI views.
  - `AppState` is the view model over `AudioOrchestrator` (helper via `DriverBridge`) and `DeviceManager` (CAAudioHardware).
  - `AppAudioMonitor` (in Core) tracks running apps via `NSWorkspace`.
- **`appfaders-ctl`** (`Sources/AppFadersCtl`) is a debug CLI over `DriverBridge`. It has a 5 s watchdog, because `DriverBridge` calls never resume if the XPC proxy errors.

`docs/hal-driver-lessons-learned.md` is the reference for HAL property semantics. Read it before touching `VirtualDevice`/`VirtualStream` property handlers. Key points:
- Return CFString properties as raw pointers.
- Respect `mScope` for `kAudioDevicePropertyStreams`.
- Unknown properties surface as `'who?'` (2003332927) errors.

## Current state (verified 2026-11-28 in the VM)

The UI → helper → driver-cache control path works, and audio reaches the driver: `DeviceClock` drives `GetZeroTimeStamp`, and `tone.sh 3 0.5` meters `writeMixFrames≈48000/s peak=0.5000 rms≈0.359` (verified 2026-11-28 in the VM). StartIO/StopIO are reference-counted (`IOClientCounter`), but the HAL issues one StartIO per device IO session, not per client: a second client joining running IO only gets `AddDeviceClient`/`RemoveDeviceClient`. Known blockers, in dependency order:

1. `PassthroughEngine.start()` looks up the *default output device* at StartIO. Once AppFaders is the default output, that lookup returns AppFaders itself. That lookup is a HAL client call made from inside the driver's host process (`HALC_ProxySystem::GetObjectInfo` errors). It blocks about 60 s on the first StartIO after a coreaudiod restart, and a StartIO that arrives while coreaudiod is still starting can wedge the device permanently. `deploy.sh` recovers from that by SIGKILLing the driver host and coreaudiod. In the VM this stall swallows the first `tone.sh` after every deploy, so play a short warm-up tone before measuring.
2. No per-app gain. The driver only handles `WriteMix`, which is post-mix. Per-app gain needs per-client `ProcessOutput` plus client→PID→bundle-ID tracking (`TODO(task6)` in `PlugInInterface.c`).
3. The app doesn't switch the system default output to AppFaders and back. `AppAudioMonitor` lists every regular app, not just apps playing audio. `host.PropertiesChanged` isn't implemented (`TODO(task9)`).

Roadmap phases live in `docs/implementation-roadmap.md`. Phases 1–3 are marked done; Phase 4 (signed PKG, notarization) and Phase 5 (login item, hotkeys) haven't started.

## Conventions

- Design specs and plans go in `docs/superpowers/{specs,plans}/` (git-ignored; not committed).
- Tests use Swift Testing (`@Suite`/`@Test`/`#expect`). `AppState` is untested because it hard-depends on XPC and real hardware (`docs/future-integration-tests.md`).
- Log subsystems are `com.fbreidenbach.appfaders` (app/Core), `.helper`, and `.driver`. In the driver, use `os_log`, never `print`.
