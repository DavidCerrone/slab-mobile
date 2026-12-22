import Foundation

/// Values shared with the Thingy:53 firmware. Source of truth: slab-fw `docs/spec.md`.
/// Changing any of them breaks the firmware.
enum SlabContract {
  static let defaultBeaconUUID = UUID(uuidString: "658C7A23-11C0-4355-B755-A6E2696341FA")!
  static let nightMajor: UInt16 = 1

  static let configServiceUUID = "40A10000-8BC6-4311-B8D2-D5EB570DFFBF"
  static let batteryServiceUUID = "180F"
  static let batteryLevelUUID = "2A19"

  static let advertisingIntervalRange = 100...1000

  enum Characteristic: Int, CaseIterable {
    case beaconUUID = 1
    case major
    case minor
    case measuredPower
    case txPower
    case advertisingInterval
    case firmwareVersion
    case apply

    var uuidString: String { "40A1000\(rawValue)-8BC6-4311-B8D2-D5EB570DFFBF" }
    var isReadable: Bool { self != .apply }
  }

  static func hex(minor: UInt16) -> String { String(format: "%04X", minor) }
  static func deviceName(minor: UInt16) -> String { "Slab-" + hex(minor: minor) }

  static func minor(fromDeviceName name: String) -> UInt16? {
    guard name.hasPrefix("Slab-") else { return nil }
    let digits = name.dropFirst(5)
    guard digits.count == 4, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    return UInt16(digits, radix: 16)
  }
}

/// Encoding for the Slab Config characteristics. GATT integers are little-endian; the beacon UUID
/// is in iBeacon frame order, first byte 0x65.
enum SlabConfigCodec {
  static func uint16(_ data: Data) -> UInt16? {
    guard data.count == 2 else { return nil }
    let bytes = [UInt8](data)
    return UInt16(bytes[0]) | UInt16(bytes[1]) << 8
  }

  static func data(_ value: UInt16) -> Data {
    Data([UInt8(value & 0xFF), UInt8(value >> 8)])
  }

  static func int8(_ data: Data) -> Int8? {
    guard data.count == 1, let byte = data.first else { return nil }
    return Int8(bitPattern: byte)
  }

  static func data(_ value: Int8) -> Data { Data([UInt8(bitPattern: value)]) }

  static func uuid(_ data: Data) -> UUID? {
    guard data.count == 16 else { return nil }
    let b = [UInt8](data)
    return UUID(
      uuid: (
        b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
        b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
      ))
  }
}
