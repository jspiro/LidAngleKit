import Foundation
import simd

// LidEstimator turns accelerometer and gyroscope samples from a MacBook's lid into a hinge angle.
//
// It is pure: no sensors, no clock, no files. Feed it samples and lid events with their times, call
// step(at:) about ten times a second, then read the angle or listen for events. The front end and
// the replay of recordings drive it the same way, so a recording replays to the same answer.
//
// The sensors only know how the lid sits against gravity. That is the hinge angle plus the base's
// pitch. So the estimator keeps a running value for the base's pitch, and decides moment by moment
// whether a turn about the hinge axis was the lid or the base.
//
// Some MacBooks have a lid angle sensor of their own. Feed its readings to sensor(_:at:) and the
// angle is the sensor's, with the same events and nothing estimated.

/// A reading or a direction in the sensors' frame: x along the hinge, y and z across it.
public typealias Vec = SIMD3<Double>

/// Why no angle is reported.
public enum LidProblem: String {
  case noData = "no-data"
  case onSide = "on-side"
  case baseMoving = "base-moving"
  case shaking
  case oddPosition = "odd-position"

  /// What to tell a person, as a sentence.
  public var message: String {
    switch self {
    case .noData: return "The sensors stopped sending."
    case .onSide: return "The Mac is on its side, so the lid angle can't be read."
    case .baseMoving: return "The Mac is being moved. The angle comes back when it settles."
    case .shaking: return "The Mac has been shaking for 10 seconds, so the angle has drifted."
    case .oddPosition: return "The base is tilted more than 60°, so the lid angle is a guess."
    }
  }
}

/// Where the lid is, to within `LidConfig.margin` of each end of its travel.
public enum LidPosition: String {
  case closed
  case partlyOpen = "partly-open"
  case openFull = "open-full"
}

/// How the angle is known: measured, or estimated with the base's pitch trusted this far.
public enum LidQuality: String {
  case assumed  // the base is taken to be level, or carried from that guess
  case calibrated  // its pitch was worked out from a closed lid or an end of the hinge's travel
  case carried  // calibrated, then carried through a move of the whole Mac
  case measured  // read from the Mac's own lid angle sensor, so nothing is estimated
}

/// What `LidEstimator.onEvent` reports.
public enum LidEvent {
  /// The lid moved to another position.
  case position(LidPosition)
  /// A problem was raised, or nil when the last one cleared.
  case problem(LidProblem?)
  /// The lid stop was measured, in degrees. Save it and pass it back in `LidConfig.stop`.
  case stopLearned(Double)
  /// The lid sensor's trip angle was measured, in degrees. Save it for `LidConfig.trip`.
  case tripLearned(Double)
}

extension LidEvent: CustomStringConvertible {
  /// The event as one line of text, such as `event closed`, `error base-moving: …` or `ok`.
  public var description: String {
    switch self {
    case .position(let position): return "event " + position.rawValue
    case .problem(let problem): return problem.map { "error \($0.rawValue): \($0.message)" } ?? "ok"
    case .stopLearned(let stop): return String(format: "learned lid-stop %.0f", stop)
    case .tripLearned(let trip): return String(format: "learned lid-sensor-trip %.1f", trip)
    }
  }
}

/// The lid stop and every threshold the estimator uses. The defaults were measured on one
/// Mac17,11 at 100 reports a second.
public struct LidConfig {
  /// No MacBook lid opens further than this, in degrees.
  public static let maxStop = 135.0
  /// A measured stop below this is suspect, in degrees.
  public static let minStop = 130.0

