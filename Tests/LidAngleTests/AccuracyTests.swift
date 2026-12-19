import Foundation
import LidAngle
import Testing

// The saved events don't hold the angle, so these check it where the true angle is known: with
// the Mac at rest on the desk. That desk is 0.55° off level, read off a lid resting shut on it, so
// the true hinge angle there is the lid's tilt against gravity less 0.55°.

/// A moment in a recording when the Mac rested on the desk.
struct DeskCheck: CustomTestStringConvertible {
  /// The recording's name under `recordings`.
  let recording: String
  /// The lid stop to replay with, as `--stop` gives it. Nil leaves the stop to be learned.
  var stop: Double?
  /// Seconds into the recording.
  let at: Double
  /// The true hinge angle, in degrees.
  let truth: Double
  /// How far from the truth the estimate may be, in degrees.
  var within = 1.0
  /// What the Mac went through before it.
  let after: String

  var testDescription: String { "\(recording) at \(at) s, after \(after)" }
}

/// A check in the held-out run, which was recorded with the lid stop saved as 132.
private func heldOut(
  _ at: Double, _ truth: Double, within: Double = 1, after: String
) -> DeskCheck {
  DeskCheck(
    recording: "heldout/desk-lap", stop: 132, at: at, truth: truth, within: within, after: after)
}

private let heldOutChecks = [
  heldOut(11, 118.55, after: "the start, with the base taken to be level"),
  heldOut(60.5, 121.35, after: "lid closed on the desk, a sleep, lid opened"),
  heldOut(125.4, 111.75, after: "a lap, typing, lid to its stop and back, return to the desk"),
  heldOut(150, 111.75, after: "front edge lifted and set down"),
  heldOut(164.6, 112.05, after: "picked up quickly, held in the air, put down"),
  // A lap gives under the lid's weight, so a base pitch read off a lid shut on a lap is about a
  // degree out once the lid is open. This is that error, kept from growing.
  heldOut(
    281.8, 117.65, within: 1.5,
    after: "a lap, lid to its stop, closed and opened there, return to the desk"),
  heldOut(295.8, 131.65, after: "lid opened to its stop"),
  heldOut(311.4, 63.05, after: "lid lowered to 63 degrees"),
  heldOut(325.2, 116.65, after: "lid opened to 117 degrees"),
]

private let tunedChecks = [
  DeskCheck(recording: "lap", at: 77, truth: 11.25, after: "a lap, lid moves, a move to the desk"),
  DeskCheck(recording: "carry", at: 93, truth: 131.45, after: "a lap, a move, lid to its stop"),
  DeskCheck(recording: "carry", at: 102, truth: 33.55, after: "lid lowered from its stop"),
  DeskCheck(recording: "trip", at: 22, truth: 131.55, after: "lid closed and opened to its stop"),
  DeskCheck(recording: "trip", at: 68, truth: 131.55, after: "lid closed and opened three times"),
]

/// The estimate a replay gives some seconds into a recording. Nil when it gives no angle then.
private func replayedAngle(_ check: DeskCheck) throws -> Double? {
  let estimator = replayEstimator(stop: check.stop)
  let recording = try loadRecording(check.recording)
  let start = try #require(recording.start)
  var angle: Double?
  var taken = false
  recording.replay(into: estimator) { t in
    guard !taken, t >= start + check.at else { return }
    angle = estimator.angle
    taken = true
  }
  return angle
}

private func expectNearTheTruth(_ check: DeskCheck) throws {
  let angle = try #require(try replayedAngle(check))
  #expect(abs(angle - check.truth) <= check.within)
}

@Test(arguments: heldOutChecks)
func theHeldOutEstimateIsNearTheTrueAngleOnTheDesk(check: DeskCheck) throws {
  try expectNearTheTruth(check)
}

@Test(arguments: tunedChecks)
func aTunedRecordingsEstimateIsNearTheTrueAngleOnTheDesk(check: DeskCheck) throws {
  try expectNearTheTruth(check)
}
