import Foundation
import IOKit

// LidSupport says what a Mac can tell about its lid angle, and where the answer comes from.
//
// Two things give a lid angle. Some MacBooks have a lid angle sensor, and that is always used when
// it is there. Others have an accelerometer and a gyroscope in the lid, and the angle is estimated
// from those. An accelerometer in the base can't show the lid's tilt, so there the estimate means
// nothing. Where the accelerometer sits can't be read from the Mac, so it is listed here for the
// models that were checked.

/// Where a MacBook's accelerometer sits.
public enum AccelerometerPlacement: String {
  /// It turns with the lid, so the lid's tilt can be read from it.
  case lid
  /// It lies in the base and never turns with the lid.
  case base
  /// The Mac has one, and this model wasn't checked.
  case unknown
  /// The Mac has none.
  case none
}

/// What gives the lid angle.
public enum LidAngleSource: String {
  /// The Mac's own lid angle sensor, in whole degrees.
  case sensor
  /// The estimate from the accelerometer and gyroscope in the lid.
  case estimate
}

/// What was found on a model that was checked.
public struct LidModel: Equatable {
  /// The name Apple sells it under.
  public let name: String
  /// True when it has a lid angle sensor.
  public let angleSensor: Bool
  /// Where its accelerometer sits.
  public let accelerometer: AccelerometerPlacement
}

/// What a Mac can tell about its lid angle.
public struct LidSupport: Equatable {
  /// The models that were checked, by model identifier.
  public static let checked: [String: LidModel] = [
    "Mac17,11": LidModel(
      name: "MacBook Pro (14-inch, PROLED XDR display, M5 Max, 2026)", angleSensor: false,
      accelerometer: .lid),
    "MacBookPro18,4": LidModel(
      name: "MacBook Pro (14-inch, M1 Max, 2021)", angleSensor: true, accelerometer: .base),
  ]

  /// The model identifier, such as `Mac17,11`.
  public let model: String
  /// True when the Mac has a lid angle sensor that answers.
  public let angleSensor: Bool
  /// Where the accelerometer sits: `unknown` on a model that wasn't checked, `none` without one.
  public let accelerometer: AccelerometerPlacement
  /// True when the Mac has a gyroscope. Without one the estimate still runs, and can't tell a lid
  /// being turned from a Mac being moved.
  public let gyroscope: Bool

  /// Describes a Mac from what was found on it. The accelerometer's place comes from `checked`.
  public init(model: String, angleSensor: Bool, accelerometer: Bool, gyroscope: Bool) {
    self.model = model
    self.angleSensor = angleSensor
    self.gyroscope = gyroscope
    let listed = LidSupport.checked[model]?.accelerometer
    self.accelerometer = accelerometer ? listed ?? .unknown : .none
  }

  /// Describes this Mac. It looks for the sensors and switches nothing on.
  public static func current() -> LidSupport {
    let motion = LidSensors.present()
    return LidSupport(
      model: modelIdentifier(), angleSensor: LidAngleSensor() != nil,
      accelerometer: motion.accelerometer, gyroscope: motion.gyroscope)
  }

  /// What gives the angle on this Mac: the lid angle sensor when there is one, or else the
  /// estimate when the accelerometer isn't known to be in the base. Nil when nothing can.
  public var source: LidAngleSource? {
    if angleSensor { return .sensor }
    return accelerometer == .lid || accelerometer == .unknown ? .estimate : nil
  }

  /// True when `source` was seen to work on this model. An estimate on a model that wasn't
  /// checked may mean nothing, because its accelerometer may be in the base.
  public var isChecked: Bool {
    switch source {
    case .sensor: return true
    case .estimate: return accelerometer == .lid
    case nil: return false
    }
  }

  /// The same facts as lines of text, one `name value` pair each.
  public var lines: [String] {
    [
      "model " + model,
      "lid-angle-sensor " + (angleSensor ? "yes" : "no"),
      "accelerometer " + accelerometer.rawValue,
      "gyroscope " + (gyroscope ? "yes" : "no"),
      "angle-from " + (source?.rawValue ?? "nothing"),
      "checked " + (isChecked ? "yes" : "no"),
    ]
  }

  /// This Mac's model identifier, such as `Mac17,11`.
  public static func modelIdentifier() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var buffer = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("hw.model", &buffer, &size, nil, 0)
    return String(cString: buffer)
  }
}
