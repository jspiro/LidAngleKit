import Foundation
import IOKit.hid

// LidAngleSensor reads the hinge angle from the sensor some MacBooks have for it: a HID device on
// the Sensor usage page (0x20), usage 0x8A. It sends nothing on its own. Each reading is asked
// for as feature report 1, which answers with the report's number and then the angle in whole
// degrees, as a little-endian 16-bit integer.
//
// A Mac with this sensor needs no estimate. The Mac17,11 the estimator was written on has none.

/// Reads the lid angle sensor, on a Mac that has one.
public final class LidAngleSensor {
  private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
  private let device: IOHIDDevice

  /// Finds and opens the sensor. Nil when this Mac has none, or it gives no reading.
  public init?() {
    let wanted: [String: Any] = [
      kIOHIDVendorIDKey: 0x05AC, kIOHIDDeviceUsagePageKey: 0x20, kIOHIDDeviceUsageKey: 0x8A,
    ]
    IOHIDManagerSetDeviceMatching(manager, wanted as CFDictionary)
    guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
    let found = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
    guard let device = found.first(where: { LidAngleSensor.read(from: $0) != nil }) else {
      return nil
    }
    self.device = device
  }

  deinit { IOHIDManagerClose(manager, 0) }

  /// The hinge angle now, in whole degrees. Nil when the sensor doesn't answer.
  public func read() -> Double? { LidAngleSensor.read(from: device) }

  private static func read(from device: IOHIDDevice) -> Double? {
    var report = [UInt8](repeating: 0, count: 8)
    var length = report.count
    let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &length)
    guard result == kIOReturnSuccess else { return nil }
    return degrees(in: Array(report.prefix(length)))
  }

  /// The angle in a feature report: the report's number, then whole degrees as a little-endian
  /// 16-bit integer. Nil when the report is too short, or says more than a full turn.
  static func degrees(in report: [UInt8]) -> Double? {
    guard report.count >= 3 else { return nil }
    let degrees = Double(UInt16(report[2]) << 8 | UInt16(report[1]))
    return degrees <= 360 ? degrees : nil
  }
}
