# How it works

The sensors are in the lid, so they only know how the lid sits against gravity. That is the hinge
angle plus the pitch of the base. The estimator keeps a running value for the base's pitch, and
decides moment by moment whether a turn about the hinge axis was the lid or the base.

## Reading the sensors

- The accelerometer is an `AppleSPUHIDDevice` on vendor usage page 0xFF00, usage 3. Usage 9 on the
  same page is the gyroscope.
- Opening a device isn't enough. It sends nothing until something asks for a report rate. lidangle
  asks through the HID event system, by setting `ReportInterval` in microseconds. 10000 gives 100
  reports a second, and the first report arrives 4 to 7 milliseconds later. [Sharing the
  sensors](sensors.md#sharing-the-sensors) says why it asks this way.
- Each report is 22 bytes. x, y and z are little-endian 32-bit integers at byte 6, in units of
  1/65536 g for the accelerometer and 1/65536 degrees a second for the gyroscope.
- Each report carries the sensor's own timestamp. The estimator uses those, not the time the report
  was handled.
- Sleep can stop the stream, and so can another app. When no report arrives for half a second,
  `LidSensors` asks again.
- The power manager announces the lid sensor's state (`kIOPMMessageClamshellStateChange` on
  `IOPMrootDomain`).

The property names and report layout come from the open-source macimu project
(github.com/olvvier/apple-silicon-accelerometer). Its README says root is needed. On this Mac it
isn't.

## From gravity to an angle

- The sensors are in the lid. Moving the lid rotates gravity in the sensor's y-z plane, and x stays
  near zero.
- The lid's angle against gravity is `90 + atan2(-z, -y)` in degrees. On a level base that is the
  hinge angle.
- x gives the sideways tilt. The hinge axis is shared by the lid and the base, so this is also the
  base's roll.
- The estimator keeps gravity as a direction in the sensor's frame. The gyroscope turns it at every
  report, which is exact while the lid moves but drifts over time. Whenever the accelerometer reads
  within 0.03 g of 1 g, the direction is pulled toward it, with a time constant of half a second.
  This is the blend phones use (a complementary filter), done on the whole direction and not only on
  the angle.
- A shove along the desk fools the accelerometer and not the gyroscope. An earlier build took the
  sideways tilt straight from the accelerometer, and saw a 15 degree tilt when the Mac slid along a
  desk. The gyroscope shows the true figure was 1 degree.
- The gyroscope's resting offset is learned while its reading holds steady. Here it is about 0.3
  degrees a second.
- If the estimate and the accelerometer are 20 degrees apart for five readings, the accelerometer
  wins.
- If the gyroscope sends nothing, the accelerometer is followed alone, and every turn is credited to
  the lid.

## Lid or base

The hinge angle is the lid's angle against gravity, less the base's pitch. So every turn about the
hinge axis has to be credited to one or the other. The gyroscope's reading splits three ways:

- **About the hinge axis.** The lid opening, or the base pitching. These look the same.
- **Roll.** The hinge axis itself tilting. Only the base can do this.
- **About the vertical.** The Mac turning on the spot. It changes no tilt, but only the base can do
  this either.

A lid has one hinge, so it turns about the hinge axis and no other. Turning about the other two is
what gives the base away. These are the highest rates in each move of `recordings/lap.txt`, at 100
reports a second:

| Move | About the hinge axis | Roll | Roll, averaged over half a second |
|---|---|---|---|
| Lap, hands off | 11°/s | 3.6°/s | 0.9°/s |
| Lap, typing | 44°/s | 14.3°/s | 7.1°/s |
| Lap, lowering the lid | 164°/s | 4.6°/s | 1.8°/s |
| Lap, opening the lid | 124°/s | 8.3°/s | 2.3°/s |
| Lap, opening the lid fast | 224°/s | 5.4°/s | 2.4°/s |
| Lap, small lid adjustments | 32°/s | 1.4°/s | 0.5°/s |
| Lap, shifting legs | 48°/s | 32.5°/s | 15.9°/s |
| Lap to desk | 49°/s | 27.4°/s | 14.5°/s |
| Desk, hands off | 0°/s | 0.1°/s | 0.1°/s |
| Desk, swinging the lid open and shut | 340°/s | 12.9°/s | 1.9°/s |
| Desk to lap | 84°/s | 40.7°/s | 29.4°/s |

A lid swinging faster than 100°/s rolls at no more than 5% of that rate. Its two highest figures
come after the swing: 8.3°/s as the lap settles under the opened lid, and 12.9°/s at the bang of the
lid slamming shut.

