# Ideas

## Tried and dropped

- **The trackpad's accelerometer.** The internal keyboard and trackpad have an interface named
  `tp-accel`, a second HID device on usage page 0xFF00, usage 3, with a 108-byte input report (ID
  0xC0). It sits in the base, so base gravity against lid gravity would give the hinge angle on any
  surface with no calibration. It opens without root but has never sent a report. Listening while
  clicking the trackpad, asking for its input and feature reports (both fail with 0xe00002bc), and
  setting `ReportInterval` all did nothing. It probably needs a vendor command through another
  trackpad interface. Guessing commands at the trackpad's firmware was not tried, and neither was
  the same probe as root.
- **The fused motion devices.** `devmotion3` and `devmotion6` (usage page 0xFF0C) come from the same
  chip in the lid, so they can't say anything about the base. They sent no reports when opened.
- **Pausing on any turning off the hinge axis.** See [Lid or base](how-it-works.md#lid-or-base). It
  was too eager on a lap.
- **Sideways tilt from the accelerometer.** See [From gravity to an
  angle](how-it-works.md#from-gravity-to-an-angle). A shove reads as tilt.
- **A sensor mounted off the hinge axis.** If the gyroscope's x axis were a few degrees off the
  hinge, fast lid swings would leak into roll. Fitting the axis to a recording gave 0.5 degrees, and
  correcting for it changed nothing.
- **The lid sensor's news on opening.** See [Working out the base's
  pitch](how-it-works.md#working-out-the-bases-pitch). It is late.
- **Crediting every rocking moment to the base.** After a fast swing on a lap the base settles back
  by 2.5 degrees, with roll. Crediting that to the base is right in itself, but the kick that came
  before it was counted as the lid's, so the angle ended 2.5 degrees high after every swing. See "A
  turn of the lid" under [Lid or base](how-it-works.md#lid-or-base).
- **Roll rate alone as the sign of a move.** A gentle carry never reached 10°/s for long enough. The
  change in sideways tilt catches it, and the accelerometer catches the lift before either.
- **Switching the sensors on through the drivers.** It leaves them running after a crash, and two
  apps doing it stop each other. See [Sharing the sensors](sensors.md#sharing-the-sensors).
- **Putting the sensors back as they were found.** The drivers' settings can't be read, so there is
  nothing to put back.

## Not built

For accuracy:

- **Fit out the accelerometer's offset during setup.** The length of the gravity vector reads
  between 0.990 and 1.002 depending on the lid's position, so the sensor has a small offset. Setup
  already sweeps the lid three times. The (y, z) points from those sweeps should lie on a circle of
  radius 1 around zero. Fitting the circle's centre gives the offset, and removing it should take a
  few tenths of a degree of error out of every reading.
- **Tell a lid swing from a base pitch by how the sensor is pushed.** The sensor sits a fixed
  distance above the hinge. When the lid swings, the sensor rides a circle of that radius, and a
  point on a circle feels a small push that depends on the radius and the turn rate. When the whole
  Mac tips, the sensor rides a bigger circle around the base's feet, so the push is different for
  the same turn rate. The push is tiny for slow moves, so this is noisy. It also can't help with
  lifting the front edge, because that pivots at the back edge where the hinge is, and the two
  circles are the same.
- **Track a range for the base's pitch, not one number.** Every resting reading says the pitch lies
  between the reading minus the stop and the reading itself. Keeping the overlap of those ranges
  gives honest error bars. Today's limit correction is the same idea with the range collapsed to the
  value nearest level.
- **A lower report rate while nothing moves.** Ask for 10 reports a second at rest and 100 as soon
  as one shows turning. The switch takes under 10 milliseconds. Every threshold here was measured at
  100, and the saving is small (see [Sharing the sensors](sensors.md#sharing-the-sensors)), so it
  wasn't built.
- **Notice an accelerometer in the base.** On a model nobody checked, the estimate may be reading a
  sensor that never turns with the lid. When the lid sensor says the lid has opened and the tilt
  hasn't changed, that is what happened. The estimator could raise an error then, after one close
  and open.
- **A small adjustment just after the Mac is set down.** A lid turned less than 15 degrees before
  the move has settled goes to the base, because a base set down by one edge turns as far. Nothing
  in the lid's sensors tells the two apart yet.
- **A floor while the lid sensor says open.** An open lid sensor means the hinge is above the trip
  angle. A resting estimate below that could be raised to it. It would gain a degree or two.

Other ways to measure the angle, all worse:

- **The camera.** It is in the lid, so the horizon or a face gives the lid's pitch. It sees the same
  thing the accelerometer does, at a cost in power and privacy.
- **Sound.** A chirp near the top of hearing from the speakers, reflected off the display into the
  microphones, depends on the hinge angle and not on gravity. It would need tuning per model and a
  quiet room.
- **The ambient light sensor.** Its reading shifts with the lid's angle, but far more with the
  room's lighting.
- **Gyroscope alone.** Integrating the turn rate from the last close drifts within minutes.
