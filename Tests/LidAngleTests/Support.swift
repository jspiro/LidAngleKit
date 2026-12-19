import Foundation
import LidAngle
import Testing

/// The repository's `recordings` folder.
let recordings = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("recordings")

/// Reads a recording by its name under `recordings`, without the `.txt`.
func loadRecording(_ name: String) throws -> LidRecording {
  try #require(LidRecording(path: recordings.appendingPathComponent(name + ".txt").path))
}

/// An estimator set up as `lidangle --replay` sets one up. A `stop` stands for `--stop`.
func replayEstimator(stop: Double? = nil) -> LidEstimator {
  var config = LidConfig()
  if let stop {
    config.stop = stop
    config.stopKnown = true
    config.stopFixed = true
  }
  return LidEstimator(config: config)
}
