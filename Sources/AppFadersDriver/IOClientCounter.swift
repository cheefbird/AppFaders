// IOClientCounter.swift
// Reference count of clients with IO running, so the device clock and passthrough start on the
// first StartIO and stop on the last StopIO. StartIO/StopIO are not real-time calls, so a Mutex
// is fine here.

import Synchronization

/// what a StartIO/StopIO call did to the client count
enum IOTransition: Equatable {
  /// 0 → 1: start device IO
  case first
  /// 1 → 0: stop device IO
  case last
  /// count changed but stays above 0
  case none
  /// StopIO with no running clients; count unchanged
  case ignored
}

final class IOClientCounter: Sendable {
  private let running = Mutex<Int>(0)

  var count: Int {
    running.withLock { $0 }
  }

  func start() -> IOTransition {
    running.withLock { count in
      count += 1
      return count == 1 ? .first : .none
    }
  }

  func stop() -> IOTransition {
    running.withLock { count in
      guard count > 0 else { return .ignored }
      count -= 1
      return count == 0 ? .last : .none
    }
  }
}