  /// Where the lid stops, in degrees.
  public var stop = LidConfig.maxStop
  /// True when `stop` was measured or given. False while it is the default.
  public var stopKnown = false
  /// True when the caller gave `stop`, so the estimator never learns another.
  public var stopFixed = false
  /// The hinge angle at which the lid sensor says closed, in degrees.
  public var trip = 2.3
  /// Seconds the lid sensor's news takes to arrive.
  public var tripLatency = 0.04
  /// How far `closed` and `open-full` reach from each end of the travel, in degrees.
  public var margin = 5.0
  /// Seconds the lid must stay in a new position before it is reported.
  public var positionHold = 0.5
  /// Seconds for gravity to pull the gyroscope's estimate back.
  public var gravityTau = 0.5
  /// Turning off the hinge axis, in °/s, above which the base may be rocking.
  public var wobbleFloor = 2.5
  /// The share of the hinge-axis rate that turning off the axis must also pass to be rocking.
  public var wobbleRatio = 0.2
  /// Seconds a burst of turning off the hinge axis keeps counting as rocking.
  public var wobbleHold = 0.2
  /// Turning about the hinge axis, in °/s, that is a lid being turned by hand.
  public var turnRate = 15.0
  /// Turning about the hinge axis, in °/s, that is a swing, which ends in a knock.
  public var swingRate = 40.0
  /// Seconds the base takes to settle after the lid stops.
  public var swingSettle = 0.7
  /// Average roll, in °/s, that means the whole Mac is being moved.
  public var moveRoll = 10.0
  /// Seconds the roll average runs over.
  public var moveTau = 0.4
  /// A change in sideways tilt within 2 seconds, in degrees, that means the Mac is being moved.
  public var moveTilt = 3.0
  /// The accelerometer's distance from 1 g, smoothed and with no swing to explain it, that
  /// means the Mac is being moved.
  public var moveShake = 0.12
  /// Seconds of calm that end a move.
  public var settleTime = 1.0
  /// A turn about the hinge axis, in degrees, too far for a base tipped up or set down by one
  /// edge, so it is the lid's.
  public var lidTurn = 15.0
  /// A base pitched further than this, in degrees, is an odd position.
  public var oddPitch = 60.0

  /// The settings `set(_:_:)` can change, by name.
  public static let tunable: [String: WritableKeyPath<LidConfig, Double>] = [
    "stop": \.stop, "trip": \.trip, "tripLatency": \.tripLatency, "margin": \.margin,
    "positionHold": \.positionHold, "gravityTau": \.gravityTau, "turnRate": \.turnRate,
    "moveShake": \.moveShake, "wobbleFloor": \.wobbleFloor, "wobbleRatio": \.wobbleRatio,
    "wobbleHold": \.wobbleHold, "swingRate": \.swingRate, "swingSettle": \.swingSettle,
    "moveRoll": \.moveRoll, "moveTau": \.moveTau, "moveTilt": \.moveTilt,
    "settleTime": \.settleTime, "lidTurn": \.lidTurn, "oddPitch": \.oddPitch,
  ]

  /// Makes a configuration with the defaults and no known lid stop.
  public init() {}

  /// Sets one tunable setting by name. Returns false, and changes nothing, when no setting
  /// has that name.
  public mutating func set(_ name: String, _ value: Double) -> Bool {
    guard let path = LidConfig.tunable[name] else { return false }
    self[keyPath: path] = value
    return true
  }
}

/// Turns readings from the lid's accelerometer, gyroscope and lid sensor into a hinge angle.
///
/// Feed it readings with `accel`, `gyro` and `lid`, call `step` about ten times a second, and
/// read `angle` or listen on `onEvent`. It has no clock and no threads: call it from one thread.
///
/// On a Mac with a lid angle sensor, feed it `sensor` in place of the other three. The angle is
/// then the sensor's, and the events are the same.
public final class LidEstimator {
  /// The lid stop and the thresholds. They can be changed while running.
  public var config: LidConfig
  /// Called for each change of position, each problem raised or cleared, and each value learned.
  public var onEvent: (LidEvent) -> Void = { _ in }

