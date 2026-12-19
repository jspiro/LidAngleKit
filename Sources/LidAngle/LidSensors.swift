import Foundation
import IOKit
import IOKit.hid

// LidSensors reads the accelerometer and gyroscope in a MacBook's lid, and the lid sensor's open or
// closed state. It hands each reading to a closure with the sensor's own timestamp, in seconds.
//
// The motion sensors are AppleSPUHIDDevice services on vendor usage page 0xFF00: usage 3 is the
// accelerometer, usage 9 the gyroscope. They send nothing until someone asks for a report rate.
//
// The rate is asked for through the HID event system. It keeps one request per client and runs the
// sensors at the fastest, so two apps don't fight over the rate, and it drops a client's request
// when the client quits or crashes, so nothing is left running. The call that makes such a client
// isn't in the public headers, so it is looked up by name. If it is missing, the rate is set
// straight on the AppleSPUHIDDriver services instead. Those settings belong to the whole Mac,
// can't be read back, and outlive a crash.

/// Why the motion sensors can't be read.
public enum SensorFailure: Error {
  case cantOpen
  case noAccelerometer
  case refused

  /// What to tell a person, as a sentence without its first capital.
  public var message: String {
    switch self {
    case .cantOpen: return "can't open the motion sensors. Nothing was changed."
    case .noAccelerometer: return "this Mac has no SPU accelerometer. Nothing was changed."
    case .refused: return "the motion sensors refused to start. Try again with sudo."
    }
  }
}

// C callbacks can't capture anything, so they find the reader here.
private weak var reader: LidSensors?

private let onReport: IOHIDReportWithTimeStampCallback = {
  context, _, _, _, _, report, length, stamp in
  reader?.deliver(usage: Int(bitPattern: context), report: report, length: length, stamp: stamp)
}

private let onPower: IOServiceInterestCallback = { _, _, type, argument in
  // kIOPMMessageClamshellStateChange. Bit 0 of the argument is the closed state.
  guard type == 0xE003_4100 else { return }
  reader?.deliverLid(closed: UInt(bitPattern: argument) & 1 == 1)
}

/// Reads the lid's accelerometer, gyroscope and lid sensor. Readings arrive on the run loop
/// that called `open()`.
public final class LidSensors {
  /// Called with each accelerometer reading, in g, and the sensor's time in seconds.
  public var onAccel: (Vec, Double) -> Void = { _, _ in }
  /// Called with each gyroscope reading, in degrees a second, and the sensor's time in seconds.
  public var onGyro: (Vec, Double) -> Void = { _, _ in }
  /// Called when the lid sensor changes, with true for closed, and the time in seconds.
  public var onLid: (Bool, Double) -> Void = { _, _ in }
  /// Accelerometer reports received so far.
  public private(set) var accelReports = 0
  /// Gyroscope reports received so far.
  public private(set) var gyroReports = 0

  /// True when the rate was asked for through the HID event system. False when it had to be
  /// set on the drivers, which other apps then share and a crash leaves behind.
  public private(set) var shared = false

