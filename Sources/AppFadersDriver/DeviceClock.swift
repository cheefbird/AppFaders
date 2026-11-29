// DeviceClock.swift
// Device clock behind GetZeroTimeStamp: anchored to host time at the first StartIO and
// advancing one zero-timestamp period (kAudioDevicePropertyZeroTimeStampPeriod frames) at a time.
//
// zeroTimeStamp() runs on the HAL's real-time IO thread, so it is lock-free and allocation-free:
// the current period is computed statelessly from elapsed host time, and all state is atomic.

import CoreAudio
import Darwin
import os.log
import Synchronization

private let log = OSLog(subsystem: "com.fbreidenbach.appfaders.driver", category: "DeviceClock")

/// one zero timestamp as reported to the HAL
struct ZeroTimeStamp: Equatable {
  var sampleTime: Float64
  var hostTime: UInt64
  var seed: UInt64
}

final class DeviceClock: Sendable {
  static let shared = DeviceClock()

  /// host timebase, read once
  private static let timebase: mach_timebase_info_data_t = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info
  }()

  private let anchorHostTime = Atomic<UInt64>(0)
  private let period = Atomic<UInt32>(0)
  /// 0 until the first start; published last so readers can use it as the "started" guard
  private let periodLength = Atomic<UInt64>(0)
  private let seed = Atomic<UInt64>(0)

  init() {}

  // MARK: - Pure math

  /// host ticks spanned by `period` frames at `sampleRate`, rounded once to a whole tick
  static func periodHostTicks(
    period: UInt32,
    sampleRate: Float64,
    timebaseNumer: UInt32,
    timebaseDenom: UInt32
  ) -> UInt64 {
    let nanos = Double(period) / sampleRate * 1e9
    return UInt64((nanos * Double(timebaseDenom) / Double(timebaseNumer)).rounded())
  }

  /// most recent period boundary at or before `now`
  static func timestamp(
    now: UInt64,
    anchor: UInt64,
    period: UInt32,
    periodHostTicks: UInt64
  ) -> (sampleTime: Float64, hostTime: UInt64) {
    guard now > anchor, periodHostTicks > 0 else { return (0, anchor) }
    let periods = (now - anchor) / periodHostTicks
    return (Float64(periods) * Float64(period), anchor + periods * periodHostTicks)
  }

  // MARK: - State

  /// anchor a new timeline at `hostTime` (call on the 0→1 StartIO, never on the IO thread)
  func start(sampleRate: Float64, hostTime: UInt64) {
    // a bad rate would trap in the UInt32/UInt64 conversions and take down the driver host
    guard sampleRate.isFinite, sampleRate >= 1, sampleRate <= Float64(UInt32.max) else {
      os_log(.error, log: log, "start: invalid sample rate %f, clock not started", sampleRate)
      return
    }
    let frames = UInt32(sampleRate)
    period.store(frames, ordering: .relaxed)
    anchorHostTime.store(hostTime, ordering: .relaxed)
    seed.wrappingAdd(1, ordering: .relaxed)
    periodLength.store(
      Self.periodHostTicks(
        period: frames, sampleRate: sampleRate,
        timebaseNumer: Self.timebase.numer, timebaseDenom: Self.timebase.denom
      ),
      ordering: .releasing
    )
  }

  /// current zero timestamp - real-time safe
  func zeroTimeStamp(now: UInt64) -> ZeroTimeStamp {
    let ticks = periodLength.load(ordering: .acquiring)
    let currentSeed = seed.load(ordering: .relaxed)
    guard ticks > 0 else { return ZeroTimeStamp(sampleTime: 0, hostTime: 0, seed: currentSeed) }
    let (sampleTime, hostTime) = Self.timestamp(
      now: now,
      anchor: anchorHostTime.load(ordering: .relaxed),
      period: period.load(ordering: .relaxed),
      periodHostTicks: ticks
    )
    return ZeroTimeStamp(sampleTime: sampleTime, hostTime: hostTime, seed: currentSeed)
  }
}

// MARK: - C Interface Export

/// called from PlugInInterface.c GetZeroTimeStamp on the real-time IO thread - no locks, no logging
@_cdecl("AppFadersDriver_GetZeroTimeStamp")
public func driverGetZeroTimeStamp(
  deviceID: AudioObjectID,
  clientID: UInt32,
  outSampleTime: UnsafeMutablePointer<Float64>?,
  outHostTime: UnsafeMutablePointer<UInt64>?,
  outSeed: UnsafeMutablePointer<UInt64>?
) -> OSStatus {
  let stamp = DeviceClock.shared.zeroTimeStamp(now: mach_absolute_time())
  outSampleTime?.pointee = stamp.sampleTime
  outHostTime?.pointee = stamp.hostTime
  outSeed?.pointee = stamp.seed
  return noErr
}