  /// Why no angle is reported, or nil when one is.
  public private(set) var problem: LidProblem?
  /// The last position reported, or nil before the first.
  public private(set) var position: LidPosition?
  /// How the angle is known: measured, or estimated with the base's pitch trusted this far.
  public var quality: LidQuality { measured == nil ? trust : .measured }
  /// What the calibration came from, in words, such as "closed lid".
  public private(set) var source = ""
  /// The base's pitch, in degrees.
  public private(set) var basePitch = 0.0
  /// The lid's angle against gravity, in degrees. On a level base this is the hinge angle.
  public private(set) var gravityAngle = 0.0
  /// The sideways tilt of the hinge axis, in degrees.
  public private(set) var roll = 0.0
  /// Turning about the hinge axis, in °/s.
  public private(set) var pitchRate = 0.0
  /// Turning that tilts the hinge axis, in °/s.
  public private(set) var rollRate = 0.0
  /// Turning about the vertical, in °/s.
  public private(set) var yawRate = 0.0
  /// The last accelerometer reading, in g.
  public private(set) var lastAccel = Vec()
  /// How far the accelerometer's length is from 1 g.
  public private(set) var accelDeviation = 0.0
  /// True while the whole Mac is being moved.
  public private(set) var moving = false
  /// True while the base is rocking in place.
  public private(set) var wobbling = false
  /// Seconds without turning or shaking. With a lid angle sensor, seconds its reading has held.
  public private(set) var quiet = 0.0
  /// True when the lid sensor says closed and nothing has contradicted it.
  public private(set) var lidShut = false
  /// The time of the last reading or step, in the sensors' seconds. Inside `onEvent` it is the
  /// time of the event.
  public private(set) var clock = 0.0

  // How the Mac sits: the lid's angle against gravity and the sideways tilt, in degrees.
  private typealias Pose = (tilt: Double, roll: Double)

  private var gravity: Vec?
  private var bias = Vec()
  private var biasKnown = false
  private var slow = Vec()
  private var steady = 0.0
  private var lastGyro: Double?
  private var lastAccelTime: Double?
  private var lastSample: Double?
  private var stale = false  // the gyroscope missed a stretch, so its estimate of gravity is old
  private var gravityError = 0.0  // degrees between the estimate and what the accelerometer sees
  private var silent = false
  private var offRate = 0.0  // turning about the two axes a lid can't turn about, °/s
  private var offHold = 0.0
  private var pitchLevel = 0.0
  private var moveLevel = 0.0
  private var calm = 0.0
  private var untrusted = 0.0
  private var disagree = 0
  private var odd = false
  private var past = [(hinge: Double, rest: Bool)]()  // the last five seconds, one a step
  private var tilts = [Double]()  // the sideways tilt over the last two seconds, one a step
  private var sinceTurn = Double.infinity  // seconds since the lid was last being turned by hand
  private var sinceSwing = Double.infinity  // seconds since the lid was last being swung
  private var shake = 0.0  // the accelerometer's distance from 1 g, smoothed
  private var turnTravel = 0.0  // degrees turned about the hinge axis since the last rest
  private var offTravel = 0.0  // degrees turned about the other two axes since then
  private var zoneHeld = 0.0  // seconds the lid has been in a position not yet reported
  private var rockedSinceShut = false  // the base rocked since the lid last rested shut
  private var shutRoll = 0.0  // the sideways tilt when it did
  private var lastStep: Double?
  private var credits = [(t: Double, turn: Double)]()  // what rocking gave the base lately
  private var stillPose: Pose?  // in a move, the pose when nothing was last turning
  private var landing: Pose?  // in a move, the pose the base came to rest in
  private var lidFlag = false
  private var shutBeforeReady = false
  private var settledShut = false
  private var slowClose = false
  private var trust = LidQuality.assumed  // how far the base's pitch can be trusted
  private var measured: Double?  // the lid angle sensor's last reading, on a Mac that has one

  /// Makes an estimator that takes the base to be level until it learns otherwise.
  public init(config: LidConfig = LidConfig()) { self.config = config }

