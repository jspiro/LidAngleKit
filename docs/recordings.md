# Recordings

`lidangle --record FILE` writes every reading as a line: `a` for the accelerometer (seconds, then x
y z in g), `g` for the gyroscope (degrees a second), `l` for the lid sensor (1 is closed), and `w`
once a second with the wall clock. `--replay FILE` runs a recording through the estimator and prints
what it would have reported. Add `--debug` to see the lid's tilt, the base's pitch and the sideways
tilt, `--every 0.1` for more lines, and `--set NAME=NUMBER` to try another threshold.
`swift run lidangle --replay FILE --set x=1` lists the names.

Four recordings from a Mac17,11 are in `recordings/`. On its desk the true hinge angle is known: a
shut lid reads 0.55 degrees against gravity there, so the truth is the lid's tilt less 0.55. The
lid's stop is at 131.45 to 131.55 degrees by that measure.

- `trip.txt`: on the desk, the lid closed and opened three times, the last time fast.
- `lap.txt`: thirteen moves of 8 seconds each, starting half a second before the recording does. The
  first table shows how the replay credits each one.
- `carry.txt`: thirteen moves of about 9 seconds each, with the lid closed once on the lap so that
  the base's pitch is known from then on. The second table compares the replay with the truth.
- `sleep.txt`: three minutes on battery, between a desk and a lap, with the lid closed twice for
  long enough that the Mac sleeps. The third table follows it.

Two more are about a lid turned by hand on a lap. They were made with the lid stop saved as 132, so
replay them with `--stop 132`. Neither ends on the desk, so the truth in them is the lid's stop.

- `pickup-adjust.txt`: at rest on the desk with the lid at 112 degrees, picked up, set on a lap, and
  the lid pushed to its stop half a second after the Mac lands. The replay gives the turn to the lid
  when the move settles, and reports `open-full` at 132.0 degrees.
- `heldout/pickup-lower.txt`: made after that rule was written, and not used to tune anything. The
  Mac is picked up at 18 s and set on a lap, and the lid is pushed back about 21 degrees while the
  Mac is still landing. The rule needs a still moment before the turn and there is none, so the
  turn goes to the base. The lid is lowered at 24 s, and the Mac goes back to the desk at 38 s.
  There the lid's tilt is 97.3 degrees and the replay says 76.8, about 20 degrees low.
- `rapid-lap.txt`: on a lap with the lid at its stop, then lowered to about 10 degrees and opened
  again three times in six seconds. The replay raises no error and ends 0.2 degrees from where it
  began. The base's pitch is never known in this one, so the angle reads 123.5, marked `assumed`,
  with the lid in fact at its stop.

| From | Move | Credited to the lid | Credited to the base | Angle withheld |
|---|---|---|---|---|
| 0 s | On a lap, hands off | 1.0° | 0.5° | |
| 7.5 s | Typing | 0.4° | -6.0° | |
| 15.5 s | Lower the lid, almost shut | -111.0° | 1.7° | |
| 23.5 s | Open the lid | 115.3° | -1.6° | |
| 31.5 s | Lower the lid until the lid sensor trips, then let it up | -107.0° | -3.2° | |
| 39.5 s | Open the lid fast to 61°, and lower it | 0.3° | 0.0° | |
| 47.5 s | Small lid adjustments | 9.2° | 0.0° | |
| 55.5 s | Shift legs, lid untouched | -1.1° | 3.7° | 3 s |
| 63.5 s | Move to a desk, lid untouched | 0.0° | 5.3° | 3.5 s |
| 71.5 s | Hands off | 0.0° | 0.0° | |
| 79.5 s | Swing the lid open and shut fast, leave it ajar | 4.7° | 0.0° | |
| 87.5 s | Move back to the lap, lid untouched | -0.1° | -10.6° | 4 s |
| 95.5 s | Hands off | 0.3° | 0.0° | |

The base's 3.2 degrees in the fifth row is the lid sensor's trip correcting the pitch: until then
the estimator had only guessed that the lap was level, and it was 9 degrees off. On the desk, three
lid moves and two moves of the Mac later, the estimate is 11.3 degrees and the truth is 11.25.

| From | Move | Estimate afterwards | Truth |
|---|---|---|---|
| 1.5 s | On a lap, hands off | 108.7°, base assumed level | not known |
| 10.5 s | Typing | 108.6° | lid untouched |
| 19.5 s | Close the lid and leave it | 0.0°, base pitch -9.7° | 0° |
| 28.5 s | Open the lid fast | 121.2° | not known |
| 40.2 s | Lower the lid | 35.9° | not known |
| 49.1 s | Typing | 35.9° | lid untouched |
| 58.2 s | Shift legs | 35.8°, after 4.5 s withheld | lid untouched |
| 67.2 s | Move to the desk | 35.4°, after 4 s withheld | 34.75° |
| 85.5 s | Open the lid to its stop | 132.1° | 131.45° |
| 94.5 s | Lower the lid | 34.2° | 33.55° |
| 103.6 s | Move back to the lap, gently | 34.3°, after 6 s withheld | lid untouched |

From the closed lid to the desk the estimate drifts by 0.65 degrees. Before the turn rule it drifted
by 4.65, and the gentle move back to the lap added another 4.3.

