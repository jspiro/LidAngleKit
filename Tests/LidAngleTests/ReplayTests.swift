import Foundation
import LidAngle
import Testing

/// Replays a recording and returns the lines `lidangle --replay FILE --events` prints. A `stop`
/// stands for `--stop`.
private func replayedEvents(_ name: String, stop: Double? = nil) throws -> String {
  let estimator = replayEstimator(stop: stop)
  let recording = try loadRecording(name)
  let start = try #require(recording.start)
  var lines = ""
  estimator.onEvent = { event in
    lines += String(format: "%7.2f  ", estimator.clock - start) + event.description + "\n"
  }
  recording.replay(into: estimator)
  return lines
}

private func savedEvents(_ name: String) throws -> String {
  try String(contentsOf: recordings.appendingPathComponent(name + ".events"), encoding: .utf8)
}

@Test(arguments: ["lap", "trip", "carry", "sleep"])
func aRecordingTheThresholdsWereTunedOnReplaysToItsSavedEvents(name: String) throws {
  #expect(try replayedEvents(name) == savedEvents(name))
}

@Test(arguments: ["pickup-adjust", "rapid-lap"])
func aRecordingOfALidTurnedOnALapReplaysToItsSavedEvents(name: String) throws {
  #expect(try replayedEvents(name, stop: 132) == savedEvents(name))
}

@Test func theHeldOutRecordingReplaysToItsSavedEvents() throws {
  let name = "heldout/desk-lap"
  #expect(try replayedEvents(name, stop: 132) == savedEvents(name))
}
