# LidAngleKit

[![CI](https://github.com/jspiro/LidAngleKit/actions/workflows/ci.yml/badge.svg)](https://github.com/jspiro/LidAngleKit/actions/workflows/ci.yml)

A MacBook's lid angle, in Swift. It reads the lid angle sensor on a Mac that has one, and estimates
the angle from the accelerometer and gyroscope in the lid on a Mac that doesn't.

<img src="docs/live-view.png" width="560"
  alt="The lidangle live view: the angle, a bar from 0 to 135 degrees, a side view, and events">

`swift run lidangle` shows the angle live, on a Mac17,11 here.

## Why

Many MacBooks have a lid angle sensor, and tools such as
[LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) read it. The 2026 MacBook Pro with
the PROLED XDR display seems to be the first without one. There macOS only says open or closed, so
an app that needs the angle has nothing to read.

That Mac has an accelerometer and a gyroscope in its lid. LidAngleKit works the angle out from
them, and gives an app one interface for both kinds of Mac.

## Status

A beta, `0.1.0-beta.1`. It is a working prototype, checked on one Mac of each kind:

| Model | Lid angle sensor | The angle comes from |
|---|---|---|
| Mac17,11: MacBook Pro (14-inch, PROLED XDR display, M5 Max, 2026) | No | The estimate |
| MacBookPro18,4: MacBook Pro (14-inch, M1 Max, 2021) | Yes | The sensor |

- The sensor is always used when there is one.
- The estimate needs the accelerometer to be in the lid. On the MacBookPro18,4 it is in the base. On
  a model that wasn't checked, nobody knows, and `lidangle --support` says so.
- At rest, the estimate was within half a degree in seven checks out of eight, in a run it had never
  seen. It needs the lid shut or fully opened once to get there.
- It is wrong in known cases, such as a lid adjusted while the Mac is being set down. See [Accuracy
  and limits](docs/limits.md) and the [issues](https://github.com/jspiro/LidAngleKit/issues).
- It reads undocumented sensors, through one call that isn't in Apple's public headers.

## Try it

It needs macOS 13 or later and Swift 6 (Xcode 16 or later).

```sh
git clone https://github.com/jspiro/LidAngleKit.git
cd LidAngleKit
swift run lidangle             # live view, q quits
swift run lidangle | cat       # events and one angle a second, as plain lines
swift run lidangle --support   # what this Mac has, and where its angle comes from
swift run lidangle --help
```

## Use it in an app

```swift
dependencies: [
  .package(url: "https://github.com/jspiro/LidAngleKit.git", from: "0.1.0-beta.1")
]
```

```swift
import LidAngle

let estimator = LidEstimator()
estimator.onEvent = { print($0) }  // "event open-full", "error base-moving: …", "ok"

let sensors = LidSensors()
try sensors.open()
sensors.onAccel = { g, t in estimator.accel(g, at: t) }
sensors.onGyro = { rate, t in estimator.gyro(rate, at: t) }
sensors.onLid = { closed, t in estimator.lid(closed: closed, at: t) }
_ = sensors.start(rate: 100)

// About ten times a second, on the same run loop:
estimator.step(at: sensors.now())
if let angle = estimator.angle { print(angle) }  // nil while an error stands
```

On a Mac with a lid angle sensor, pass `LidAngleSensor().read()` to `estimator.sensor(_:at:)`
instead. `LidSupport.current().source` says which one a Mac needs. [Using it](docs/usage.md) has
both in full, with the events, the errors and the settings.

## More

- [Using it](docs/usage.md): the command, the library, events and errors.
- [Accuracy and limits](docs/limits.md): what was measured, and where it goes wrong.
- [How it works](docs/how-it-works.md): each rule and the figures behind it.
- [The sensors](docs/sensors.md): reading them, sharing them, and checking a new model.
- [Recordings](docs/recordings.md): the recorded movements the tests replay.
- [Research notes](RESEARCH.md): how it was worked out, and what was tried and dropped.

## Develop

```sh
swift build
swift test
swiftlint --strict         # brew install swiftlint
swift format lint --strict --recursive Sources Tests Package.swift
```

CI builds and runs the tests on each push and pull request. The two linters run locally.

## Credits

The motion sensors' property names and report layout come from
[macimu](https://github.com/olvvier/apple-silicon-accelerometer). The lid angle sensor's come from
[LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) and the
[hinge-angle](https://docs.rs/crate/hinge-angle/0.1.0) crate.

## License

MIT. See [LICENSE](LICENSE).
