import Synchronization

/// RMS and peak level of a block of samples (linear, 0...1 for in-range audio)
struct Levels: Equatable {
  var rms: Float
  var peak: Float
}

/// debug level meter - accumulates the max RMS/peak seen since the last drain
/// record() is real-time safe (lock-free, no allocation) so it can run on an IO thread;
/// drain() is meant for a non-RT reader such as a logging timer
final class LevelMeter: Sendable {
  // Float bit patterns stored atomically; levels are non-negative
  private let maxRMSBits = Atomic<UInt32>(0)
  private let maxPeakBits = Atomic<UInt32>(0)

  /// measure RMS and absolute peak of `count` interleaved samples
  static func measure(_ samples: UnsafePointer<Float>, count: Int) -> Levels {
    guard count > 0 else { return Levels(rms: 0, peak: 0) }

    var sumSquares: Float = 0
    var peak: Float = 0
    for i in 0 ..< count {
      let sample = samples[i]
      sumSquares += sample * sample
      peak = max(peak, abs(sample))
    }
    return Levels(rms: (sumSquares / Float(count)).squareRoot(), peak: peak)
  }

  /// fold a measurement into the running maxima (real-time safe)
  func record(_ levels: Levels) {
    Self.storeMax(levels.rms, into: maxRMSBits)
    Self.storeMax(levels.peak, into: maxPeakBits)
  }

  /// return the maxima since the last drain and reset them to zero
  func drain() -> Levels {
    Levels(
      rms: Float(bitPattern: maxRMSBits.exchange(0, ordering: .relaxed)),
      peak: Float(bitPattern: maxPeakBits.exchange(0, ordering: .relaxed))
    )
  }

  private static func storeMax(_ value: Float, into bits: borrowing Atomic<UInt32>) {
    var current = bits.load(ordering: .relaxed)
    while value > Float(bitPattern: current) {
      let (exchanged, original) = bits.compareExchange(
        expected: current,
        desired: value.bitPattern,
        ordering: .relaxed
      )
      if exchanged {
        return
      }
      current = original
    }
  }
}