Added up over a whole turn, the difference is as clear. In `recordings/sleep.txt` a lid turned by
hand travels 2 to 6% as far off the hinge axis as about it. A front edge being lifted travels 13 to
16%, a lid pushed slowly on a lap 34 to 35%, a pick-up 55%, and typing about 60%.

A base that moves nearly always turns off the hinge axis, because nobody lifts or rocks a Mac
exactly about its hinge. That gives three rules:

- **Rocking.** While the turning off the hinge axis is over 2.5°/s, and over 20% of the hinge-axis
  rate, the turn about the hinge axis is credited to the base. A burst counts for 0.2 seconds more.
  No error is raised and the angle keeps coming. This is what keeps the angle steady while you type
  on a lap: in the recording the base sank 6 degrees into the lap in two steps, and the angle moved
  0.4.
- **A turn of the lid.** Turning about the hinge axis faster than 15°/s, with little turning off it,
  is a hand turning the lid. On a lap that disturbs the base three times: a nudge as the hand takes
  hold, a kick while the lid turns, and a settling back when it stops. The kick hides under the turn
  and is counted as the lid's. So the other two are counted as the lid's too, and they cancel: what
  rocking gave the base in the half second before the turn is taken back, and rocking gives the base
  nothing for 0.7 seconds after it.
- **Being moved.** The whole Mac is being moved when any of these happens:
  - Roll averages over 10°/s for about half a second.
  - The sideways tilt changes by 3 degrees within 2 seconds.
  - The accelerometer reads more than 0.12 g away from 1 g, smoothed over 0.15 seconds, after taking
    off the pull of the lid's own swing.

  The estimator then raises `base-moving`, holds the hinge angle, and credits everything to the
  base. It stops when roll has stayed under 5°/s for a second, the tilt has held within 1.5 degrees,
  and the accelerometer is back within 0.06 g. Someone carrying a Mac is rarely adjusting its lid.

These figures are what the thresholds sit between:

| | Roll, averaged | Change in sideways tilt | Accelerometer away from 1 g |
|---|---|---|---|
| Typing on a lap | up to 7.1°/s | up to 1.9° | up to 0.10 g |
| Turning the lid | up to 2.4°/s | up to 2.4°, at the end of a swing | up to 0.08 g, and 0.11 at a slam |
| Moving the Mac | from under 10°/s in a gentle carry to 29.4°/s | 4.7° in the gentlest move of `lap.txt` | 0.13 to 0.45 g at the lift |

The accelerometer notices a lift first, 0.7 to 2 seconds before roll or tilt do. A gentle carry
never reaches 10°/s of roll, and the tilt catches it. A swing faster than 40°/s ends in a knock, so
the tilt and the accelerometer aren't watched during a swing or for 0.7 seconds after it.

A move is still noticed late. A Mac is often tipped up by its front edge before it is lifted, and
for the first 0.3 to 0.7 seconds that looks exactly like the lid opening: 6 to 10 degrees about the
hinge axis, with no roll and no shake. So when `base-moving` is raised, the hinge angle goes back to
what it was the last time the lid was at rest, within the last 5 seconds. The exception is a big,
clean turn. If the hinge angle changed by more than 15 degrees since that rest, and the Mac
travelled less than 20% as far off the hinge axis as about it, the turn was the lid's and only the
last half second is given back. While the lid sensor says closed, nothing is given back.

A move often ends with the lid being adjusted: the Mac is set on a lap and the screen is pushed back
at once, before a second of calm has ended the move. So during a move the estimator keeps the pose
at each moment when nothing turns faster than 15°/s. Between two such moments a base that is carried
or set down turns little about the hinge axis without also changing its sideways tilt: up to 9.4
degrees in the recordings, and once 29.3 degrees with the tilt left 3.3 degrees different. A lid
can't change the sideways tilt at all. So a turn of 15 degrees or more that leaves the sideways tilt
within 1.5 degrees means the base had landed where the turn began. When the move settles, the
change in the lid's tilt since that pose goes to the lid. If the sideways tilt changes afterwards,
the Mac was moved on, and the turn stays with the base.

In `recordings/pickup-adjust.txt` the Mac is picked up, set on a lap, and its lid pushed 21 degrees
to the stop half a second later. Without this rule the angle read 111.8 afterwards, 20 degrees low.
With it the angle reads 132.0. The rule is narrow, and it rests on that one recording. An
adjustment under 15 degrees, a slow one, or one that starts before the base has stopped turning
still goes to the base.

Three earlier builds got this wrong in ways worth knowing:

- One paused whenever the gyroscope saw turning off the hinge axis. That counted the wobble of a
  lap, so opening the lid on a lap paused it and the angle came back wrong.