  /// True once the first accelerometer or lid angle sensor reading has arrived.
  public var ready: Bool { gravity != nil || measured != nil }
  /// The lid angle sensor's reading, or else the raw estimate of the hinge angle, in degrees. The
  /// estimate can pass either end of the travel for a moment.
  public var hinge: Double { measured ?? gravityAngle - basePitch }
  /// The hinge angle to report. Nil while a problem stands. An estimate is kept within the
  /// hinge's travel. A lid angle sensor's reading is given as it is.
  public var angle: Double? {
    guard ready, problem == nil else { return nil }
    return measured ?? min(max(hinge, 0), config.stop)
  }
  /// True when nothing has turned or shaken for half a second.
  public var atRest: Bool { quiet >= 0.5 }

  // MARK: Samples

  /// Takes an accelerometer reading, in g, with the sensor's time in seconds.
  public func accel(_ a: Vec, at t: Double) {
    clock = t
    guard measured == nil else { return }
    let dt = min(0.25, max(0, t - (lastAccelTime ?? t)))
    lastAccelTime = t
    lastSample = t
    lastAccel = a
    accelDeviation = abs(simd_length(a) - 1)
    shake += (accelDeviation - shake) * (1 - exp(-dt / 0.15))
    // Gravity can only be read while the sensor isn't accelerating.
    let trusted = accelDeviation < 0.03
    untrusted = trusted ? 0 : untrusted + dt
    if trusted { correct(toward: simd_normalize(a), dt, at: t) }
  }

  /// Takes a gyroscope reading, in degrees a second, with the sensor's time in seconds.
  public func gyro(_ w: Vec, at t: Double) {
    clock = t
    guard measured == nil else { return }
    let gap = max(0, t - (lastGyro ?? t))
    let dt = min(0.25, gap)
    lastGyro = t
    lastSample = t
    // After a sleep the lid can be anywhere. Take the accelerometer's word for it.
    if gap > 0.5 {
      stale = true
      quiet = 0
    }
    guard let was = gravity, !stale else { return }
    learnBias(w, dt)
    let rate = w - bias
    // Gravity is fixed in the world, so in the turning sensor's frame it turns the other way.
    let g = simd_normalize(was - simd_cross(rate * (.pi / 180), was) * dt)
    gravity = g
    split(rate, g)
    let before = gravityAngle
    readAngles(g)
    credit(turn(from: before, to: gravityAngle), dt, at: t)
    watchForMove(dt)
    let still = simd_length(rate) < 2 && accelDeviation < 0.03 && gravityError < 1.5
    quiet = still ? quiet + dt : 0
    trackTravel(dt)
  }

  // How far the Mac has turned since it last rested: about the hinge axis, and about the others.
  private func trackTravel(_ dt: Double) {
    if atRest {
      turnTravel = 0
      offTravel = 0
    }
    turnTravel += abs(pitchRate) * dt
    offTravel += offRate * dt
  }

  /// The lid sensor's state. Closing is announced on time. Opening can be announced seconds late.
  public func lid(closed: Bool, at t: Double) {
    clock = t
    guard measured == nil else { return }
    guard closed != lidFlag else { return }
    lidFlag = closed
    lidShut = closed
    settledShut = false
    guard closed else { return }
    guard ready else {
      shutBeforeReady = true
      return
    }
    slowClose = pitchLevel < 10
    // The sensor trips with the lid still slightly open. Its news takes a moment to arrive, so a
    // lid that is closing fast has gone further by now, and a slammed lid is already shut.
    calibrate(hinge: max(0, config.trip - config.tripLatency * pitchLevel), source: "closing lid")
  }

  /// Takes a reading from the Mac's own lid angle sensor, in degrees, on a Mac that has one. From
  /// the first reading on, the angle is the sensor's and `quality` is `measured`. The motion
  /// sensors and the lid sensor are ignored after that, so there is no need to feed them.
  public func sensor(_ degrees: Double, at t: Double) {
    clock = t
    let dt = min(0.5, max(0, t - (lastSample ?? t)))
    quiet = degrees == measured ? quiet + dt : 0
    lastSample = t
    measured = degrees
    lidShut = false
  }

