# The sensors

## Why not the lid angle sensor

Some MacBooks have a lid angle sensor: a HID service on usage page 32, usage 138, product `las`. On
a Mac17,11 with macOS 27.4 that service doesn't exist. These checks all come back empty:

```sh
hidutil list --matching '{"VendorID":0x5ac,"ProductID":0x8104}'   # no row with UsagePage 32, Usage 138
hidutil list --matching '{"PrimaryUsagePage":32}'                 # nothing
ioreg -l -w0 | grep -iE 'lid.?angle|hinge'                        # nothing
```

The only entry on usage page 32 is the Touch ID sensor. The only lid state macOS gives is
`AppleClamshellState`, which is open or closed.

The same Mac does have an accelerometer and a gyroscope in the lid. Gravity on the accelerometer
gives the lid's tilt. The gyroscope says how the lid turned to get there, and that tells a lid being
opened from a Mac being moved.

## A Mac that has the lid angle sensor

`LidAngleSensor` finds a HID device with Apple's vendor ID on usage page 32, usage 138, and asks it
for feature report 1. The answer is the report's number and then the angle in whole degrees, as a
little-endian 16-bit integer. Nothing has to be switched on first, and nothing is left running.
[LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor) and the
[hinge-angle](https://docs.rs/crate/hinge-angle/0.1.0) crate read it the same way.

Checked on a MacBookPro18,4 with macOS 27.3:

- It read 134 with the lid at its stop, and 133 after the lid was let go there. lidangle reported
  `open-full` and saved 134 as that model's lid stop.
- With the lid lowered by hand from 134 to 9 degrees in 1.2 seconds and opened again in 1.5, each
  reading a tenth of a second apart was a new angle. lidangle reported `partly-open` on the way down
  and `open-full` once the lid was back.
- Ten readings a second for 10 seconds cost 0.06 seconds of CPU.
- A closed lid wasn't tried, so what the sensor reads below 9 degrees isn't known.

**The accelerometer on that Mac is in the base.** While the lid went from 134 to 9 degrees and back,
its angle stayed between 180.5 and 180.8, which is a sensor lying flat on the table. That was seen
with an earlier build, which could run the estimate beside the lid angle sensor.
`recordings/other-models/MacBookPro18,4-lid-sweep.txt` is its recording. The `s` lines in it are the
lid angle sensor's readings in degrees, and a replay skips them. Replayed, the estimate says about
134 degrees, marked `calibrated`, wherever the lid was, because a resting angle past the stop is
taken to be the stop.

So lidangle never estimates on a Mac that has the lid angle sensor, and `LidSupport.checked` lists
that model's accelerometer as in the base.

## Checking a new model

A Mac can't say where its accelerometer is, so each model has to be tried once. Run
`lidangle --support` first.

- `lid-angle-sensor yes`: the sensor is used, and there is nothing to check. Run `lidangle` and move
  the lid to see it.
- `accelerometer unknown`: put the Mac on a table, run `lidangle --debug | cat`, and move the lid.
  `against-gravity` must follow it: about 90 with the lid upright, and more as it opens. If it stays
  where it is, the accelerometer is in the base, and the estimate means nothing on that model.
- `accelerometer none`: this Mac has nothing to estimate from.

Then add the model to `LidSupport.checked` in `Sources/LidAngle/LidSupport.swift` with what you
found. Until it is there, lidangle warns that the estimate wasn't checked on that model.

## Sharing the sensors

The sensors belong to the whole Mac, and there are two ways to switch them on. Both were measured
here.

**Through the HID event system.** This is what lidangle does. It makes an event system client and
sets `ReportInterval` on that client's handle for each sensor, with `IOHIDServiceClientSetProperty`.
The event system keeps one request per client:

- Two clients that ask for 20 and 100 reports a second both get 100. When the faster one leaves, the
  other gets 20 again.
- When a client quits, crashes or is killed with `kill -9`, its request goes with it. With no
  requests left, the sensors stop. Nothing is left running.
- Setting the interval to 0 takes the request back.

The call that makes a client allowed to set properties, `IOHIDEventSystemClientCreate`, is exported
by IOKit but isn't in its public headers. `LidSensors` looks it up by name. The public
`IOHIDEventSystemClientCreateSimpleClient` can list the sensors, but its request is refused.

**Through the drivers.** This is what macimu does, and what lidangle did at first: set
`SensorPropertyReportingState` = 1, `SensorPropertyPowerState` = 1 and `ReportInterval` on each
`AppleSPUHIDDriver` service in the registry. `LidSensors` falls back to this when the event system
call is missing, and its `shared` is then false. This way has three problems:

- The settings can't be read back. `ReportInterval` reads 0 even while reports arrive, and the other
  two don't read at all. So an app can't tell whether something else is using the sensors, and can't
  put back what it found.
- The settings outlive the app. After `kill -9` the sensors kept sending 100 reports a second with
  nothing listening, until something wrote zeros.
- The last writer wins. A second app replaces the first one's rate, and when either writes zeros the
  stream stops for both.

The two ways meet in one place. Zeros written to the drivers also stop the stream that event system
clients asked for. Asking for the same rate again doesn't bring it back, because the event system
sees no change. The request has to be taken back and made again. `LidSensors` does that when no
report has come for half a second. In a test the longest gap was 0.74 seconds.

So, for an app:

- Ask through the event system, and a crash cleans up after itself.
- Don't rely on the rate. Another app can raise it.
- Don't write zeros to the drivers unless you had to switch them on that way.

**Switching on for each reading.** From cold, the first report arrives 4 to 7 milliseconds after
asking. So an app that wants the lid's tilt now and then can ask, take a few reports, and take the
request back. That gives the angle against gravity and no more. Telling the lid from the base needs
the gyroscope through every turn, and one missed turn leaves the base's pitch unknown until the lid
next closes or reaches its stop. Leaving the stream on costs little: with its output piped, lidangle
uses 0.5% of one core at 100 reports a second and 0.2% at 20. The sensors' own power draw wasn't
measured.