  private let keys = ["SensorPropertyReportingState", "SensorPropertyPowerState", "ReportInterval"]
  private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
  private let rootDomain = IOServiceGetMatchingService(
    kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
  private var drivers = [io_service_t]()
  private var eventSystem: IOHIDEventSystemClient?
  private var services = [IOHIDServiceClient]()
  private var setDrivers = false
  private var rate = 100
  private var seen = 0
  private var watchdog: DispatchSourceTimer?
  private var timebase = mach_timebase_info_data_t()
  private var notifier: io_object_t = 0

  public init() { mach_timebase_info(&timebase) }

  /// The sensors' clock now, in seconds. It stands still while the Mac sleeps.
  public func now() -> Double { seconds(mach_absolute_time()) }

  /// True when the lid sensor says the lid is closed.
  public var lidClosed: Bool {
    let value = IORegistryEntryCreateCFProperty(
      rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? Bool) ?? false
  }

  /// Finds the sensors and listens for the lid. Nothing is switched on yet.
  public func open() throws {
    reader = self
    let wanted = [3, 9].map {
      [kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: $0, kIOHIDTransportKey: "SPU"]
        as [String: Any]
    }
    IOHIDManagerSetDeviceMatchingMultiple(manager, wanted as CFArray)
    IOHIDManagerScheduleWithRunLoop(
      manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
    guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { throw SensorFailure.cantOpen }
    let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
    let usages = devices.map {
      IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsageKey as CFString) as? Int ?? 0
    }
    drivers = LidSensors.motionDrivers()
    guard usages.contains(3), !drivers.isEmpty else { throw SensorFailure.noAccelerometer }
    for (device, usage) in zip(devices, usages) {
      let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
      IOHIDDeviceRegisterInputReportWithTimeStampCallback(
        device, buffer, 64, onReport, UnsafeMutableRawPointer(bitPattern: usage))
    }
    connectToEventSystem()
    listenForLid()
  }

  /// Asks for a number of reports a second, and returns false when the sensors refuse. Another
  /// app may be asking for more, so the reports can come faster than this. Go by their
  /// timestamps. Call it again to change the rate.
  public func start(rate wanted: Int) -> Bool {
    rate = wanted
    let interval = 1_000_000 / wanted
    watch()
    shared = !services.isEmpty && services.allSatisfy { ask($0, interval) }
    if shared { return true }
    setDrivers = true
    return drivers.map { set($0, [1, 1, interval]) }.allSatisfy { $0 }
  }

  // Another app can switch the sensors off, and a sleep can too. So the stream is checked about
  // twice a second, and asked for again when no report has come since the last check.
  private func watch() {
    guard watchdog == nil else { return }
    let timer = DispatchSource.makeTimerSource(queue: .main)
    let period = max(0.5, 3 / Double(rate))
    timer.schedule(deadline: .now() + period, repeating: period)
    timer.setEventHandler { [weak self] in self?.keepStreaming() }
    timer.resume()
    watchdog = timer
  }

  private func keepStreaming() {
    if accelReports == seen {
      // The event system passes a request on only when it changes.
      for service in services { _ = ask(service, 0) }
      _ = start(rate: rate)
    }
    seen = accelReports
  }

  /// Takes the request back. If the drivers had to be set directly, switches them off.
  public func stop() {
    watchdog?.cancel()
    watchdog = nil
    for service in services { _ = ask(service, 0) }
    if setDrivers { for driver in drivers { _ = set(driver, [0, 0, 0]) } }
  }

  private func ask(_ service: IOHIDServiceClient, _ interval: Int) -> Bool {
    IOHIDServiceClientSetProperty(service, "ReportInterval" as CFString, interval as CFNumber)
  }

  private func connectToEventSystem() {
    typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
    let anywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let symbol = dlsym(anywhere, "IOHIDEventSystemClientCreate") else { return }
    guard
      let client = unsafeBitCast(symbol, to: Create.self)(kCFAllocatorDefault)?.takeRetainedValue()
    else { return }
    let all = (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient]) ?? []
    eventSystem = client
    services = all.filter {
      IOHIDServiceClientConformsTo($0, 0xFF00, 3) != 0
        || IOHIDServiceClientConformsTo($0, 0xFF00, 9) != 0
    }
  }

  fileprivate func deliver(
    usage: Int, report: UnsafeMutablePointer<UInt8>, length: Int, stamp: UInt64
  ) {
    // A report is 22 bytes. x, y and z are little-endian 32-bit integers at byte 6, in 1/65536
    // units.
    guard length == 22 else { return }
    var raw = [Int32](repeating: 0, count: 3)
    memcpy(&raw, report + 6, 12)
    let v =
      Vec(
        Double(Int32(littleEndian: raw[0])), Double(Int32(littleEndian: raw[1])),
        Double(Int32(littleEndian: raw[2]))) / 65536
    if usage == 3 {
      accelReports += 1
      onAccel(v, seconds(stamp))
    } else {
      gyroReports += 1
      onGyro(v, seconds(stamp))
    }
  }

  fileprivate func deliverLid(closed: Bool) { onLid(closed, now()) }

  private func seconds(_ ticks: UInt64) -> Double {
    Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e9
  }

  private func listenForLid() {
    let port = IONotificationPortCreate(kIOMainPortDefault)
    CFRunLoopAddSource(
      CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
      .defaultMode)
    IOServiceAddInterestNotification(port, rootDomain, kIOGeneralInterest, onPower, nil, &notifier)
  }

  /// Which motion sensors this Mac has. It reads the registry and switches nothing on.
  public static func present() -> (accelerometer: Bool, gyroscope: Bool) {
    let usages = motionDrivers().map { intProperty($0, "PrimaryUsage") }
    return (usages.contains(3), usages.contains(9))
  }

  private static func intProperty(_ service: io_service_t, _ key: String) -> Int? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? Int
  }

  private static func motionDrivers() -> [io_service_t] {
    var iterator: io_iterator_t = 0
    IOServiceGetMatchingServices(
      kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"), &iterator)
    var out = [io_service_t]()
    while case let service = IOIteratorNext(iterator), service != 0 {
      let motion =
        intProperty(service, "PrimaryUsagePage") == 0xFF00
        && [3, 9].contains(intProperty(service, "PrimaryUsage") ?? 0)
      if motion { out.append(service) }
    }
    return out
  }

  private func set(_ service: io_service_t, _ values: [Int]) -> Bool {
    var ok = true
    for (key, value) in zip(keys, values) {
      ok =
        IORegistryEntrySetCFProperty(service, key as CFString, value as CFNumber) == KERN_SUCCESS
        && ok
    }
    return ok
  }
}
