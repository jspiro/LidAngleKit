import Foundation
import LidAngle
import Testing
import simd

// Moves of the whole Mac with scripted readings, so the true hinge angle is known. Most are about
// a lid turned just after the Mac is set down, while base-moving still stands.

/// A Mac whose pose follows a script. It feeds an estimator what the sensors in its lid would
/// read, 100 times a second, and steps it ten times a second.
private final class ScriptedMac {
  let estimator: LidEstimator
  private var tilt: Double  // the lid's angle against gravity, in degrees
  private var roll = 0.0  // the sideways tilt, in degrees
  private var readings = 0

  init(lidAt tilt: Double, config: LidConfig = LidConfig()) {
    self.tilt = tilt
    estimator = LidEstimator(config: config)
  }

  private var gravity: Vec {
    let turned = (tilt - 90) * .pi / 180
    let side = roll * .pi / 180
    return Vec(sin(side), -cos(side) * cos(turned), -cos(side) * sin(turned))
  }

  /// Turns the lid's tilt and the sideways tilt by these degrees, evenly over some seconds. With
  /// no degrees it rests.
  func turn(tilt byTilt: Double = 0, roll byRoll: Double = 0, seconds: Double) {
    let count = Int((seconds * 100).rounded())
    for _ in 0..<count {
      let before = gravity
      tilt += byTilt / Double(count)
      roll += byRoll / Double(count)
      feed(after: before)
    }
  }

  /// Sends nothing for some seconds, as a sleeping Mac does, while the lid's tilt changes.
  func sleep(seconds: Double, tilt byTilt: Double) {
    readings += Int((seconds * 100).rounded())
    tilt += byTilt
  }

  /// Rests until the move is over, and returns the angle the estimator then gives.
  func settledAngle() throws -> Double {
    turn(seconds: 3)
    return try #require(estimator.angle)
  }

  // Gravity is fixed in the world. The gyroscope reads the turn that carries it from one reading
  // to the next in the sensors' frame.
  private func feed(after before: Vec) {
    readings += 1
    let t = Double(readings) / 100
    let now = gravity
    let rate = simd_cross(now - before, simd_normalize(now + before)) * (100 * 180 / .pi)
    estimator.gyro(rate, at: t)
    estimator.accel(now, at: t)
    if readings % 10 == 0 { estimator.step(at: t) }
  }
}

extension ScriptedMac {
  /// Carries the Mac for two seconds to a lap pitched 10° down at the front, and rests it there
  /// for a third of a second. base-moving still stands.
  fileprivate func carryToALap() {
    turn(tilt: -5, roll: 20, seconds: 1)
    turn(tilt: -5, roll: -22, seconds: 1)
    turn(seconds: 0.3)
  }
}

/// A Mac that has rested on a level desk with its lid at 100°, and has just been carried to a
/// lap.
private func carriedToALap(config: LidConfig = LidConfig()) -> ScriptedMac {
  let mac = ScriptedMac(lidAt: 100, config: config)
  mac.turn(seconds: 2)
  mac.carryToALap()
  return mac
}

@Test func aLidTurnedJustAfterTheMacIsSetDownIsGivenToTheLidWhenTheMoveSettles() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  #expect(mac.estimator.problem == .baseMoving)
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}

@Test func theTurnGoesBackToTheBaseWhenTheMacIsMovedOnAfterwards() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  mac.turn(seconds: 0.3)
  mac.turn(roll: 5, seconds: 0.25)
  #expect(abs(try mac.settledAngle() - 100) < 0.1)
}

// The one time a base turns this far in the recordings, its sideways tilt changes by 3.3°.
@Test func aTurnThatLeavesTheSidewaysTiltChangedStaysWithTheBase() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, roll: 2.5, seconds: 0.4)
  #expect(abs(try mac.settledAngle() - 100) < 0.1)
}

// A base set down about its rear edge turns about the hinge axis too, by less than a lid is
// adjusted.
@Test func aSmallTurnAsTheMacIsSetDownStaysWithTheBase() throws {
  let mac = carriedToALap()
  mac.turn(tilt: -8, seconds: 0.3)
  #expect(abs(try mac.settledAngle() - 100) < 0.1)
}