| At | What came before | Estimate | Truth |
|---|---|---|---|
| 15 s | Put down on the desk while the recording starts | 119.4°, base assumed level | 116.25° |
| 30 s | Moved to a lap, lid untouched | 119.6° | lid untouched |
| 50 s | Moved back to the desk, lid untouched | 119.2° | 116.25° |
| 70 s | Picked up quickly and moved to the lap, lid untouched | 119.3° | lid untouched |
| 95 s | Lid closed, the Mac slept, lid opened | 116.6°, base pitch -9.9° | not known |
| 104 s | Lid pushed slowly to its stop | 132.6° | 131.45° on a desk |
| 138 s | Lid closed, the Mac slept, lid opened | 123.8° | not known |
| 145 s | Lid pushed to its stop | 132.6° | 131.45° on a desk |
| 160 s | Typing | 132.4° | lid untouched |
| 177 s | Moved to the desk, lid untouched | 132.1° | 131.55° |

- The first 3 degrees of error come from the start: the Mac was still being put down, and the
  estimator took that pose as level. It says `assumed` until the lid closes. Three moves of the
  whole Mac then change the estimate by 0.2 degrees.
- The pick-up before 70 s is the one an earlier build got 23 degrees wrong.
- On the lap the stop reads a degree high, because the base sinks further into the lap when the
  lid's weight moves back. With the stop known (`--stop 132`) the estimate is 132.0 there, and 131.4
  on the desk afterwards.

`swift test` replays all five recordings and compares their events with the `.events` file beside
each. The events don't hold the angle. So it also replays to the moments on the desk in the tables
for `lap`, `carry`, `trip` and the held-out run, and fails when the estimate is more than a degree
from the truth. The check after the second lap of the held-out run is allowed 1.5 degrees, because
of the lap.

After a change that is meant to alter the events, write them again and read the difference before
committing it:

```sh
for r in lap trip carry sleep; do
  swift run lidangle --replay recordings/$r.txt --events > recordings/$r.events
done
swift run lidangle --replay recordings/heldout/desk-lap.txt --stop 132 --events \
  > recordings/heldout/desk-lap.events
git diff recordings
```

## How far to trust the figures

Every figure in the tables above comes from a recording the thresholds were tuned on. They show that
the rules fit those four recordings. They don't show what the rules do with a move they haven't met.

Twice a recording was made with a build that had never seen it, and both times it found errors the
tables didn't predict:

- `carry.txt`: the build before it ended 4.65 degrees off at the desk, and a gentle carry added
  another 4.3.
- `sleep.txt`: the build before it was right within 0.2 degrees over three moves of the whole Mac,
  then 23 degrees wrong after a quick pick-up until the lid next closed, and 2.35 degrees low after
  a slow push to the stop on a lap.

Each was then fixed with a rule fitted to that recording. So expect a new kind of move to find a new
error, and read the tables as the best case. Recordings in `recordings/heldout/` are the other kind:
each was made with the build of the day, and its result was written down before anything was
changed. Don't tune on them.

### Held-out run 1

`recordings/heldout/desk-lap.txt` is five and a half minutes between a desk and a lap, recorded live
with this build and the stop saved as 132. Replay it with `--stop 132`. On the desk the truth is the
lid's tilt less 0.55.

| At | What came before | Estimate | Truth | Error |
|---|---|---|---|---|
| 11 s | On the desk, nothing known yet | 119.1°, base assumed level | 118.55° | +0.55° |
| 60 s | Lid closed on the desk, the Mac slept for 4 seconds, lid opened | 121.3° | 121.35° | -0.05° |
| 125 s | To a lap, typing, lid pushed to its stop and pulled to 112°, back to the desk | 112.2° | 111.75° | +0.45° |
| 144 s | Front edge lifted two fingers high for 3 seconds, and set down | 112.3° | 111.88° | +0.44° |
| 165 s | Picked up quickly, held in the air, put down | 112.2° | 112.05° | +0.15° |
| 282 s | To a lap, lid to its stop, lid to 106°, closed, opened to 120°, back to the desk | 118.8° | 117.65° | +1.15° |
| 296 s | Lid opened to its stop | 132.0° | 131.65° | +0.35° |
| 311 s | Lid lowered to 63° | 63.4° | 63.05° | +0.35° |
| 325 s | Lid opened to 117° | 117.0° | 116.65° | +0.35° |

- Once calibrated, the resting estimate is within half a degree of the truth seven times out of
  eight, and 1.15 degrees off once.
- The 1.15 is the lap. It held the base at -8.4 degrees with the lid shut and at -7.0 with the lid
  at its stop. The estimator read the pitch off the shut lid and kept it when the lid opened.
- The last three errors are the saved stop: 132, where this lid stops at 131.65.
- Every event was right. `closed` and `open-full` came when the lid was there, including at the stop
  on the lap. `base-moving` came for all five moves of the whole Mac, 0.7 to 1.1 seconds after four
  of them began, and for nothing else.
- The fifth, the quick pick-up, looked like a lid swing at first. The angle read up to 6.4 degrees
  low for 2.4 seconds before `base-moving` was raised. Then it went back to what it had been.
- While the front edge was held up, the angle read up to 9 degrees high for 4 seconds, and no error
  was raised. It came back exactly when the edge was set down.
