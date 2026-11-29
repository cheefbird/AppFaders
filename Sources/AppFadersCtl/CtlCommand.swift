import Foundation

/// a parsed appfaders-ctl invocation
enum CtlCommand: Equatable {
  case set(bundleID: String, volume: Float)
  case get(bundleID: String)
  case list

  static let usage = "usage: appfaders-ctl set <bundleID> <0..1> | get <bundleID> | list"

  /// parse command-line arguments (excluding argv[0])
  static func parse(_ args: [String]) throws(CtlParseError) -> CtlCommand {
    switch args.first {
    case "set":
      guard args.count == 3 else { throw .usage }
      let raw = args[2]
      guard let volume = Float(raw), volume.isFinite, (0 ... 1).contains(volume) else {
        throw .invalidVolume(raw)
      }
      return .set(bundleID: args[1], volume: volume)
    case "get":
      guard args.count == 2 else { throw .usage }
      return .get(bundleID: args[1])
    case "list":
      guard args.count == 1 else { throw .usage }
      return .list
    default:
      throw .usage
    }
  }
}

/// argument parsing failures
enum CtlParseError: Error, Equatable {
  case usage
  case invalidVolume(String)

  var message: String {
    switch self {
    case .usage: CtlCommand.usage
    case let .invalidVolume(raw): "volume must be 0..1: \(raw)"
    }
  }
}