  /// Applies what is known and reports what changed. Call it about ten times a second, with
  /// the sensors' time in seconds.
  public func step(at t: Double) {
    clock = t
    silent = lastSample.map { t - $0 > 1 } ?? true
    if ready && !silent && !moving { useKnownAngles() }
    if ready { remember() }
    report(at: t)
  }

  private func useKnownAngles() {
    // A lid angle sensor leaves nothing to work out but where the lid stops.
    guard measured == nil else {
      learnStop()
      return
    }
    if lidShut {
      shutLid()
    } else {
      limits()
      learnStop()
    }
    if atRest { odd = abs(basePitch) > config.oddPitch }
  }

  private func remember() {
    past.append((hinge, atRest))
    if past.count > 50 { past.removeFirst() }
    // A swung lid knocks the base sideways a little. That isn't the Mac being moved.
    if sinceSwing <= config.swingSettle { tilts.removeAll() }
    tilts.append(roll)
    if tilts.count > 20 { tilts.removeFirst() }
    // Only the base can change the sideways tilt. A few degrees of it within two seconds means
    // the whole Mac is being moved, however gently.
    if !moving && tiltSpan(steps: 20) > config.moveTilt { startMove() }
  }

  private func tiltSpan(steps: Int) -> Double {
    let recent = tilts.suffix(steps)
    return (recent.max() ?? 0) - (recent.min() ?? 0)
  }

  // MARK: Calibration

  /// Says what the hinge angle is right now. The base's pitch follows from it.
  public func calibrate(hinge known: Double, source from: String) {
    basePitch = gravityAngle - known
    trust = .calibrated
    source = from
    forgetLanding()
  }

  /// Forgets what is known about the base, and takes it to be level.
  public func reset() {
    basePitch = 0
    trust = .assumed
    source = ""
    forgetLanding()
  }

  // MARK: Gravity

  private func correct(toward seen: Vec, _ dt: Double, at t: Double) {
    guard let g = gravity, !stale, !lostTrack(g, seen) else {
      adopt(seen)
      return
    }
    gravityError = acos(min(1, simd_dot(g, seen))) * 180 / .pi
    if lastGyro.map({ t - $0 > 0.5 }) ?? true {
      follow(seen, from: g, dt)
      return
    }
    gravity = simd_normalize(g + (seen - g) * (1 - exp(-dt / config.gravityTau)))
  }

  // With no gyroscope the accelerometer is all there is. Follow it closely, and credit every turn
  // to the lid, because nothing tells the lid from the base.
  private func follow(_ seen: Vec, from g: Vec, _ dt: Double) {
    let next = simd_normalize(g + (seen - g) * (1 - exp(-dt / 0.06)))
    let turned = acos(min(1, simd_dot(g, next))) * 180 / .pi
    gravity = next
    readAngles(next)
    quiet = turned < 5 * dt && accelDeviation < 0.03 ? quiet + dt : 0
  }

  // After a wake, or a long run on the gyroscope alone, the estimate can be far from what the
  // accelerometer sees. Five such readings in a row mean the estimate is lost.
  private func lostTrack(_ g: Vec, _ seen: Vec) -> Bool {
    disagree = simd_dot(g, seen) < cos(20 * Double.pi / 180) ? disagree + 1 : 0
    return disagree >= 5
  }

  // Takes the accelerometer's word for gravity. The jump in angle goes to the lid: a lid that
  // opened while the Mac slept is the usual cause.
  private func adopt(_ seen: Vec) {
    let rollBefore = gravity == nil ? nil : Optional(roll)
    gravity = seen
    stale = false
    disagree = 0
    gravityError = 0
    readAngles(seen)
    forgetLanding()
    // A different sideways tilt means the base moved while nothing was watching.
    if let was = rollBefore, abs(roll - was) > 3 { reset() }
  }

  private func readAngles(_ g: Vec) {
    gravityAngle = 90 + atan2(-g.z, -g.y) * 180 / .pi
    roll = asin(max(-1, min(1, g.x))) * 180 / .pi
  }

