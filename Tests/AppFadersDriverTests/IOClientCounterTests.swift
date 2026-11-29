// IOClientCounterTests.swift
// Unit tests for StartIO/StopIO reference counting across clients

@testable import AppFadersDriver
import Testing

@Suite("IOClientCounter")
struct IOClientCounterTests {
  @Test
  func `single client start then stop is first then last`() {
    let counter = IOClientCounter()
    #expect(counter.start() == .first)
    #expect(counter.stop() == .last)
    #expect(counter.count == 0)
  }

  @Test
  func `second client start and first stop are none`() {
    let counter = IOClientCounter()
    _ = counter.start()
    #expect(counter.start() == .none)
    #expect(counter.stop() == .none)
    #expect(counter.stop() == .last)
  }

  @Test
  func `stop with no start is ignored and the next start is still first`() {
    let counter = IOClientCounter()
    #expect(counter.stop() == .ignored)
    #expect(counter.count == 0)
    #expect(counter.start() == .first)
  }
}
