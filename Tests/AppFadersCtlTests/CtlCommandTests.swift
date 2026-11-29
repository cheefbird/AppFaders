// CtlCommandTests.swift
// Unit tests for appfaders-ctl argument parsing

@testable import AppFadersCtl
import Testing

@Suite("CtlCommand")
struct CtlCommandTests {
  @Test("parses set with bundle ID and volume")
  func parseSet() throws {
    #expect(try CtlCommand.parse(["set", "com.apple.Music", "0.5"]) == .set(bundleID: "com.apple.Music", volume: 0.5))
  }

  @Test("parses set at the 0 and 1 boundaries")
  func parseSetBoundaries() throws {
    #expect(try CtlCommand.parse(["set", "x", "0"]) == .set(bundleID: "x", volume: 0))
    #expect(try CtlCommand.parse(["set", "x", "1"]) == .set(bundleID: "x", volume: 1))
  }

  @Test("parses get with bundle ID")
  func parseGet() throws {
    #expect(try CtlCommand.parse(["get", "com.apple.Music"]) == .get(bundleID: "com.apple.Music"))
  }

  @Test("parses list")
  func parseList() throws {
    #expect(try CtlCommand.parse(["list"]) == .list)
  }

  @Test("throws usage for empty, incomplete, extra, or unknown args")
  func usageErrors() {
    #expect(throws: CtlParseError.usage) { try CtlCommand.parse([]) }
    #expect(throws: CtlParseError.usage) { try CtlCommand.parse(["set", "com.apple.Music"]) }
    #expect(throws: CtlParseError.usage) { try CtlCommand.parse(["get"]) }
    #expect(throws: CtlParseError.usage) { try CtlCommand.parse(["list", "extra"]) }
    #expect(throws: CtlParseError.usage) { try CtlCommand.parse(["bogus"]) }
  }

  @Test("throws invalidVolume for out-of-range or non-numeric volume")
  func invalidVolume() {
    #expect(throws: CtlParseError.invalidVolume("1.5")) { try CtlCommand.parse(["set", "x", "1.5"]) }
    #expect(throws: CtlParseError.invalidVolume("loud")) { try CtlCommand.parse(["set", "x", "loud"]) }
    #expect(throws: CtlParseError.invalidVolume("-0.1")) { try CtlCommand.parse(["set", "x", "-0.1"]) }
    #expect(throws: CtlParseError.invalidVolume("nan")) { try CtlCommand.parse(["set", "x", "nan"]) }
  }
}
