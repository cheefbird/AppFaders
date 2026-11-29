// LevelMeterTests.swift
// Unit tests for the debug level meter (RMS/peak measurement and max-hold accumulation)

@testable import AppFadersDriver
import Testing

private let tolerance: Float = 1e-6

private func measure(_ samples: [Float]) -> Levels {
  samples.withUnsafeBufferPointer { buf in
    LevelMeter.measure(buf.baseAddress!, count: buf.count)
  }
}

@Suite("LevelMeter")
struct LevelMeterTests {
  // MARK: - measure

  @Test
  func `measure of zero samples is silence`() {
    var sample: Float = 0.7
    #expect(LevelMeter.measure(&sample, count: 0) == Levels(rms: 0, peak: 0))
  }

  @Test
  func `measure of a full-scale-half square wave gives rms 0.5 and peak 0.5`() {
    let levels = measure([0.5, -0.5, 0.5, -0.5])
    #expect(abs(levels.rms - 0.5) < tolerance)
    #expect(abs(levels.peak - 0.5) < tolerance)
  }

  @Test
  func `measure peak uses absolute value and rms averages squares`() {
    let levels = measure([0, 0, 0, -1.0])
    #expect(abs(levels.peak - 1.0) < tolerance)
    #expect(abs(levels.rms - 0.5) < tolerance)
  }

  // MARK: - record / drain

  @Test
  func `drain returns the max rms and max peak recorded since the last drain`() {
    let meter = LevelMeter()
    meter.record(Levels(rms: 0.1, peak: 0.2))
    meter.record(Levels(rms: 0.3, peak: 0.1))
    let drained = meter.drain()
    #expect(abs(drained.rms - 0.3) < tolerance)
    #expect(abs(drained.peak - 0.2) < tolerance)
  }

  @Test
  func `drain resets the meter to silence`() {
    let meter = LevelMeter()
    meter.record(Levels(rms: 0.4, peak: 0.9))
    _ = meter.drain()
    #expect(meter.drain() == Levels(rms: 0, peak: 0))
  }

  @Test
  func `concurrent record calls keep the true maximum`() async {
    let meter = LevelMeter()
    await withTaskGroup(of: Void.self) { group in
      for _ in 0 ..< 8 {
        group.addTask {
          for i in 0 ..< 1000 {
            meter.record(Levels(rms: Float(i) / 2000, peak: Float(i) / 1000))
          }
        }
      }
    }
    let drained = meter.drain()
    #expect(abs(drained.peak - 0.999) < tolerance)
    #expect(abs(drained.rms - 0.4995) < tolerance)
  }
}