- One applied the turn rule only above 40°/s. A lid pushed slowly to its stop on a lap then read
  2.35 degrees low, because the nudge at the start went to the base and stayed there.
- One gave back only half a second whenever the angle had changed by more than 15 degrees. A quick
  pick-up tipped the Mac 25 degrees in a second, counted as the lid, and left the angle 23 degrees
  wrong until the lid next closed.

## Working out the base's pitch

Nothing in the base can be read (see below), so the estimator uses moments when the hinge angle is
known:

- **The lid sensor trips.** On closing, the lid sensor trips with the lid still slightly open.
  Measured here it trips at 2.3 and 2.2 degrees when closed slowly. Its news arrives about 40
  milliseconds late: at 18°/s the lid was at 1.6 degrees, and a slammed lid was already shut. So at
  the trip the hinge angle is taken to be 2.3 degrees, less 0.04 seconds of travel at the closing
  speed, and never below 0. A Mac that sleeps on close gets no further than this.
- **A closed lid at rest.** When the lid then rests shut for a second, its reading is the base's
  pitch. The value is kept when the lid opens. After a slow close, what was left of the hinge angle
  corrects the trip angle a little, and the front end saves it per model.
- **The ends of the hinge's travel.** The hinge can't go below 0 or past its stop. When a resting
  reading falls outside that range, the base's pitch is moved to put the lid exactly at the limit it
  passed. Opening the lid fully once is enough to calibrate. A pitch from a lid at rest shut is
  trusted over the stop, up to 135 degrees, until the base rocks or its sideways tilt changes by a
  degree. On a lap the base sinks about a degree further once the lid is open and its weight has
  moved back, so there the stop is the better guide.
- **The `c` key.** With the lid at its stop, `c` does the same thing by hand.
- **Setup.** Setup runs on a level surface, so it ends with a base pitch of 0, unless a closed lid
  has already given a better figure.

The lid sensor's news is only good for closing. On opening it arrived late every time: once with the
lid already at 14 degrees and moving, twice seconds late with the lid fully open, and with
duplicates. So the estimator doesn't wait for it. A lid that has turned past 5 degrees is open,
whatever the sensor last said.

## The lid stop

The estimator needs to know where the lid stops. No MacBook lid opens past 135 degrees, and a stop
below 130 is suspect, so lidangle warns outside that range. Stop angles are rounded down to a whole
degree, because the lid bounces a little past its stop before it settles. Until a stop is known, 135
is used: a stop that is too high never pulls the calibration the wrong way, and one that is too low
does.

The stop is learned in one of two ways. The front end saves it per model in the `lidangle`
preferences domain (`defaults read lidangle` shows it, `defaults delete lidangle` forgets it):

- **By itself.** After the lid has rested shut, the base's pitch is known. When the lid then rests
  for 3 seconds at 130 degrees or more, and the base hasn't rocked since the lid was shut, that
  angle is the stop. A later, higher rest raises it. On a lap the base rocks as the lid opens, so
  the stop isn't learned there.
- **In setup.** Press `s` or pass `--setup`, with the Mac on a flat, level surface. Lower the lid
  about halfway, open it as far as it goes and let go, three times. lidangle takes a reading each
  time the lid rests still for one second above 100 degrees, rings the terminal bell, and saves the
  largest. It warns when the readings differ by more than 2 degrees. Press `x` to leave setup.

The two can differ by a degree. On this Mac the lid at its stop reads 132.1 degrees against gravity
on a desk, and the same lid shut reads 0.55, so the hinge travels 131.5. Setup on a desk says 132,
and learning from a closed lid says 131. Closing the lid once before setup makes setup use the
closed lid too.

## After a sleep

When the gyroscope skips more than half a second, its estimate of gravity is thrown away and the
accelerometer's next clean reading is taken as it is. The jump is credited to the lid, because a lid
opened to wake the Mac is the usual cause. If the sideways tilt changed by more than 3 degrees, the
base moved while nothing was watching, and its pitch is forgotten.

On battery this Mac sleeps 9 seconds after the lid closes and wakes when it opens. That happens
twice in `recordings/sleep.txt`. Both times the stream came back by itself, the base's pitch was
kept, and the angle followed the lid up.

## Report rate

`--rate`, or `+` and `-` in the live view, sets how often the sensors report: 5, 10, 20, 50, 100 or
200 times a second. The status line shows the rate asked for, the rate measured, lidangle's CPU use
and the jitter of the angle over the last two seconds at rest, so rates can be compared. The live
view redraws ten times a second at every rate, and that redraw is part of the CPU figure. The
thresholds above were measured at 100.
