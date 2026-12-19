import Foundation
import LidAngle
import Testing

/// What the accelerometer reads when the lid sits at an angle against gravity, in degrees, with
/// no sideways tilt.
private func gravity(lidAt degrees: Double) -> Vec {
  let turned = (degrees - 90) * .pi / 180
  return Vec(0, -cos(turned), -sin(turned))
}

/// Feeds a Mac at rest for some seconds, at 100 readings a second, stepping ten times a second.
/// Returns the time it ends at.
private func rest(
  _ estimator: LidEstimator, lidAt degrees: Double, from start: Double, seconds: Double
) -> Double {
  let readings = Int(seconds * 100)
  for i in 1...readings {
    let t = start + Double(i) / 100
    estimator.accel(gravity(lidAt: degrees), at: t)
    estimator.gyro(Vec(), at: t)
    if i % 10 == 0 { estimator.step(at: t) }
  }
  return start + seconds
}

@Test func noAngleIsGivenBeforeTheFirstReading() {
  let estimator = LidEstimator()
  estimator.step(at: 0)
  #expect(estimator.angle == nil)
}

@Test func aLidAt100DegreesOnALevelBaseReads100AndIsPartlyOpen() throws {
  let estimator = LidEstimator()
  _ = rest(estimator, lidAt: 100, from: 0, seconds: 2)
  let angle = try #require(estimator.angle)
  #expect(abs(angle - 100) < 0.1)
  #expect(estimator.position == .partlyOpen)
  #expect(estimator.quality == .assumed)
}

@Test func aLidRestingShutTellsTheBasesPitch() throws {
  let estimator = LidEstimator()
  estimator.lid(closed: true, at: 0)
  // A shut lid on a base pitched 10 degrees down at the front reads -10 against gravity.
  let t = rest(estimator, lidAt: -10, from: 0, seconds: 3)
  #expect(abs(estimator.basePitch + 10) < 0.1)
  #expect(estimator.quality == .calibrated)
  #expect(estimator.position == .closed)

  estimator.lid(closed: false, at: t)
  _ = rest(estimator, lidAt: 100, from: t, seconds: 2)
  let angle = try #require(estimator.angle)
  #expect(abs(angle - 110) < 0.2)
}

@Test func aLidRestingPastItsStopMovesTheBasesPitchInstead() throws {
  var config = LidConfig()
  config.stop = 132
  config.stopKnown = true
  let estimator = LidEstimator(config: config)
  // 140 against gravity is past the stop, so the base must be pitched back by 8.
  _ = rest(estimator, lidAt: 140, from: 0, seconds: 3)
  let angle = try #require(estimator.angle)
  #expect(abs(angle - 132) < 0.1)
  #expect(abs(estimator.basePitch - 8) < 0.1)
}

@Test func aRecordingReadsBackWhatWasWritten() throws {
  let path = NSTemporaryDirectory() + "lidangle-\(UUID().uuidString).txt"
  defer { try? FileManager.default.removeItem(atPath: path) }
  let recorder = try #require(LidRecorder(path: path))
  recorder.lid(closed: true, at: 1)
  recorder.accel(Vec(0, -1, 0), at: 1.01)
  recorder.gyro(Vec(1.5, 0, -2), at: 1.01)
  recorder.wallClock(at: 2, accelReports: 1, gyroReports: 1)
  recorder.close()

  let samples = try #require(LidRecording(path: path)).samples
  #expect(samples.map(\.kind) == [.lid, .accel, .gyro])
  #expect(samples[0].value.x == 1)
  #expect(samples[1].value == Vec(0, -1, 0))
  #expect(samples[2].value == Vec(1.5, 0, -2))
  #expect(samples[2].time == 1.01)
}

@Test func aRecordingSkipsLinesThatArentReadings() {
  let text =
    "s 1.0000 134\nsleep 2 3 4\na 1.0100 0.00000 -1.00000 0.00000\n\nw 2.0000 1797652316.852 1 0\n"
  #expect(LidRecording(text: text).samples.map(\.kind) == [.accel])
}

/// Feeds a lid angle sensor's reading ten times a second for some seconds, stepping after each.
/// Returns the time it ends at.
private func measure(
  _ estimator: LidEstimator, _ degrees: Double, from start: Double, seconds: Double
) -> Double {
  for i in 1...Int(seconds * 10) {
    let t = start + Double(i) / 10
    estimator.sensor(degrees, at: t)
    estimator.step(at: t)
  }
  return start + seconds
}

@Test func aLidAngleSensorsReadingIsTheAngleEvenPastTheKnownStop() {
  var config = LidConfig()
  config.stop = 132
  config.stopKnown = true
  let estimator = LidEstimator(config: config)
  _ = measure(estimator, 134, from: 0, seconds: 1)
  #expect(estimator.angle == 134)
  #expect(estimator.quality == .measured)
  #expect(estimator.position == .openFull)
}

@Test func aLidAngleSensorGivesThePositionsTheStopAndASilence() {
  let estimator = LidEstimator()
  var events = [String]()
  estimator.onEvent = { events.append($0.description) }
  var t = measure(estimator, 1, from: 0, seconds: 1)
  t = measure(estimator, 100, from: t, seconds: 1)
  t = measure(estimator, 133, from: t, seconds: 4)
  estimator.step(at: t + 1.5)
  #expect(
    events == [
      "event closed", "event partly-open", "event open-full", "learned lid-stop 133",
      "error no-data: The sensors stopped sending.",
    ])
  #expect(estimator.angle == nil)
}

@Test func theMotionSensorsAreIgnoredOnceTheLidAngleSensorHasSpoken() {
  let estimator = LidEstimator()
  estimator.sensor(90, at: 0)
  for i in 1...200 {
    let t = Double(i) / 100
    estimator.accel(gravity(lidAt: 30), at: t)
    estimator.gyro(Vec(40, 30, 0), at: t)
    if i % 10 == 0 {
      estimator.sensor(90, at: t)
      estimator.step(at: t)
    }
  }
  #expect(estimator.angle == 90)
  #expect(estimator.problem == nil)
}
