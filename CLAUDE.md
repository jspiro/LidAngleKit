# LidAngleKit

A Swift package that gives a MacBook's lid angle. `LidAngle` is the library, and `lidangle`
(`Sources/LidAngleCLI`) is its command line front end. The README says what it is for and which
Macs were checked. `docs/how-it-works.md` explains every rule in the estimator and the figures
behind it. Read both before changing `LidEstimator`.

## Checking a change

```sh
swift build
swift test
swiftlint --strict
swift format lint --strict --recursive Sources Tests Package.swift
```

- All four must pass. Never disable a rule or weaken a test to get there.
- CI (`.github/workflows/ci.yml`) runs only the build and the tests, so run the linters yourself.
- `swiftlint` checks one thing: no function has a cyclomatic complexity above 8.
- Lines wrap at 100 columns, in code and in docs.

## How the estimator is developed

The estimator can't be reasoned into being right. Every rule in it came from a recording of a
real movement, and every change is judged on recordings. Work in this order.

1. **Record the movement.** `lidangle --record FILE` writes every sensor reading. A person has to
   move the Mac, so run a guided test (below).
2. **Read the recording before changing code.** Replay it with
   `swift run lidangle --replay FILE --every 0.1 --debug`. It prints the angle, the lid's tilt
   against gravity, the base's pitch, the sideways tilt, and the `rocking` and `moving` flags.
   Write down a timeline of what the person did and what the estimator said.
3. **Write a failing test first.** Put the recording in `recordings/` and assert what is known to
   be true in it. See `Tests/LidAngleTests/MoveTests.swift`.
4. **Change the estimator.** Prefer a rule with a physical reason, such as "a lid can't change the
   sideways tilt", over a threshold fitted to one recording. Put a new threshold in `LidConfig`
   with a doc comment, and add it to `LidConfig.tunable` so `--set NAME=NUMBER` can try values.
5. **Replay everything.** `swift test` replays every recording. `ReplayTests` compares each event
   and its time with the saved `.events` file. `AccuracyTests` checks the angle at moments when
   the truth is known. A saved event or check changes only when the old one was wrong, and the
   reason goes in `docs/recordings.md`.
6. **Break the change on purpose.** Remove or flip the new rule and confirm a test fails. A test
   that still passes proves nothing.
7. **Check it on a run it has never seen.** Freeze the build, record a new guided test, and write
   the result down before changing anything. Report misses as they are.
8. **Write it up.** The rule and its figures go in `docs/how-it-works.md`, the recording in
   `docs/recordings.md`, what it still gets wrong in `docs/limits.md`, and what was tried and
   dropped in `docs/ideas.md`. Add what was learned to `RESEARCH.md`, in order.

### What counts as the truth

- A Mac at rest on a level desk: the lid's tilt against gravity is the hinge angle, less the desk's
  own tilt. Read the desk's tilt off a lid resting shut on it.
- The ends of the hinge's travel: 0 with the lid shut, and the lid's stop when fully open.
- A Mac with a lid angle sensor: the sensor's reading.
- On a lap nothing is known. End a test back on the desk, or at the lid's stop.

### Recordings

- `recordings/*.txt` were used to tune thresholds. `recordings/heldout/` was not. Never tune on a
  held-out recording. Once one has been used to change a rule, it is no longer held out, so move it
  and record a new one.
- `recordings/other-models/` holds recordings from other Macs, as evidence of what their sensors
  do.
- A recording holds sensor readings and wall-clock times, and nothing else. Check that before
  adding one.
- Quote accuracy from held-out runs. Figures from tuned recordings only show that the rules fit
  them.

## Guided tests

A person moves the Mac while a script records and tells them what to do. They are looking at the
Mac and not at the screen, so the script speaks.

- Write the test as a shell script that starts `lidangle SECONDS --record FILE` in the background,
  gives each cue with `say`, writes a timestamp to a marks file after each cue, stops the recorder
  by its pid, and says when it is done. Run `shellcheck` on it first.
- `SECONDS` must be the first argument to `lidangle`. After a flag it is ignored, and the run never
  ends.
- Ask before starting, and say how long it takes. Keep one test under 40 seconds.
- Announce the starting position first, with the surface and the lid's angle: "Mac on the desk,
  screen at about 110 degrees, hands off." Then wait five seconds.
- Give the whole instruction before the cue: "When I say go, pick it up and put it on your lap.
  Go." People start moving as soon as they understand, so leave no pause before "go".
- Name angles and positions: "until it stands straight up, about 90 degrees".
- Say "Done. That test is over." at the end.
- Don't ask for a move that closes the lid unless the sleep is the point. If the Mac will sleep,
  give the instructions for after the wake before it sleeps, and wait five seconds after the wake
  before speaking.
- While the person holds a position they can't see the end of, such as a shut lid, count aloud
  until it is over.
- When the person asks for a step in their own words, keep it. Don't drop it because the answer
  wasn't one of the offered choices.
- On another Mac, show the instructions in a terminal there as well as speaking them.
- Read the recording against the marks afterwards. People act early or do something else. Work
  out what happened from the data, and say so when the test didn't run as written.
- Never run the live `lidangle` unasked: it switches on the Mac's sensors. Check `pgrep -x
  lidangle` first, and stop only a process you started, by its pid. Two copies can run at once.
  They share the sensors and both get the faster rate.

## Other Macs

- `lidangle --support` says what a Mac has. A lid angle sensor is always the source when there is
  one, and nothing is estimated there.
- A Mac can't report where its accelerometer is. A new model is tried by hand, as
  `docs/sensors.md` describes, and then added to `LidSupport.checked`.
- Copy only the built binary to another Mac. Remove test files from it afterwards.

## Writing

Docs, comments and messages use plain words, short sentences and the present tense. Say what
something does and what was measured. No em dashes. Put commands, flags and settings in backticks.
State what wasn't checked.

- A message from `lidangle` starts with `lidangle: ` and says what happened, why, what was left
  untouched, and the command to run next.
- A comment says only what the code can't: a reason, a constraint, a measured figure.
- Tests are Swift Testing functions named as sentences about behaviour.

## Git

Commit subjects are a plain descriptive sentence, with no `feat:` or `fix:` prefix. Stage paths one
by one. Nothing personal goes in the repo: no host names, home paths or addresses.
