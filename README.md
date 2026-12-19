# LidAngleKit

A MacBook's lid angle, from whatever the Mac has to give it. On a MacBook with a lid angle sensor,
LidAngleKit reads the sensor. On one without, it works the angle out in software from the
accelerometer and gyroscope in the lid. Both report the same positions and events.

It is a Swift package with two parts:

- `LidAngle`, a library. `LidSupport` says what a Mac has and where its angle comes from.
  `LidAngleSensor` reads the lid angle sensor. `LidSensors` reads the accelerometer and gyroscope,
  and `LidEstimator` turns their readings into a hinge angle, a position and errors. `LidRecording`
  replays a recorded session.
- `lidangle`, a command line front end for it: a live view, plain lines for other programs, a setup
  step, recording and replay.

[Research notes](RESEARCH.md) tells how it was worked out: the tests, the heuristics, and what was
tried and dropped.

## Status

This is a working prototype, shared as a demonstration.

- The estimate was built and measured on one Mac, a Mac17,11 on macOS 27.4.
- Two models were checked, one Mac of each. See [Which Macs](#which-macs).
- It reads undocumented sensors, and it uses one call that isn't in Apple's public headers. See
  [Limits](#limits).
- In a run it had never seen, the resting angle was within half a degree of the truth in seven
  checks out of eight, and 1.15 degrees off in the other. It has blind spots, such as a front edge
  being lifted. See [How accurate it is](#how-accurate-it-is).

## Why this exists

Many MacBooks have a lid angle sensor: a HID service on usage page 32, usage 138. Tools such as
[LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) read it.

The 2026 MacBook Pro with the PROLED XDR display seems to be the first without it. On a Mac17,11
that service doesn't exist, and the only lid state macOS gives is open or closed. An app that needs
the angle has nothing to read there.

That Mac does have an accelerometer and a gyroscope in the lid. Gravity on the accelerometer gives
the lid's tilt. The gyroscope says how the lid turned to get there, and that tells a lid being
opened from a Mac being moved. LidAngleKit was built to find out how good an angle that gives, and
to give an app one interface for both kinds of Mac. [The sensors](docs/sensors.md) has the checks
and the details.

## Which Macs

| Model | Lid angle sensor | Accelerometer | The angle comes from |
|---|---|---|---|
| Mac17,11: MacBook Pro (14-inch, PROLED XDR display, M5 Max, 2026), macOS 27.4 | No | In the lid | The estimate |
| MacBookPro18,4: MacBook Pro (14-inch, M1 Max, 2021), macOS 27.3 | Yes | In the base | The sensor |

Those two were checked, one Mac of each. The other 2026 models with the PROLED XDR display
(Mac17,10, Mac17,12 and Mac17,13) are the same generation as the Mac17,11, and nobody has run this
on one.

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
[Checking a new model](docs/sensors.md#checking-a-new-model).

## Try it

It needs a MacBook with these sensors or with a lid angle sensor, macOS 13 or later, and Swift 6
(Xcode 16 or later).

```sh
git clone https://github.com/jspiro/LidAngleKit.git
cd LidAngleKit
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

## Use the library

Add the package to your `Package.swift`, or in Xcode with File, Add Package Dependencies:

```swift
dependencies: [
  .package(url: "https://github.com/jspiro/LidAngleKit.git", branch: "main")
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
  sensors](docs/sensors.md#sharing-the-sensors).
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
  base](docs/how-it-works.md#lid-or-base).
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

## How accurate it is

There are two kinds of figures, and only one of them is a fair test.

The thresholds were tuned on four recordings. On those, once the base's pitch is known, the estimate
stays within 0.7 degrees of the truth. That is the best case. It shows that the rules fit those
recordings.

One more recording was made with the build frozen, and its result was written down before anything
was changed. On the desk, where the true angle is known:

| What came before the check | Error |
|---|---|
| Lid closed on the desk, the Mac slept for 4 seconds, lid opened | -0.05° |
| To a lap, typing, lid pushed to its stop and back, return to the desk | +0.45° |
| Front edge lifted two fingers high, and set down | +0.44° |
| Picked up quickly, held in the air, put down | +0.15° |
| To a lap, lid to its stop, lid closed, lid opened, return to the desk | +1.15° |
| Lid to its stop, to 63°, to 117° on the desk | +0.35° each |

Every event in that run was right. It also showed three weaknesses:

- **A lap gives under the lid's weight.** The lap held the base 1.4 degrees differently with the lid
  shut than with it open. A calibration read off a shut lid on a lap is about a degree high
  afterwards, until the lid reaches its stop.
- **A lifted front edge reads as the lid opening.** The angle was 9 degrees high for the 4 seconds
  the edge was up, and no error said so.
- **A quick pick-up looks like a lid swing at first.** The angle was 6 degrees off for 2.4 seconds
  before `base-moving` was raised. Then it went back to what it had been.

[Recordings](docs/recordings.md) has every table, and says how to make a recording of your own.

## How it works

- The sensors are in the lid. Gravity on the accelerometer gives the lid's angle against gravity,
  which is the hinge angle plus the pitch of the base.
- The gyroscope carries the estimate through a turn, and the accelerometer pulls it back when the
  Mac is still.
- A lid turns about its hinge and no other axis. A base that rocks, or a Mac that is carried, turns
  about all three. That is how a turn is credited to the lid or to the base.
- The base's pitch is worked out whenever the hinge angle is known: when the lid sensor trips, when
  the lid rests shut, and when it rests at its stop.
- While the whole Mac is being moved, no angle is given. The hinge angle from before the move is
  kept.

[How it works](docs/how-it-works.md) has the rules and the measurements behind them. [The
sensors](docs/sensors.md) covers reading them, sharing them with other apps, and what a crash leaves
behind. [Ideas](docs/ideas.md) lists what was tried and dropped, and what wasn't built.

## Develop

```sh
swift build
swift test                 # replays the recordings: their events, and the angle on the desk
swiftlint --strict         # brew install swiftlint. Fails a function with complexity over 8
swift format lint --strict --recursive Sources Tests Package.swift
```

- `Sources/LidAngle` is the library. It has no terminal code and saves nothing.
- `Sources/LidAngleCLI` is the front end. Settings, keys and drawing live there.
- `recordings/` holds sensor recordings and the events each should replay to. Don't tune on the ones
  in `recordings/heldout/`.

## Limits

- Until the lid has been closed or fully opened, the angle is right only when the base is level. On
  a lap it starts about 10 degrees off.
- A base that pitches with no roll and no shake looks like the lid moving. Lifting the front edge
  slowly and setting it down again does this, and so does pressing the lid down into a soft lap. The
  ends of the hinge's travel catch it afterwards.
- While a front edge is held up, the angle is wrong by the tilt of the base, and no error says so.
  In the held-out run that was 9 degrees for 4 seconds.
- A quick pick-up looks like a lid swing until the Mac rolls. In the held-out run the angle was 6
  degrees off for 2.4 seconds before `base-moving` was raised.
- Started while the Mac is being put down, the estimator takes that pose as level. It says `assumed`
  until the lid closes or reaches its stop.
- A base that settles somewhere new right after a turn of the lid is counted as the lid, because the
  turn rule expects it to settle back. On a lap this is about a degree per full opening.
- A move is credited to the base. A lid turned 15 degrees or more just after the Mac is set down is
  counted when the move settles. A smaller or slower adjustment there isn't, and neither is a lid
  that moves while the Mac is carried. The angle is then wrong until the lid closes or reaches its
  stop.
- A lid turned while the Mac is still being set down goes to the base, because there is no still
  moment before the turn. In a second held-out run that left the angle 20 degrees low, marked
  `assumed`, until the lid would next reach an end of its travel.
- After a sleep the base's pitch is kept if the sideways tilt is unchanged. A Mac moved while asleep
  and put down at the same sideways tilt keeps a wrong pitch until the lid reaches an end of its
  travel.
- Every threshold was measured on one Mac17,11, on one desk and one lap, at 100 reports a second.
- The estimate needs the accelerometer to be in the lid, mounted as on the Mac17,11. Nothing
  measures that. `LidSupport` knows it only for the models that were checked. On a MacBookPro18,4
  the accelerometer is in the base, and an estimate made there said about 134 degrees, marked
  `calibrated`, with the lid anywhere from 9 to 134. lidangle never estimates on that Mac, because
  it has a lid angle sensor.
- The 130 to 135 degree range for the lid stop is taken on trust. Two lids are known: about 131.5
  degrees on the Mac17,11, and 134 on a MacBookPro18,4 by its own sensor.
- The lid angle sensor is read the way two other projects read it, and was checked on one
  MacBookPro18,4. It gives whole degrees.
- The interface is undocumented and may change in any macOS release. `IOHIDEventSystemClientCreate`
  isn't a public call, which matters for an app that goes through App Store review.
- An app that switches the sensors off through the drivers stops lidangle's stream for up to three
  quarters of a second.

## Credits

The driver property names and the report layout come from the open-source
[macimu](https://github.com/olvvier/apple-silicon-accelerometer) project.

The lid angle sensor's device and report layout come from
[LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) and the
[hinge-angle](https://docs.rs/crate/hinge-angle/0.1.0) crate.

## License

MIT. See [LICENSE](LICENSE).