  private func turn(from a: Double, to b: Double) -> Double {
    let d = b - a
    return d > 180 ? d - 360 : (d < -180 ? d + 360 : d)
  }

  // The gyroscope reads a little off zero at rest. Learn that offset while its reading holds
  // steady.
  private func learnBias(_ w: Vec, _ dt: Double) {
    slow += (w - slow) * (1 - exp(-dt / 1.0))
    let near = !biasKnown || simd_length(w - bias) < 1.5
    steady = near && simd_length(w - slow) < 1 && accelDeviation < 0.02 ? steady + dt : 0
    guard steady > 0.5 else { return }
    bias += (w - bias) * (1 - exp(-dt / 2.0))
    biasKnown = true
  }

  // MARK: Lid or base

  // Turning splits three ways. About the vertical it is harmless, because it changes no tilt.
  // About the hinge axis it is the lid opening, or the base pitching. The rest is roll, the hinge
  // axis itself tilting, which only the base can do.
  private func split(_ rate: Vec, _ g: Vec) {
    guard abs(g.x) < 0.98 else {
      pitchRate = 0
      rollRate = 0
      yawRate = 0
      offRate = 0
      return
    }
    let hingeAxis = Vec(1, 0, 0)
    let level = simd_normalize(hingeAxis - g * simd_dot(hingeAxis, g))
    pitchRate = simd_dot(rate, level)
    rollRate = simd_dot(rate, simd_cross(g, level))
    yawRate = simd_dot(rate, g)
    offRate = (rollRate * rollRate + yawRate * yawRate).squareRoot()
  }

  // Credits a turn about the hinge axis to the lid or to the base. A lid has one hinge, so it turns
  // about that axis and no other: at most 6% as far about the other two, measured. A base rocking
  // on a lap or being carried turns about all three. So while the turning off the hinge axis is
  // high, both on its own and next to the hinge-axis rate, the turn is the base's.
  private func credit(_ turned: Double, _ dt: Double, at t: Double) {
    offHold = max(offHold * exp(-dt / config.wobbleHold), offRate)
    pitchLevel += (abs(pitchRate) - pitchLevel) * (1 - exp(-dt / 0.1))
    moveLevel += (abs(rollRate) - moveLevel) * (1 - exp(-dt / config.moveTau))
    let rocking = offHold > max(config.wobbleFloor, config.wobbleRatio * pitchLevel)
    watchForTurn(rocking, dt, at: t)
    wobbling = rocking && sinceTurn > config.swingSettle
    if moving {
      basePitch += turned
      watchForLanding()
    } else if wobbling {
      creditBase(turned, at: t)
    }
  }

  // A hand turning the lid on a lap disturbs the base: a nudge as it takes hold, a kick while the
  // lid turns, and a settling back when the lid stops. The kick hides under the turn and is
  // counted as the lid's. So the nudge and the settling are counted as the lid's too, and they
  // cancel. A fast turn is a swing, which ends in a knock.
  private func watchForTurn(_ rocking: Bool, _ dt: Double, at t: Double) {
    let turning = pitchLevel > config.turnRate && !rocking
    if turning && sinceTurn > config.swingSettle { takeBackCredits(at: t) }
    sinceTurn = turning ? 0 : sinceTurn + dt
    sinceSwing = turning && pitchLevel > config.swingRate ? 0 : sinceSwing + dt
  }

  private func creditBase(_ turned: Double, at t: Double) {
    rockedSinceShut = true
    basePitch += turned
    credits.append((t, turned))
    credits.removeAll { t - $0.t > 0.5 }
  }

  private func takeBackCredits(at t: Double) {
    basePitch -= credits.filter { t - $0.t <= 0.5 }.reduce(0) { $0 + $1.turn }
    credits.removeAll()
  }

