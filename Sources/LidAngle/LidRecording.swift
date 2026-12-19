import Foundation

// A recording is every sensor reading of a session, one line each, so the same movements can be
// run through the estimator again after it changes:
//
//   a SECONDS X Y Z             an accelerometer reading, in g
//   g SECONDS X Y Z             a gyroscope reading, in degrees a second
//   l SECONDS CLOSED            the lid sensor, 1 for closed and 0 for open
//   w SECONDS EPOCH ACCEL GYRO  once a second: the wall clock, and the reports counted so far
//
// SECONDS is the sensors' own clock, which stands still while the Mac sleeps. The w lines are
// what show a sleep. A replay skips them.

/// One reading in a recording.
public struct LidSample {
  /// Which sensor a reading came from. The raw value is the letter that starts its line.
  public enum Kind: Character {
    case accel = "a"
    case gyro = "g"
    case lid = "l"
  }

  /// The sensors' clock when the reading was taken, in seconds.
  public let time: Double
  public let kind: Kind
  /// The reading: g for the accelerometer, degrees a second for the gyroscope. For the lid
  /// sensor, x is 1 when the lid is closed.
  public let value: Vec
}

/// A recording read back, ready to replay.
public struct LidRecording {
  /// The readings in time order. Readings with the same time keep the file's order.
  public let samples: [LidSample]

  /// Reads a recording from its text. Lines that aren't readings are skipped.
  public init(text: String) {
    let read = text.split(separator: "\n").compactMap(LidRecording.sample)
    samples = read.enumerated()
      .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
      .map { $0.element }
  }

  /// Reads a recording from a file. Nil when the file can't be read.
  public init?(path: String) {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    self.init(text: text)
  }

  /// The time of the first reading, or nil when there are none.
  public var start: Double? { samples.first?.time }

  /// Runs every reading through an estimator, stepping it ten times a second as a live session
  /// does. `afterStep` is called after each step with the step's time.
  public func replay(into estimator: LidEstimator, afterStep: (Double) -> Void = { _ in }) {
    guard let start else { return }
    var nextStep = start + 0.1
    for sample in samples {
      while sample.time >= nextStep {
        estimator.step(at: nextStep)
        afterStep(nextStep)
        nextStep += 0.1
      }
      feed(sample, to: estimator)
    }
  }

  private func feed(_ sample: LidSample, to estimator: LidEstimator) {
    switch sample.kind {
    case .accel: estimator.accel(sample.value, at: sample.time)
    case .gyro: estimator.gyro(sample.value, at: sample.time)
    case .lid: estimator.lid(closed: sample.value.x == 1, at: sample.time)
    }
  }

  private static func sample(_ line: Substring) -> LidSample? {
    let parts = line.split(separator: " ")
    guard parts.count >= 3, parts[0].count == 1, let letter = parts[0].first,
      let kind = LidSample.Kind(rawValue: letter), let time = Double(parts[1])
    else { return nil }
    let numbers = parts.dropFirst(2).compactMap { Double($0) } + [0, 0, 0]
    return LidSample(time: time, kind: kind, value: Vec(numbers[0], numbers[1], numbers[2]))
  }
}

/// Writes a recording while a session runs.
public final class LidRecorder {
  private var file: UnsafeMutablePointer<FILE>?

  /// Starts a recording at a path, replacing any file there. Nil when the file can't be
  /// written.
  public init?(path: String) {
    guard let file = fopen(path, "w") else { return nil }
    self.file = file
  }

  /// Writes an accelerometer reading, in g.
  public func accel(_ reading: Vec, at t: Double) { write("a", reading, t) }

  /// Writes a gyroscope reading, in degrees a second.
  public func gyro(_ reading: Vec, at t: Double) { write("g", reading, t) }

  /// Writes the lid sensor's state.
  public func lid(closed: Bool, at t: Double) {
    guard let file else { return }
    fputs(String(format: "l %.4f %d\n", t, closed ? 1 : 0), file)
    fflush(file)
  }

  /// Writes the line that ties the sensors' clock to the wall clock. Write one about once a
  /// second, with the reports counted so far, so a sleep shows up as a jump in the wall clock.
  public func wallClock(at t: Double, accelReports: Int, gyroReports: Int) {
    guard let file else { return }
    let epoch = Date().timeIntervalSince1970
    fputs(String(format: "w %.4f %.3f %d %d\n", t, epoch, accelReports, gyroReports), file)
    fflush(file)
  }

  /// Finishes the file. Later writes do nothing.
  public func close() {
    if let file { fclose(file) }
    file = nil
  }

  private func write(_ kind: String, _ reading: Vec, _ t: Double) {
    guard let file else { return }
    fputs(kind + String(format: " %.4f %.5f %.5f %.5f\n", t, reading.x, reading.y, reading.z), file)
  }
}
