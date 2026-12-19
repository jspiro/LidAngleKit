import Foundation
import LidAngle
import Testing

// Two recordings of a lid turned by hand on a lap, from a Mac17,11 with its lid stop saved as 132.
// Neither ends on the desk, so the truth they are held to is the lid's stop.

/// Replays a recording with the stop at 132. Returns the estimator as the recording leaves it, the
/// events it reported, and the angle it gave 20 seconds in, before anything was moved.
private func replayed(
  _ name: String
) throws -> (estimator: LidEstimator, events: [String], before: Double?) {
  let estimator = replayEstimator(stop: 132)
  var events = [String]()
  estimator.onEvent = { events.append($0.description) }
  let recording = try loadRecording(name)
  let start = try #require(recording.start)
  var before: Double?
  recording.replay(into: estimator) { t in
    if t < start + 20 { before = estimator.angle }
  }
  return (estimator, events, before)
}

// pickup-adjust: at rest on the desk with the lid at 112°, picked up, set on a lap, and the lid
// pushed to its stop half a second after the Mac lands.
@Test func aLidOpenedToItsStopRightAfterAPickUpIsSeenOnceTheMacSettles() throws {
  let run = try replayed("pickup-adjust")
  let angle = try #require(run.estimator.angle)
  #expect(abs(angle - 132) <= 1.5)
  #expect(run.events.last == "event open-full")
}

// rapid-lap: on a lap with the lid at its stop, then lowered to about 10° and opened again three
// times in six seconds.
@Test func quickSwingsOfTheLidOnALapRaiseNoErrorAndComeBackToTheSameAngle() throws {
  let run = try replayed("rapid-lap")
  let before = try #require(run.before)
  let after = try #require(run.estimator.angle)
  #expect(run.events.allSatisfy { $0.hasPrefix("event ") })
  #expect(abs(after - before) <= 0.5)
}
