// PassthroughEngineTests.swift
// Unit tests for routing HAL IO operations into the passthrough engine

@testable import AppFadersDriver
import CoreAudio
import Testing

/// kAudioServerPlugInIOOperationWriteMix from AudioServerPlugIn.h ('rite'); not bridged to Swift
private let sdkWriteMix: UInt32 = 0x7269_7465

@Suite("PassthroughEngine")
struct PassthroughEngineTests {
  #if DEBUG
    @Test
    func `do IO operation routes the SDK WriteMix operation into the passthrough engine`() {
      var samples = [Float](repeating: 0.25, count: 64) // 32 stereo frames
      let before = PassthroughEngine.shared.writeMixFrames.load(ordering: .relaxed)
      let status = samples.withUnsafeMutableBytes { buffer in
        driverDoIOOperation(
          deviceID: 2, streamID: 3, clientID: 1, operationID: sdkWriteMix,
          ioBufferFrameSize: 32, ioMainBuffer: buffer.baseAddress, ioSecondaryBuffer: nil
        )
      }
      #expect(status == noErr)
      #expect(PassthroughEngine.shared.writeMixFrames.load(ordering: .relaxed) - before == 32)
    }
  #endif
}
