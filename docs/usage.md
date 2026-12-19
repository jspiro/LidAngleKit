# Using it

## What a Mac has

- A lid angle sensor is always the source when there is one. Nothing is estimated on that Mac, and
  its motion sensors stay off.
- Without one, the estimate needs the accelerometer to be in the lid. On the MacBookPro18,4 it is in
  the base, where it never turns with the lid. A Mac can't say where its accelerometer is, so
  `LidSupport` lists that for the models that were checked and says `unknown` for the rest.
- With neither, there is no lid angle to give.

`lidangle --support` prints what this Mac has, and `LidSupport.current()` gives an app the same:

```text
model Mac17,11
lid-angle-sensor no
accelerometer lid
gyroscope yes
angle-from estimate
checked yes
```

`checked no` beside `angle-from estimate` means nobody has tried the estimate on that model. See
[Checking a new model](sensors.md#checking-a-new-model).

## The lidangle command

It needs macOS 13 or later and Swift 6 (Xcode 16 or later).

```sh
swift run lidangle                      # live view, q or ctrl+c quits
swift run lidangle 10                   # stop after 10 seconds
swift run lidangle --setup              # measure where this lid stops
swift run lidangle --stop 133           # give the lid stop yourself, in degrees
swift run lidangle --rate 20            # sensor reports a second, 100 by default
swift run lidangle --support            # what this Mac has, and where its angle comes from
swift run lidangle | cat                # events and one angle a second, as plain lines
swift run lidangle --record moves.txt   # also write every sensor reading to a file
swift run lidangle --replay moves.txt   # run a recording through the estimator again
swift run lidangle --help
```

Keys in the live view: `c` calibrates with the lid at its stop, `r` forgets the calibration, `s`
runs setup, `+` and `-` change the report rate, `q` quits.

On a Mac with a lid angle sensor, lidangle always shows the sensor's angle. Setup, calibration and
recording are off there, because nothing is estimated.

`swift build -c release` builds a binary you can copy elsewhere. `swift build -c release
--show-bin-path` prints the folder it is in.

lidangle needs no root on the Mac it was written on. If it says the motion sensors refused to start,
run it with `sudo`. It doesn't keep the Mac awake, and it holds no power assertion. It saves the lid
stop it measures in the `lidangle` preferences domain: `defaults read lidangle` shows it, and
`defaults delete lidangle` forgets it.

## The library

Add the package to your `Package.swift`, or in Xcode with File, Add Package Dependencies:

```swift
dependencies: [
  .package(url: "https://github.com/jspiro/LidAngleKit.git", from: "0.1.0-beta.1")
],
targets: [
  .target(
    name: "YourApp",
    dependencies: [.product(name: "LidAngle", package: "LidAngleKit")])
]
```

Feed the estimator, step it, and read it:

```swift
import LidAngle

let estimator = LidEstimator()
let sensors = LidSensors()
try sensors.open()
sensors.onAccel = { g, t in estimator.accel(g, at: t) }      // g, seconds
sensors.onGyro = { rate, t in estimator.gyro(rate, at: t) }  // degrees a second
sensors.onLid = { closed, t in estimator.lid(closed: closed, at: t) }
_ = sensors.start(rate: 100)
estimator.lid(closed: sensors.lidClosed, at: sensors.now())

estimator.onEvent = { event in
  switch event {
  case .position(let p): print(p)        // .closed, .partlyOpen, .openFull
  case .problem(let p): print(p as Any)  // a LidProblem, or nil when it clears
  case .stopLearned(let degrees): break  // save it, and pass it back in LidConfig.stop
  case .tripLearned(let degrees): break  // the same, for LidConfig.trip
  }
}

// About ten times a second, on the same run loop:
estimator.step(at: sensors.now())
if let angle = estimator.angle { print(angle, estimator.quality) }  // nil while a problem stands
```

`LidSupport` says which source a Mac has. A lid angle sensor is always the one to use when it is
there. Feed the estimator its readings, and `angle`, `position` and the events work the same way:

```swift
let estimator = LidEstimator()
let support = LidSupport.current()  // the model, its sensors, and where the angle comes from

switch support.source {
case .sensor:
  let sensor = LidAngleSensor()
  // About ten times a second:
  let now = ProcessInfo.processInfo.systemUptime
  if let degrees = sensor?.read() { estimator.sensor(degrees, at: now) }
  estimator.step(at: now)
case .estimate:
  // Start LidSensors, as above. When support.isChecked is false, nobody has tried the estimate
  // on this model, and it may mean nothing.
  break
case nil:
  // Nothing on this Mac gives a lid angle.
  break
}
```

- The estimator has no clock and no threads. Call it from one thread. `LidSensors` delivers on the
  run loop that called `open()`.
- `angle` is `nil` while a problem stands. An estimate stays between 0 and the lid stop, and a lid
  angle sensor's reading is given as it is. `hinge` always holds the raw value, which for an
  estimate can pass either end for a moment.
- `quality` is `.assumed`, `.calibrated` or `.carried` for an estimate, and `.measured` for a lid
  angle sensor's reading. `source` says what a calibration came from.
- `calibrate(hinge:source:)` tells it the hinge angle when you know it. `reset()` forgets the base's
  pitch.
- `LidConfig` holds the lid stop, the 5 degree margin, and every threshold. `LidConfig.tunable`
  lists them by name.
- `sensors.stop()` takes back the request for reports. Call it before the app quits. If the app
  crashes, macOS takes the request back. See [Sharing the
  sensors](sensors.md#sharing-the-sensors).
- `LidSensors` checks its stream twice a second and asks again when it has stopped. That covers a
  sleep, and another app switching the sensors off.
- Reports can come faster than the rate you asked for, when another app asks for more. The estimator
  goes by their timestamps.
- `LidEstimator` touches no hardware. Feed it readings from anywhere, such as a `LidRecording`.
- `Sources/LidAngleCLI/main.swift` is a full example: it is the `lidangle` front end.

## Events and errors

The lid is in one of three positions, and each change is reported:

- `closed`: the lid sensor says closed, or the angle is within 5 degrees of 0.
- `open-full`: the angle is within 5 degrees of the lid stop.
- `partly-open`: anything between.

The lid stays in a position until it is 2 degrees clear of it, so a lid resting on the edge doesn't
flicker. A new position is reported once the lid has kept it for half a second, so a position the
lid only passes through isn't reported. When the lid sensor says closed, `closed` is reported at
once. Because of the 5 degree margin, the exact stop matters little for these events. A tilted base
matters more, and that is what the calibration is for.

When the angle can't be trusted, an error is reported and no angle is given until the cause is gone:

- `base-moving`: the whole Mac is being carried or shifted, however gently. It clears after one
  second of calm. The hinge angle from before the move is kept, and the change goes to the base,
  apart from a clear turn of the lid once the Mac has landed. See [Lid or
  base](how-it-works.md#lid-or-base).
- `on-side`: the sideways tilt is over 60 degrees, where the lid angle can't be read.
- `shaking`: the accelerometer has not read a clean 1 g for 10 seconds, so the gyroscope has been
  carrying the estimate alone and has drifted.
- `odd-position`: the base's pitch works out to more than 60 degrees.
- `no-data`: the sensors stopped sending for a second. `LidSensors` asks for the stream again after
  half a second, so this shows only when asking doesn't work.

Moving the lid never raises an error, however fast. With a lid angle sensor, `no-data` is the only
error there is.

In the live view these show in the event list, and as a red line in place of the angle. Piped, each
is a line:

```text
event partly-open
angle 99.5 assumed
event open-full
angle 131.5 calibrated
error base-moving: The Mac is being moved. The angle comes back when it settles.
ok
angle 131.4 carried
learned lid-stop 131
```

`assumed` means the base's pitch started as a guess of level, with nothing since to confirm it.
`calibrated` means it was worked out from a known hinge angle. `carried` means it was worked out,
and then the whole Mac was moved. `measured` means the angle was read from the Mac's lid angle
sensor.
