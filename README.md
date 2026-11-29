# AppFaders

**Effectively paused - several new OSS projects now available, like Faders.**

[![Platform](https://img.shields.io/badge/platform-macOS%2026+-blue)](https://developer.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.2-orange)](https://swift.org)
[![License](https://img.shields.io/badge/license-Apache%202.0-green)](LICENSE.md)

Per-application audio volume control for macOS via a custom HAL audio driver.

> **Status**: Not working. Some basics are in place, including a UI. Next up: refine app detection, troubleshoot user experience.

![AppFaders Desktop UI](/docs/desktop-ui.png)  
*UI is from development - Finder volume won't be included*

---

## Overview

AppFaders is a menu bar app that lets you control volume individually for each application. It works by installing a virtual audio device (HAL plug-in) that sits between apps and your output device.

```txt
┌─────────────────────┐                ┌─────────────────────┐
│                     │      XPC       │                     │
│   Host App          │◄──────────────►│   Helper Service    │
│   ─────────         │                │   ──────────────    │
│   • Menu Bar UI     │                │   • VolumeStore     │
│   • App monitoring  │                │   • XPC listener    │
│                     │                │                     │
└─────────────────────┘                └──────────┬──────────┘
                                                  │
                                                  │ XPC
                                                  ▼
                                       ┌─────────────────────┐
                                       │                     │
                                       │   HAL Driver        │
                                       │   ──────────        │
                                       │   • Virtual device  │
                                       │   • Passthrough     │
                                       │                     │
                                       └─────────────────────┘
```

---

## Requirements

| Requirement | Details |
|-------------|---------|
| **macOS** | 26+ (Tahoe) |
| **Architecture** | Apple Silicon (arm64) |
| **Privileges** | Admin (for driver installation) |

---

## Quick Start

### Build & Test

```bash
swift build
swift test
```

### Run the App

```bash
swift build
swift run AppFaders
```

### Install Driver & Helper

> **Note**: Requires an Apple Developer account and valid signing certificate.

```bash
# Build, sign, and install
Scripts/install-driver.sh

# Uninstall
Scripts/uninstall-driver.sh
```

### Develop in a Tart VM

Driver work happens in a disposable macOS VM so installs and `coreaudiod` restarts never touch the host. Everything runs from the host via `tart exec`; no login, SSH, or GUI needed.

```sh
# One-time setup
brew install cirruslabs/cli/tart
tart clone ghcr.io/cirruslabs/macos-tahoe-base:latest appfaders-dev   # ~33 GB; base image has the guest agent
Scripts/vm/up.sh                # boot headless (repo mounted read-only)
Scripts/vm/provision.sh         # install sox, check sudo/audio
Scripts/vm/reset.sh --snapshot  # save appfaders-dev-clean

# Dev loop
Scripts/vm/up.sh                # boot if needed
Scripts/vm/deploy.sh            # swift build on host → install in VM → RESULT: PASS/FAIL
Scripts/vm/logs.sh --last 2m    # AppFaders logs from the VM

# Start over
Scripts/vm/reset.sh             # re-clone appfaders-dev from appfaders-dev-clean
```

---

## Project Structure

| Target | Description |
|--------|-------------|
| `AppFaders` | SwiftUI menu bar app |
| `AppFadersCore` | Shared library (TrackedApp, DriverBridge, AppAudioMonitor) |
| `AppFadersHelper` | XPC service (LaunchDaemon) for volume state |
| `AppFadersDriver` | Swift HAL driver implementation |
| `AppFadersDriverBridge` | C interface for CoreAudio HAL |
| `BundleAssembler` | SPM plugin for .driver bundle packaging |

---

## Development Phases

| Phase | Name | Status |
|-------|------|--------|
| 1 | **driver-foundation** — Virtual device registration and passthrough | ✅ |
| 2 | **host-audio-orchestrator** — App monitoring + XPC IPC | ✅ |
| 3 | **desktop-ui** — Menu bar UI (NSPanel + SwiftUI) | ✅ |
| 4 | **system-delivery** — Signed PKG installer + notarization | 🔜 |
| 5 | **settings-and-hotkeys** — Launch at login + global hotkeys | ⏳ |
