// VirtualDeviceTests.swift
// Unit tests for plug-in and device property handlers

@testable import AppFadersDriver
import CoreAudio
import Testing

private func plugInAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
  AudioObjectPropertyAddress(
    mSelector: selector,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )
}

@Suite("VirtualDevice")
struct VirtualDeviceTests {
  @Test
  func `plug-in clock device list is empty`() {
    let address = plugInAddress(kAudioPlugInPropertyClockDeviceList)
    #expect(VirtualDevice.shared.hasProperty(objectID: ObjectID.plugIn, address: address))
    #expect(
      VirtualDevice.shared.getPropertyDataSize(
        objectID: ObjectID.plugIn, address: address, qualifierSize: 0, qualifierData: nil
      ) == 0
    )
    let data = VirtualDevice.shared.getPropertyData(
      objectID: ObjectID.plugIn, address: address, maxSize: 64, qualifierSize: 0, qualifierData: nil
    )
    #expect(data?.1 == 0)
  }
}
