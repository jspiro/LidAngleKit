# Research notes

How LidAngleKit was worked out: the question, what was found on the hardware, how each rule was
tested, which heuristics came out of it, and what was tried and dropped. The other documents say
what the code does now. This one says how it got there, so that someone else can check the reasoning
or carry it on.

- [How it works](docs/how-it-works.md) has every rule and the figures behind it.
- [The sensors](docs/sensors.md) has the hardware checks.
- [Recordings](docs/recordings.md) has every recording and its results.
- [Ideas](docs/ideas.md) has what was dropped and what wasn't built.
- The [issues](https://github.com/jspiro/LidAngleKit/issues) hold what is known and unsolved.

## The question

An app needed the lid angle on a 2026 MacBook Pro with the PROLED XDR display (Mac17,11, macOS
27.4), and got nothing. Many MacBooks have a lid angle sensor, a HID service on usage page 32, usage
138. On this Mac it doesn't exist. Three read-only checks came back empty, and the only entry on
usage page 32 was the Touch ID sensor. The only lid state macOS gives there is
`AppleClamshellState`, open or closed.

So the question became: can anything else on this Mac give the angle, and how well?

## What the hardware gave

- **An accelerometer and a gyroscope in the lid.** They are `AppleSPUHIDDevice` services on vendor
  usage page 0xFF00, usage 3 and usage 9. The open-source macimu project had the property names and
  the report layout. Its README says root is needed. On this Mac it isn't.
- **They send nothing until asked.** Opening the device isn't enough. Something has to set a report
  interval. The first report then arrives 4 to 7 milliseconds later.
- **Gravity on the accelerometer gives the lid's tilt.** Moving the lid turns gravity in the
  sensor's y-z plane, so the tilt is `90 + atan2(-z, -y)`. On a level base that is the hinge angle.
  The first live tool was this formula alone, and on a desk it worked.
- **Nothing in the base can be read.** The trackpad has an interface named `tp-accel`, which would
  have given the base's own gravity and made everything else unnecessary. It opens without root and
  has never sent a report. Guessing vendor commands at the trackpad's firmware was a line that
  wasn't crossed. The fused motion devices (`devmotion3`, `devmotion6`) come from the same chip in
  the lid and sent nothing.

That last point shapes everything after it. One sensor in the lid sees the hinge angle plus the
base's pitch, and can't tell them apart. Every rule in the estimator is a way of deciding, from
indirect signs, which of the two just changed.

## Method

The estimator couldn't be reasoned into being right. Each rule came from a recording of a real
movement, and each change was judged on recordings.

1. **Record.** `lidangle --record FILE` writes every sensor reading with its timestamp.
2. **Replay.** `LidEstimator` is pure: no sensors, no clock, no files. `--replay FILE` feeds it the
   recording the way the live front end does, so a recording always gives the same answer, and a
   change can be judged on the same movements. `--debug` adds the lid's tilt, the base's pitch and
   the sideways tilt, and `--set NAME=NUMBER` tries another threshold.
3. **Find the truth.** The hinge angle is only known at certain moments, and tests were built to end
   on one:
   - At rest on a desk, the lid's tilt is the hinge angle less the desk's own tilt. The desk's tilt
     was read off a lid resting shut on it: 0.55 degrees.
   - With the lid shut the angle is 0, and at the lid's stop it is the stop. This lid stops at about
     131.5 degrees.
   - On a second Mac with a lid angle sensor, the sensor is the truth.
   - On a lap nothing is known, so a test goes back to the desk before it ends.
4. **Tune, then replay everything.** A threshold was placed between the highest figure a base
   produced and the lowest a lid produced, and every recording was replayed after each change.
5. **Hold a run out.** A new recording was made with the build frozen, and its result written down
   before anything was changed.

### Guided tests

A person has to move the Mac, and they are looking at it and not at the screen. So each test is a
shell script that starts a recording, speaks each instruction with `say`, and writes a timestamp
after each cue. What made these work was learned by getting it wrong:

- Give the instruction before the cue. People start moving as soon as they understand, so "when I
  say go, do this. Go." works, and a pause before "go" doesn't.
- Say where to start and where to end, with the surface and the angle.
- Keep a test under 40 seconds, and say when it is over.
- After a wake, wait five seconds before speaking. The start of a sentence is lost while the Mac
  unlocks.
- Don't ask for a step that disturbs what is being measured. A lid held at 45 degrees while the Mac
  is carried keeps falling under its own weight.
- On another Mac, show the words on its screen too.
- Read the recording against the cue times afterwards. In three of the tests the person acted before
  the cue or did something else, and the data showed it.

### Checking that the tests mean something

The first tests compared only the events a replay reports with a saved list. Hand-made mutants
showed the gap: with the lid stop's correction made 3 degrees wrong, every event test still passed.
So `AccuracyTests` was added, which checks the angle itself at the moments on a desk when the truth
is known. After that, each of these mutants failed a test: the calibration off by 2 degrees, the
stop correction off by 3, the lid's tilt off by 2, the gravity filter ten times slower, a measured
angle clamped to the stop, and a sensor report read with its bytes swapped.

### Tuned and held out

A side note during the work said it plainly: an accuracy figure from a recording the rules were
tuned on only shows that the rules fit it. Twice a new recording, made with a build that had never
seen it, found an error of 4 degrees or more that the tuned figures didn't predict. So recordings
are kept in two groups, and accuracy is quoted from the held-out ones only.

## What was learned, in order

**1. Gravity alone is right only on a level base.** On a lap the angle started about 10 degrees off.
The base's pitch had to be found.

**2. The base's pitch can be read at moments when the hinge angle is known.** A lid resting shut
lies flat on the base, so its tilt is the base's pitch. The hinge can't go below 0 or past its stop,
so a resting reading outside that range means the pitch is off, and it is moved to put the lid at
the limit it passed. Opening the lid fully once is enough to calibrate.

**3. The lid stop has to be learned.** No MacBook lid opens past 135 degrees. A lid bounces a little
past its stop before it settles, so stops are rounded down. Until one is known, 135 is used, because
a stop that is too high never pulls the calibration the wrong way. The stop is learned from a lid
that rests 3 seconds at 130 degrees or more after a closed-lid calibration, or in a setup step.

**4. The accelerometer alone is fooled by a shove.** A Mac slid along a desk read as a 15 degree
sideways tilt. The gyroscope showed it was 1 degree. So gravity is kept as a direction that the
gyroscope turns at every report, and the accelerometer pulls it back only when it reads within 0.03
g of 1 g. This is the complementary filter phones use.

**5. Events need hysteresis and a hold.** The lid is `closed`, `partly-open` or `open-full`, within
5 degrees of each end. A position is left only when the lid is 2 degrees clear of it, and reported
after half a second, so a lid resting on an edge doesn't flicker.

**6. When the angle can't be trusted, say so and stop giving it.** Errors were added for a Mac being
moved, on its side, shaking, in an odd position, or silent.

**7. Pausing on any turning off the hinge axis was too eager.** A lid has one hinge, so it turns
about one axis. Turning about the other two gives the base away. The first rule paused the angle
whenever it saw any. On a lap, opening the lid wobbles the lap, so the angle paused and came back
wrong. The person couldn't open the lid on their lap without tripping it.

**8. So lid movement must never pause the angle, and the base gets three rules.** The redesign
measured the rates in each kind of move (the table is in [Lid or
base](docs/how-it-works.md#lid-or-base)) and split the cases:

- *Rocking.* Off-axis turning over 2.5 degrees a second and over 20% of the hinge-axis rate: the
  turn goes to the base, with no error. This keeps the angle steady while someone types on a lap.
- *A turn of the lid.* Hinge-axis turning over 15 degrees a second with little off-axis: a hand on
  the lid. On a lap that nudges the base before and after. What rocking gave the base in the half
  second before is taken back, and rocking gives nothing for 0.7 seconds after.
- *Being moved.* Sustained roll, a change in sideways tilt, or a pull on the accelerometer that the
  lid's own swing doesn't explain: the whole Mac is being moved. `base-moving` is raised, the hinge
  angle is held, and everything goes to the base until a second of calm.

**9. Carry the angle through a move.** The idea came from the person testing: while the whole Mac
moves, the screen probably isn't being adjusted, so when it settles, keep the hinge angle and put
the whole change on the base.

**10. A move is noticed late.** A Mac is often tipped up by its front edge before it is lifted, and
for up to 0.7 seconds that looks exactly like the lid opening. So when a move is noticed, the hinge
angle goes back to its last resting value, unless the turn since then was big and clean.

**11. The lid sensor's news is good for closing and useless for opening.** On closing it trips at
about 2.3 degrees and arrives about 40 milliseconds late, which gives one more known angle. On
opening it arrived late every time, sometimes by seconds. A lid that has turned past 5 degrees is
taken to be open, whatever the sensor last said.

**12. Sleep.** When the gyroscope skips more than half a second, its estimate is dropped and the
accelerometer's next clean reading is taken. The jump goes to the lid, because a lid opened to wake
the Mac is the usual cause. If the sideways tilt changed by more than 3 degrees, the base moved
while nothing watched, and its pitch is forgotten.

**13. The sensors are shared by the whole Mac.** Setting the rate on the drivers outlives a crash
and lets two apps stop each other. Asking through the HID event system keeps one request per client
and cleans up when a client dies. Both were measured, including with `kill -9`. Details are in
[Sharing the sensors](docs/sensors.md#sharing-the-sensors).

**14. The first held-out run.** Five and a half minutes between a desk and a lap, with the build
frozen. Once calibrated, the resting angle was within half a degree of the truth seven times out of
eight and 1.15 degrees off once, and every event was right. It showed three weaknesses nobody had
tuned for: a lap gives under the lid's weight, a lifted front edge reads as the lid opening, and a
quick pick-up looks like a lid swing for 2.4 seconds.

**15. A second Mac changed the picture.** A MacBookPro18,4 has the lid angle sensor. It reads as
feature report 1, in whole degrees, and followed the lid from 134 to 9 degrees and back with a new
reading every tenth of a second. Its accelerometer is in the base: through that whole sweep its
angle stayed between 180.5 and 180.8. An estimate made there said about 134 degrees, marked
`calibrated`, wherever the lid was. Two things followed. A lid angle sensor is always used when
there is one, and nothing is estimated beside it. And where the accelerometer sits can't be read
from a Mac, so `LidSupport` lists it for the models that were checked.

**16. A lid adjusted right after the Mac is set down.** Rule 9 breaks in a common case: pick the Mac
up, put it on a lap, and push the screen back at once. The turn comes before the second of calm,
goes to the base, and the angle is wrong by the whole adjustment. In `recordings/pickup-adjust.txt`
that was 20 degrees. The suggestion from the person testing was to keep what happened during the
move and judge it once the Mac is stable. The rule built on it keeps the pose at each still moment
of a move. A turn of 15 degrees or more between two still moments, with the sideways tilt unchanged,
is the lid's, because a base that is carried or set down turned at most 9.4 degrees that way in
every recording.

**17. The second held-out run found its limit.** In `recordings/heldout/pickup-lower.txt` the lid
was pushed back while the Mac was still landing. There was no still moment before the turn, the rule
didn't fire, and the angle ended about 20 degrees low. A no-touch round trip in the same session
drifted 1.2 degrees, so the rule gave nothing to the lid that wasn't the lid's.

## Heuristics in use

| Heuristic | Figure | Where it came from |
|---|---|---|
| Trust the accelerometer only near 1 g | within 0.03 g | A shove along a desk read as 15 degrees of tilt |
| A lid turns about one axis | off-axis travel 2 to 6% of the turn | Lid turns by hand in `sleep.txt` |
| Rocking goes to the base | over 2.5°/s and 20% of the hinge rate | Typing on a lap: the base sank 6 degrees, the angle moved 0.4 |
| A hand on the lid | over 15°/s about the hinge, little else | A slow push on a lap read 2.35 degrees low without it |
| A swing ends in a knock | over 40°/s, ignore tilt and shake for 0.7 s | Lid slammed on a desk |
| The Mac is being moved | roll over 10°/s, tilt change of 3 degrees in 2 s, or 0.12 g unexplained | Gentlest carry in `lap.txt` changed the tilt 4.7 degrees |
| A move ends | 1 second of calm | 0.5, 0.75, 1.5 and 2 seconds each fail five or more tests |
| Give the start of a move back to the base | last rest within 5 seconds | Front edge tips up 6 to 10 degrees before a lift |
| A big clean turn is the lid's | 15 degrees | A base set down by one edge turns up to 9.4 |
| A closed lid shows the base's pitch | after 1 second at rest | A shut lid lies flat on the base |
| The lid sensor trips slightly open | 2.3 degrees, 40 ms late | Slow closes on a desk |
| The hinge has limits | 0 and the stop | A resting angle outside them moves the base's pitch |
| A lid stop is between 130 and 135 | rounded down | Two lids known: about 131.5 and 134 |
| Position events | 5 degree margin, 2 degree hysteresis, 0.5 s hold | A lid resting on the edge of a zone |

## What was tried and didn't work

- Reading the base from the trackpad's accelerometer. It never sent a report.
- Pausing the angle on any off-axis turning. It tripped on a lap.
- Taking the sideways tilt from the accelerometer. A shove read as tilt.
- Applying the turn rule only above 40 degrees a second. A slow push on a lap read 2.35 degrees low.
- Giving back only half a second whenever the angle had changed by more than 15 degrees. A quick
  pick-up tipped the Mac 25 degrees, counted as the lid, and left the angle 23 degrees wrong.
- Crediting every rocking moment to the base. After a swing on a lap the angle ended 2.5 degrees
  high.
- Roll rate alone as the sign of a move. A gentle carry never reached it.
- Waiting for the lid sensor to say the lid had opened. It was late every time.
- Switching the sensors on through the drivers. It outlives a crash, and two apps stop each other.
- Fitting the sensor's axis to the hinge. It was 0.5 degrees off, and correcting it changed nothing.
- Estimating on a Mac whose accelerometer is in the base. The answer means nothing.
- Telling a lid turn from a base turn at the end of a move by off-axis travel or by net yaw. In the
  one lid turn recorded, the lap shook enough that both figures matched a carried base. Only the
  sideways tilt before and after told them apart.
- A shorter or longer settle time. No value helped the held-out miss, and every other value broke a
  check.

## What is still wrong

- A lid turned while the Mac is being set down goes to the base.
- A lid adjusted by less than 15 degrees just after set-down goes to the base.
- A lifted front edge reads as the lid opening, and nothing says so.
- A lap gives under the lid's weight, which costs about a degree.
- Until the lid has been shut or fully opened, the angle is right only on a level base.
- Two models were checked, one Mac of each, on one desk and one lap.
- The interface is undocumented, and one call isn't in Apple's public headers.

Each has an issue. The README's [Limits](README.md#limits) has the full list.

## How far to trust it

- The estimate was built and measured on one Mac. Every threshold may be different on another model,
  and on another lap.
- The held-out figures are the fair ones: within half a degree at rest seven times out of eight in
  the first run, and a 20 degree miss in the second for a case the rules don't cover.
- The figures from tuned recordings are the best case.
- Expect a new kind of move to find a new error. That happened every time one was tried.
