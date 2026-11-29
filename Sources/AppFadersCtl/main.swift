// appfaders-ctl — debug CLI for the AppFaders helper's volume store
//
//   appfaders-ctl set <bundleID> <0..1>
//   appfaders-ctl get <bundleID>
//   appfaders-ctl list
//
// exit: 0 success, 1 runtime error (helper unreachable, XPC failure), 2 usage error

import AppFadersCore
import Foundation

private let timeoutSeconds = 5.0

private func printError(_ message: String) {
  FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func format(_ bundleID: String, _ volume: Float) -> String {
  String(format: "%@ = %.2f", bundleID, volume)
}

let command: CtlCommand
do {
  command = try CtlCommand.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
  printError(error.message)
  exit(2)
}

// DriverBridge's XPC calls never resume if the helper's Mach service is missing
// (the proxy error handler only logs), so a watchdog bounds every invocation.
DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds) {
  printError("helper not running (no reply after \(Int(timeoutSeconds))s)")
  exit(1)
}

let bridge = DriverBridge()
do {
  try await bridge.connect()
  switch command {
  case let .set(bundleID, volume):
    try await bridge.setAppVolume(bundleID: bundleID, volume: volume)
    print(format(bundleID, volume))
  case let .get(bundleID):
    try await print(format(bundleID, bridge.getAppVolume(bundleID: bundleID)))
  case .list:
    let volumes = try await bridge.getAllVolumes()
    if volumes.isEmpty {
      print("(no volumes set)")
    } else {
      for bundleID in volumes.keys.sorted() {
        print(format(bundleID, volumes[bundleID]!))
      }
    }
  }
  bridge.disconnect()
  exit(0)
} catch DriverError.helperNotRunning {
  printError("helper not running")
  exit(1)
} catch {
  printError(error.localizedDescription)
  exit(1)
}
