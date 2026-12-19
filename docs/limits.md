# Accuracy and limits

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

[Recordings](recordings.md) has every table, and says how to make a recording of your own.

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