// A base set down in two steps turns as far as a lid is adjusted, but not in one go.
@Test func twoSmallTurnsWithARestBetweenThemStayWithTheBase() throws {
  let mac = carriedToALap()
  mac.turn(tilt: -8, seconds: 0.3)
  mac.turn(seconds: 0.3)
  mac.turn(tilt: -8, seconds: 0.3)
  #expect(abs(try mac.settledAngle() - 100) < 0.1)
}

@Test func theLidTurnSettingDecidesHowSmallATurnIsGivenToTheLid() throws {
  var config = LidConfig()
  let known = config.set("lidTurn", 5)
  #expect(known)
  let mac = carriedToALap(config: config)
  mac.turn(tilt: -8, seconds: 0.3)
  #expect(abs(try mac.settledAngle() - 92) < 0.1)
}

@Test func aBriefPauseInTheTurnDoesNotMakeItTwoSmallTurns() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 10, seconds: 0.2)
  mac.turn(seconds: 0.03)
  mac.turn(tilt: 10, seconds: 0.2)
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}

@Test func aSecondTurnBeforeTheMoveSettlesIsTheLidsToo() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.3)
  mac.turn(seconds: 0.2)
  mac.turn(tilt: -17, seconds: 0.3)
  #expect(abs(try mac.settledAngle() - 103) < 0.1)
}

@Test func aLidStillTurningWhenTheMoveSettlesIsGivenTheWholeTurn() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 30, seconds: 1.5)
  #expect(mac.estimator.problem == nil)
  #expect(abs(try mac.settledAngle() - 130) < 0.1)
}

// The second move tips the base 16° and ends with the sideways tilt the first one ended with. A
// pose kept from the first move would make that the lid's.
// The move settles about 1.3 s into this turn, when the sideways tilt is 1.8° off. The 21° turned
// by then stays with the base. What is turned after that is the lid's as ever.
@Test func aTurnStillGoingWhenTheMoveSettlesStaysWithTheBaseIfTheSidewaysTiltChanged() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 40, roll: 3.5, seconds: 2.5)
  #expect(abs(try mac.settledAngle() - 119) < 3)
}

@Test func aLaterMoveDoesNotGiveATurnToTheLidFromAPoseOfTheMoveBefore() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
  mac.turn(tilt: -8, roll: 20, seconds: 1)
  mac.turn(tilt: -8, roll: -20, seconds: 1)
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}

@Test func aHingeAngleSetByHandDuringTheMoveIsKeptWhenItSettles() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  mac.turn(seconds: 0.3)
  mac.estimator.calibrate(hinge: 120, source: "test")
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}

@Test func aResetDuringTheMoveStillTakesTheBaseToBeLevelWhenItSettles() throws {
  let mac = carriedToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  mac.turn(seconds: 0.3)
  mac.estimator.reset()
  // The lid sits 110° against gravity: 100° on the desk, 10° less on the lap, 20° more turned.
  #expect(abs(try mac.settledAngle() - 110) < 0.1)
}

// After a silence the accelerometer's word is taken afresh, and the jump is the lid's already.
@Test func aLidOpenedWhileTheSensorsWereSilentIsCountedOnce() throws {
  let mac = carriedToALap()
  mac.sleep(seconds: 1, tilt: 20)
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}

@Test func aTurnWhileTheLidSensorSaysClosedStaysWithTheBase() throws {
  let mac = ScriptedMac(lidAt: 0)
  mac.estimator.lid(closed: true, at: 0)
  mac.turn(seconds: 2)
  mac.carryToALap()
  mac.turn(tilt: 20, seconds: 0.4)
  #expect(try mac.settledAngle() == 0)
  #expect(mac.estimator.position == .closed)
}

// The lid opens from 80° to 120° on the desk, and the Mac is picked up three tenths of a second
// later, before the lid has been seen at rest.
@Test func aBigCleanTurnOfTheLidJustBeforeTheMacIsPickedUpStaysTheLids() throws {
  let mac = ScriptedMac(lidAt: 80)
  mac.turn(seconds: 2)
  mac.turn(tilt: 40, seconds: 0.4)
  mac.turn(seconds: 0.3)
  mac.carryToALap()
  #expect(abs(try mac.settledAngle() - 120) < 0.1)
}