  // While the whole Mac is being moved the lid is taken not to move at all: someone carrying a
  // Mac is rarely adjusting its lid. The exception is a lid turned once the base has landed, which
  // endMove gives to the lid.
  private func watchForMove(_ dt: Double) {
    calm = moveLevel < config.moveRoll / 2 ? calm + dt : 0
    if moving && settled { endMove() }
    if !moving && (moveLevel > config.moveRoll || lifted) { startMove() }
  }

  // A move is over after a second with little roll, a steady sideways tilt and a quiet
  // accelerometer.
  private var settled: Bool {
    calm >= config.settleTime && tiltSpan(steps: 10) < config.moveTilt / 2
      && shake < config.moveShake / 2
  }

  // A lid swinging at a given rate pulls on the accelerometer by a known amount. More than that,
  // kept up, means the whole Mac is being lifted or shoved. This is the first sign of a pick-up,
  // before any roll. A swing ends in a knock, so it isn't watched just after one.
  private var lifted: Bool {
    let fromSwing = 2.5e-6 * pitchLevel * pitchLevel
    return sinceSwing > config.swingSettle && shake - fromSwing > config.moveShake
  }

  private func startMove() {
    moving = true
    calm = 0
    credits.removeAll()
    forgetLanding()
    // The lid sensor's word that the lid is shut outranks any guess about where the lid was.
    if !lidShut, let was = hingeBeforeMove() { basePitch = gravityAngle - was }
    if quality == .calibrated { trust = .carried }
  }

  // A Mac is often set down and its lid adjusted at once, before a second of calm has ended the
  // move. So a move is watched for a turn that a moved base rarely makes. From one moment when
  // nothing turns as fast as a hand turns a lid to the next, the lid's tilt changes by more than
  // a base is tipped by one edge, and the sideways tilt ends where it began. A lid cannot change
  // the sideways tilt, and a base in the hands rarely turns that far without changing it. So the
  // base landed where that turn began. If the sideways tilt changes later, the Mac was moved on,
  // and the turn was the base's after all.
  //
  // In the recordings a base carried or set down changes the lid's tilt by up to 9.4° that way.
  // Its one turn of more than 15° changed the sideways tilt by 3.3°.
  private func watchForLanding() {
    guard max(pitchLevel, abs(pitchRate), offHold) < config.turnRate else { return }
    judgeLanding()
    stillPose = (gravityAngle, roll)
  }

  private func judgeLanding() {
    if landing == nil, let was = stillPose, turnedFar(since: was) { landing = was }
    if let base = landing, !rollHeld(since: base) { landing = nil }
  }

  private func turnedFar(since pose: Pose) -> Bool {
    abs(turn(from: pose.tilt, to: gravityAngle)) >= config.lidTurn
  }

  private func rollHeld(since pose: Pose) -> Bool {
    abs(roll - pose.roll) <= config.moveTilt / 2
  }

  // A pose from before a move began, the hinge angle was set or gravity was read afresh says
  // nothing about a turn since.
  private func forgetLanding() {
    stillPose = nil
    landing = nil
  }

  // A base that landed has rested there since, so the whole change in the lid's tilt since then
  // is the lid's. The lid sensor's word that the lid is shut outranks that.
  private func endMove() {
    moving = false
    tilts.removeAll()
    judgeLanding()
    if !lidShut, let base = landing { basePitch -= turn(from: base.tilt, to: gravityAngle) }
  }

  // A move is noticed late: a Mac is often tipped up by its front edge before it is lifted, and
  // that looks exactly like the lid opening. So the move's start is given back to the base. That
  // goes back to the last moment at rest in the last five seconds, unless the turning since then
  // was a big, clean turn about the hinge axis, which was the lid's. Then only the last half
  // second is given back.
  private func hingeBeforeMove() -> Double? {
    guard let recent = past.suffix(6).first else { return nil }
    guard let rested = past.last(where: { $0.rest }) else { return recent.hinge }
    let small = abs(rested.hinge - recent.hinge) < config.lidTurn
    let mixed = offTravel > 0.2 * turnTravel
    return small || mixed ? rested.hinge : recent.hinge
  }

  // MARK: Known angles

