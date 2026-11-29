// DeviceClockTests.swift
// Unit tests for the device clock (zero timestamp math, anchoring, and seed)

@testable import AppFadersDriver
import Darwin
import Testing

/// Apple Silicon timebase: 125/3 -> 24 MHz host ticks
private let ticks24MHz: UInt64 = 24_000_000

private func ts(_ now: UInt64, anchor: UInt64 = 1000) -> (sampleTime: Float64, hostTime: UInt64) {
  DeviceClock.timestamp(now: now, anchor: anchor, period: 48000, periodHostTicks: ticks24MHz)
}

@Suite("DeviceClock")
struct DeviceClockTests {
  // MARK: - periodHostTicks

  @Test
  func `period host ticks at 48 kHz on the Apple Silicon timebase is one second of ticks`() {
    #expect(
      DeviceClock.periodHostTicks(
        period: 48000, sampleRate: 48000, timebaseNumer: 125, timebaseDenom: 3
      ) == ticks24MHz
    )
  }

  @Test
  func `period host ticks at 44_1 kHz rounds a non-integer ticks per frame to a whole period`() {
    #expect(
      DeviceClock.periodHostTicks(
        period: 44100, sampleRate: 44100, timebaseNumer: 125, timebaseDenom: 3
      ) == ticks24MHz
    )
  }

  @Test
  func `period host ticks on a nanosecond timebase is one billion`() {
    #expect(
      DeviceClock.periodHostTicks(
        period: 48000, sampleRate: 48000, timebaseNumer: 1, timebaseDenom: 1
      ) == 1_000_000_000
    )
  }

  // MARK: - timestamp

  @Test
  func `timestamp at the anchor is sample zero at the anchor host time`() {
    #expect(ts(1000) == (0, 1000))
  }

  @Test
  func `timestamp one tick before the first period boundary stays at period zero`() {
    #expect(ts(1000 + ticks24MHz - 1) == (0, 1000))
  }

  @Test
  func `timestamp exactly at the period boundary advances one period`() {
    #expect(ts(1000 + ticks24MHz) == (48000, 1000 + ticks24MHz))
  }

  @Test
  func `timestamp one tick after the period boundary reports that boundary`() {
    #expect(ts(1000 + ticks24MHz + 1) == (48000, 1000 + ticks24MHz))
  }

  @Test
  func `timestamp with now before the anchor does not trap and reports the anchor`() {
    #expect(ts(500) == (0, 1000))
  }

  @Test
  func `timestamp after 24 hours from a large anchor stays on a period boundary`() {
    let anchor: UInt64 = 1 << 50
    let day: UInt64 = 86400
    #expect(
      ts(anchor + day * ticks24MHz + 7, anchor: anchor) == (Float64(day * 48000), anchor + day * ticks24MHz)
    )
  }

  // MARK: - instance

  @Test
  func `before start the clock returns zeros and seed 0`() {
    let clock = DeviceClock()
    #expect(clock.zeroTimeStamp(now: 123) == ZeroTimeStamp(sampleTime: 0, hostTime: 0, seed: 0))
  }

  @Test
  func `first start sets seed 1 and anchors at the given host time`() {
    let clock = DeviceClock()
    clock.start(sampleRate: 48000, hostTime: 5000)
    #expect(clock.zeroTimeStamp(now: 5000) == ZeroTimeStamp(sampleTime: 0, hostTime: 5000, seed: 1))
  }

  @Test
  func `each start bumps the seed and re-anchors`() {
    let clock = DeviceClock()
    clock.start(sampleRate: 48000, hostTime: 5000)
    clock.start(sampleRate: 48000, hostTime: 9000)
    let stamp = clock.zeroTimeStamp(now: 9000)
    #expect(stamp.seed == 2)
    #expect(stamp.hostTime == 9000)
  }

  @Test
  func `a rate change between runs uses the new period`() {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    let ticks48k = DeviceClock.periodHostTicks(
      period: 48000, sampleRate: 48000, timebaseNumer: tb.numer, timebaseDenom: tb.denom
    )
    let clock = DeviceClock()
    clock.start(sampleRate: 44100, hostTime: 1000)
    clock.start(sampleRate: 48000, hostTime: 2000)
    let stamp = clock.zeroTimeStamp(now: 2000 + ticks48k)
    #expect(stamp.sampleTime == 48000)
    #expect(stamp.hostTime == 2000 + ticks48k)
  }

  @Test(arguments: [0.0, -48000.0, Float64.nan, Float64.infinity, 1e12])
  func `start ignores an invalid sample rate and leaves the clock unstarted`(rate: Float64) {
    let clock = DeviceClock()
    clock.start(sampleRate: rate, hostTime: 5000)
    #expect(clock.zeroTimeStamp(now: 9000) == ZeroTimeStamp(sampleTime: 0, hostTime: 0, seed: 0))
  }

  // MARK: - C export

  @Test
  func `get zero timestamp writes the shared clock stamp to each out pointer`() {
    let anchor = mach_absolute_time()
    DeviceClock.shared.start(sampleRate: 48000, hostTime: anchor)
    let expectedSeed = DeviceClock.shared.zeroTimeStamp(now: anchor).seed
    var sampleTime: Float64 = -1
    var hostTime: UInt64 = .max
    var seed: UInt64 = .max
    let status = driverGetZeroTimeStamp(
      deviceID: 2, clientID: 0, outSampleTime: &sampleTime, outHostTime: &hostTime, outSeed: &seed
    )
    #expect(status == noErr)
    #expect(sampleTime == 0)
    #expect(hostTime == anchor)
    #expect(seed == expectedSeed)
  }

  @Test
  func `get zero timestamp tolerates null out pointers`() {
    #expect(
      driverGetZeroTimeStamp(
        deviceID: 2, clientID: 0, outSampleTime: nil, outHostTime: nil, outSeed: nil
      ) == noErr
    )
  }
}
