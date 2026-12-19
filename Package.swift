// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "LidAngleKit",
  platforms: [.macOS(.v13)],
  products: [
    .library(name: "LidAngle", targets: ["LidAngle"]),
    .executable(name: "lidangle", targets: ["LidAngleCLI"]),
  ],
  targets: [
    // The library: the estimator, the sensor reader, and recordings.
    .target(name: "LidAngle"),
    // The front end: a live view, plain lines for other programs, setup, and replay.
    .executableTarget(name: "LidAngleCLI", dependencies: ["LidAngle"]),
    .testTarget(name: "LidAngleTests", dependencies: ["LidAngle"]),
  ],
  swiftLanguageModes: [.v5]
)