  // The lid sensor says closed. A closed lid lies flat on the base, so its tilt is the base's
  // pitch.
  private func shutLid() {
    if shutBeforeReady {
      shutBeforeReady = false
      calibrate(hinge: 0, source: "closed lid")
    }
    // A lid that has turned this far is open, whatever the sensor last said.
    guard hinge <= config.margin else {
      lidShut = false
      return
    }
    guard quiet >= 1 else { return }
    if !settledShut && slowClose { learnTrip() }
    settledShut = true
    rockedSinceShut = false
    shutRoll = roll
    calibrate(hinge: 0, source: "closed lid")
  }

  // The lid has come to rest shut. What is left of the hinge angle is the error in the trip angle.
  private func learnTrip() {
    let seen = config.trip - hinge
    guard seen > 1, seen < 4 else { return }
    config.trip += (seen - config.trip) * 0.2
    onEvent(.tripLearned(config.trip))
  }

  /// The base's pitch was read off a lid resting shut, and nothing has disturbed the base since.
  /// On a lap the base settles about a degree further once the lid is open, so there the lid's
  /// stop is the better guide.
  public var closedTrusted: Bool {
    quality == .calibrated && source == "closed lid" && !rockedSinceShut && abs(roll - shutRoll) < 1
  }

  // The hinge can't go below 0 or past its stop. A resting angle outside that range means the
  // base's pitch is off, so move it to put the lid exactly at the limit it passed.
  private func limits() {
    guard atRest else { return }
    if hinge < 0 { calibrate(hinge: 0, source: "closed limit") }
    // An undisturbed closed-lid calibration is trusted over the stop, up to the 135° no lid
    // passes.
    let trusted = closedTrusted && hinge < LidConfig.maxStop + 1
    if hinge > config.stop && !trusted { calibrate(hinge: config.stop, source: "lid stop") }
  }

  // After a settled closed-lid calibration the base's pitch is known, so a lid resting for 3
  // seconds at 130° or more shows the stop on any surface. A later, higher rest raises it. A lid
  // angle sensor's reading shows the stop with no calibration.
  private func learnStop() {
    guard closedTrusted || measured != nil, !config.stopFixed, quiet >= 3 else { return }
    let rested = hinge.rounded(.down)
    guard rested >= LidConfig.minStop, rested <= LidConfig.maxStop else { return }
    guard !config.stopKnown || rested > config.stop else { return }
    config.stop = rested
    config.stopKnown = true
    onEvent(.stopLearned(rested))
  }

  // MARK: Reporting

  private func currentProblem() -> LidProblem? {
    if silent { return .noData }
    if measured != nil { return nil }
    if abs(roll) > 60 { return .onSide }
    if moving { return .baseMoving }
    if untrusted > 10 { return .shaking }
    return odd ? .oddPosition : nil
  }

  private func zone(widenedBy extra: Double) -> LidPosition {
    if lidShut || hinge <= config.margin + extra { return .closed }
    return hinge >= config.stop - config.margin - extra ? .openFull : .partlyOpen
  }

  private func report(at t: Double) {
    let dt = min(0.5, max(0, t - (lastStep ?? t)))
    lastStep = t
    let now = currentProblem()
    if now != problem {
      problem = now
      onEvent(.problem(now))
    }
    guard ready, problem == nil else {
      zoneHeld = 0
      return
    }
    reportPosition(dt)
  }

  // The lid stays in a zone until it is 2° clear of it, so a lid resting on the edge doesn't
  // flicker. A new position is reported once the lid has kept it for half a second, so a position
  // it only passes through isn't. The lid sensor's word is reported at once.
  private func reportPosition(_ dt: Double) {
    let next = zone(widenedBy: 0)
    guard zone(widenedBy: 2) != position, next != position else {
      zoneHeld = 0
      return
    }
    zoneHeld += dt
    guard zoneHeld >= config.positionHold || lidShut else { return }
    position = next
    zoneHeld = 0
    onEvent(.position(next))
  }
}
