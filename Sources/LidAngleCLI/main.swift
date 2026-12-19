import Foundation
import LidAngle

// lidangle: the front end for the LidAngle library.
//
// In a terminal it shows a live view. Piped, it prints one line per event and one angle a second.
// --record writes every sensor reading to a file, and --replay runs such a file through the
// estimator again, so a change to the estimator can be judged on the same movements.
//
// On a Mac with a lid angle sensor the angle is always read from it, and nothing is estimated.

let usage = """
  usage: lidangle [SECONDS] [--stop DEGREES] [--rate HZ] [--setup] [--record FILE]
         lidangle --replay FILE [--every SECONDS] [--events] [--debug]
         lidangle --support

  --stop DEGREES    where the lid stops, if you know it
  --rate HZ         motion sensor reports a second, 100 by default
  --setup           measure where the lid stops
  --record FILE     also write every sensor reading to FILE
  --replay FILE     run a recording through the estimator and print what it reports
  --every SECONDS   in a replay, how often to print the angle, 1 by default
  --events          in a replay, print no angles
  --debug           add the lid's tilt, the base's pitch and the sideways tilt to each angle
  --set NAME=NUMBER change one of the estimator's settings, in either form
  --support         print what this Mac can tell about its lid angle, and where from

  On a Mac with a lid angle sensor the angle is read from that sensor, and --rate, --setup and
  --record don't apply.
  """

let args = Array(CommandLine.arguments.dropFirst())
let tty = isatty(STDOUT_FILENO) == 1
let useKeys = tty && isatty(STDIN_FILENO) == 1
let rates = [5, 10, 20, 50, 100, 200]  // reports a second
let replaying = args.contains("--replay")
if args.contains("--help") || args.contains("-h") {
  print(usage)
  exit(0)
}

func value(_ name: String) -> String? {
  guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
  return args[i + 1]
}

func number(_ name: String) -> Double? { value(name).flatMap { Double($0) } }

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(("lidangle: " + message + "\n").data(using: .utf8)!)
  exit(1)
}

func style(_ code: String, _ s: String) -> String { tty ? "\u{1b}[\(code)m\(s)\u{1b}[0m" : s }
func warning(_ s: String) -> String { style("1;33", "Warning: " + s) }

// MARK: Settings

let store = UserDefaults(suiteName: "lidangle") ?? .standard
let modelName = LidSupport.modelIdentifier()
let stopKey = "stop." + modelName
let tripKey = "trip." + modelName
// A replay must give the same answer on any Mac, so it ignores what this one has saved.
let savedStop = replaying ? nil : store.object(forKey: stopKey) as? Double
let givenStop = number("--stop")

func applySets(_ config: inout LidConfig) {
  for (i, arg) in args.enumerated() where arg == "--set" && i + 1 < args.count {
    let pair = args[i + 1].split(separator: "=")
    guard pair.count == 2, let v = Double(pair[1]), config.set(String(pair[0]), v) else {
      let names = LidConfig.tunable.keys.sorted().joined(separator: ", ")
      fail("--set takes NAME=NUMBER, with a name from: \(names). Nothing was changed.")
    }
  }
}

func makeConfig() -> LidConfig {
  var config = LidConfig()
  if !replaying, let trip = store.object(forKey: tripKey) as? Double { config.trip = trip }
  if let stop = givenStop ?? savedStop {
    // The lid bounces a little past its stop before it settles, so stop angles are rounded down.
    config.stop = min(LidConfig.maxStop, stop.rounded(.down))
    config.stopKnown = true
  }
  config.stopFixed = givenStop != nil
  applySets(&config)
  return config
}

// A MacBook lid stops between 130° and 135°. Anything else is probably a bad measurement.
func rangeWarning(_ stop: Double?) -> String? {
  guard let stop = stop else { return nil }
  if stop > LidConfig.maxStop {
    let said = String(format: "a lid stop of %.0f° is more than any MacBook's 135°", stop)
    return warning(said + ", so 135° is used. Press s to measure it on a level surface.")
  }
  if stop < LidConfig.minStop {
    let said = String(format: "a lid stop of %.0f° is less than the 130° expected", stop)
    return warning(said + ". Press s to measure it again on a level surface.")
  }
  return nil
}

// An estimate on a model nobody checked may mean nothing: its accelerometer may be in the base.
func uncheckedWarning() -> String? {
  guard !replaying, support.source == .estimate, !support.isChecked else { return nil }
  let said = "the estimate wasn't checked on a \(support.model), so it may mean nothing"
  return warning(said + ". Move the lid: the angle must follow it.")
}

let estimator = LidEstimator(config: makeConfig())
let sensors = LidSensors()
// A Mac with a lid angle sensor needs no estimate, so there the sensor is always the source and
// the motion sensors are never started.
let angleSensor = replaying ? nil : LidAngleSensor()
let motion = LidSensors.present()
let support = LidSupport(
  model: modelName, angleSensor: angleSensor != nil, accelerometer: motion.accelerometer,
  gyroscope: motion.gyroscope)
let measuring = support.source == .sensor
var rate = Int(number("--rate") ?? 100)
let limit = args.first.flatMap { Double($0) } ?? 0
var note = rangeWarning((givenStop ?? savedStop)?.rounded(.down)) ?? uncheckedWarning() ?? ""
var eventLog = [String]()
var minA = 999.0
var maxA = -999.0
var ticks = 0
var replayStart = 0.0
var savedTerm = termios()
var recorder: LidRecorder?

// MARK: Events

func emit(_ line: String) {
  if replaying {
    print(String(format: "%7.2f  ", estimator.clock - replayStart) + line)
    return
  }
  guard tty else {
    print(line)
    fflush(stdout)
    return
  }
  let clock = DateFormatter()
  clock.dateFormat = "HH:mm:ss"
  eventLog.append(clock.string(from: Date()) + "  " + line)
  if eventLog.count > 6 { eventLog.removeFirst() }
}

func handle(_ event: LidEvent) {
  if !replaying { save(event) }
  emit(event.description)
}

/// Keeps a learned lid stop or trip angle for this model of Mac.
func save(_ event: LidEvent) {
  switch event {
  case .stopLearned(let stop): store.set(stop, forKey: stopKey)
  case .tripLearned(let trip): store.set(trip, forKey: tripKey)
  default: break
  }
}

func angleLine() -> String {
  var line =
    estimator.angle.map { String(format: "angle %.1f \(estimator.quality.rawValue)", $0) }
    ?? "no angle"
  guard args.contains("--debug"), !measuring else { return line }
  line += String(
    format: "  against-gravity %.1f base %+.1f roll %+.1f", estimator.gravityAngle,
    estimator.basePitch, estimator.roll)
  return line + (estimator.wobbling ? " rocking" : "") + (estimator.moving ? " moving" : "")
}

// MARK: Replay

/// Runs a recording through the estimator and prints what it reports, then exits.
func replay(_ path: String) -> Never {
  guard let recording = LidRecording(path: path) else { fail("can't read \(path).") }
  guard let start = recording.start else { fail("no sensor readings in \(path).") }
  replayStart = start
  let every = args.contains("--events") ? Double.infinity : number("--every") ?? 1
  var nextLine = start + every
  recording.replay(into: estimator) { t in
    guard t >= nextLine else { return }
    emit(angleLine())
    nextLine += every
  }
  exit(0)
}

// MARK: Setup, which measures the lid stop on a level surface

var setupOn = false
var captures = [Double]()
var armed = false

func startSetup() {
  setupOn = true
  captures = []
  armed = false
  note = ""
}

func spreadNote(_ spread: Double) -> String {
  if spread > 2 {
    return warning(
      String(format: "the three readings differed by %.1f°. Press s to run setup again.", spread))
  }
  return style(
    "1;32",
    String(
      format: "Saved %.0f° as the lid stop for \(modelName). s runs setup again.",
      estimator.config.stop))
}

func finishSetup() {
  let top = captures.max() ?? LidConfig.maxStop
  let spread = top - (captures.min() ?? top)
  let measured = top.rounded(.down)
  estimator.config.stop = min(LidConfig.maxStop, measured)
  estimator.config.stopKnown = true
  store.set(estimator.config.stop, forKey: stopKey)
  setupOn = false
  if !estimator.closedTrusted {
    estimator.calibrate(hinge: estimator.gravityAngle, source: "level surface in setup")
  }
  note = rangeWarning(measured) ?? spreadNote(spread)
}

// Setup runs on a level surface, so the lid's tilt against gravity is the hinge angle. A lid that
// was closed since the Mac last moved gives a better figure, because the surface is rarely exact.
func setupAngle() -> Double { estimator.closedTrusted ? estimator.hinge : estimator.gravityAngle }

// Takes a reading each time the lid comes to rest above 100° after being lowered below it.
func setupTick() {
  let a = setupAngle()
  if a < 100 { armed = true }
  guard armed, a > 100, estimator.quiet >= 1 else { return }
  captures.append(a)
  armed = false
  if tty { print("\u{7}", terminator: "") }
  if captures.count == 3 { finishSetup() }
}

// MARK: Once-a-second figures

var statTime = 0.0
var statAccel = 0
var statGyro = 0
var statCPU = 0.0
var measuredRate = 0.0
var cpuPercent = 0.0
var gyroLive = false
var recent = [Double]()

func cpuSeconds() -> Double {
  var u = rusage()
  getrusage(RUSAGE_SELF, &u)
  return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(
    u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
}

func everySecond(_ t: Double) {
  let elapsed = t - statTime
  guard elapsed >= 1 else { return }
  let cpu = cpuSeconds()
  measuredRate = Double(sensors.accelReports - statAccel) / elapsed
  cpuPercent = (cpu - statCPU) / elapsed * 100
  gyroLive = sensors.gyroReports != statGyro
  statTime = t
  statAccel = sensors.accelReports
  statGyro = sensors.gyroReports
  statCPU = cpu
  recorder?.wallClock(at: t, accelReports: statAccel, gyroReports: statGyro)
}

/// Keeps the last two seconds of a resting angle for the jitter figure. The window starts again
/// when there is no angle, when anything turns, and when the angle has crept half a degree from
/// the window's start, so a lid that moved is never counted as jitter.
func noteForJitter(_ angle: Double?) {
  guard let angle, estimator.atRest else {
    recent.removeAll()
    return
  }
  if let first = recent.first, abs(angle - first) > 0.5 { recent.removeAll() }
  recent.append(angle)
  if recent.count > 20 { recent.removeFirst() }
}

/// The spread of the resting angle, once there is a second of it to go by.
func jitterText() -> String {
  guard recent.count >= 10 else { return "jitter when at rest" }
  let mean = recent.reduce(0, +) / Double(recent.count)
  let spread = (recent.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(recent.count))
    .squareRoot()
  return String(format: "jitter ±%.2f°", spread)
}

// MARK: Live view

// The bar ends at 135°, the furthest any MacBook lid opens.
func bar(_ a: Double) -> String {
  let w = 50
  let pos = min(w, max(0, Int((a / LidConfig.maxStop * Double(w)).rounded())))
  return "0° [" + String(repeating: "█", count: pos) + String(repeating: "·", count: w - pos)
    + String(format: "] %.0f°", LidConfig.maxStop)
}

// Side view: the base runs right from the hinge, the lid swings up from it.
func sideView(_ a: Double) -> [String] {
  let h = 9
  let hinge = 22
  var grid = [[Character]](repeating: [Character](repeating: " ", count: 46), count: h + 1)
  for c in hinge...(hinge + 20) { grid[h][c] = "═" }
  let rad = min(LidConfig.maxStop, max(0, a)) * .pi / 180
  for r in 1...(h * 2) {
    let d = Double(r) / 2
    let col = hinge + Int((2.2 * d * cos(rad)).rounded())
    let row = h - Int((d * sin(rad)).rounded())
    if row < h && grid[row].indices.contains(col) { grid[row][col] = "█" }
  }
  grid[h][hinge] = "╚"
  return grid.map { String($0) }
}

func calibrationLine() -> String {
  let pitch = String(format: "%+.1f°", estimator.basePitch)
  switch estimator.quality {
  case .measured:
    return style("32", "Measured by this Mac's lid angle sensor, in whole degrees.")
  case .assumed:
    if estimator.basePitch == 0 {
      return style("33", "Base assumed level. Close the lid or open it fully to check that.")
    }
    return style(
      "33",
      "Base pitch \(pitch), tracked from a level guess. Close the lid or open it fully to check.")
  case .calibrated:
    return style("32", "Calibrated from the \(estimator.source): base pitch \(pitch). r resets.")
  case .carried:
    return style(
      "32",
      "Calibrated from the \(estimator.source), then carried through a move: base pitch \(pitch).")
  }
}

func motionWord() -> String {
  if estimator.moving { return "being moved" }
  if estimator.wobbling { return "base rocking" }
  return estimator.atRest ? "at rest" : "turning"
}

func detailLines() -> [String] {
  let a = estimator.lastAccel
  let length = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
  let gyro =
    (gyroLive ? "gyro on" : "gyro off") + (sensors.shared ? "" : "   rate set on the drivers")
  return [
    String(format: "gravity x %+.3f y %+.3f z %+.3f g  |g| %.3f", a.x, a.y, a.z, length),
    String(
      format: "lid against gravity %.1f°   sideways tilt %+.1f°   \(motionWord())",
      estimator.gravityAngle, estimator.roll),
    String(
      format: "hinge axis %+.0f°/s   roll %+.1f°/s   turning on the spot %+.1f°/s",
      estimator.pitchRate, estimator.rollRate, estimator.yawRate),
    String(
      format: "rate %d/s, measured %.0f   cpu %.1f%%   \(jitterText())   \(gyro)",
      rate, measuredRate, cpuPercent),
  ]
}

func stopHint() -> String {
  if estimator.config.stopKnown { return "" }
  return style(
    "33",
    "Lid stop not measured yet. Close the lid, then open it fully. Or press s on a level surface.")
}

/// The lines under the picture: what the sensors say, and where the angle comes from.
func statusLines() -> [String] {
  if measuring { return [calibrationLine(), note] }
  return detailLines() + [calibrationLine(), note.isEmpty ? stopHint() : note]
}

func frame() -> [String] {
  let keys = measuring ? "q quit" : "c calibrate at stop, r reset, s setup, + - rate, q quit"
  var out = ["Lid angle   (\(keys))", ""]
  if let a = estimator.angle {
    let place = estimator.position?.rawValue ?? ""
    out += [
      String(
        format: "   %6.1f°  \(place)    min %.1f°   max %.1f°   stop %.0f°", a, minA, maxA,
        estimator.config.stop), "", bar(a), "",
    ]
    out += sideView(a)
  } else {
    let waiting = "Waiting for the \(measuring ? "lid angle sensor" : "motion sensors")."
    let why = estimator.problem?.message ?? waiting
    out += [style("1;37;41", "  No angle: " + why + "  ")] + [String](repeating: "", count: 13)
  }
  return out + [""] + statusLines() + ["", "Events:"] + eventLog
}

func setupPrompt(_ a: Double) -> String {
  if armed {
    return a > 100
      ? style("1;35", "■ Let go and keep it still.")
      : style("1;36", "▲ Now open it as far as it goes.")
  }
  let lower = style("1;33", "▼ Lower the lid to below 100°.")
  return captures.isEmpty ? lower : style("1;32", "✔ Recorded. ") + lower
}

func banner(_ text: String) -> [String] {
  let pad = { (s: String) in style("1;30;43", s.padding(toLength: 64, withPad: " ", startingAt: 0))
  }
  return [pad(""), pad("   " + text), pad("")]
}

func setupFrame() -> [String] {
  let a = setupAngle()
  let marks = (0..<3).map { $0 < captures.count ? style("1;32", "●") : "○" }
  let dots = marks.joined(separator: " ")
  let taken = captures.map { String(format: "%.1f°", $0) }.joined(separator: "  ")
  let steps = [
    "1. Put the Mac on a flat, level surface.",
    "2. Lower the lid about halfway, then open it as far as it goes and let go.",
    "3. Do that three times.",
  ]
  var out = banner("SETUP: MEASURE WHERE THIS LID STOPS      x skips, q quits") + [""]
  out += steps.map { style("1", $0) }
  out += [
    "", style("1", String(format: "   %6.1f°", a)) + "     \(dots)   \(taken)", "", bar(a), "",
  ]
  out += sideView(a)
  return out + ["", setupPrompt(a)]
}

func draw() {
  if let a = estimator.angle, !setupOn {
    minA = min(minA, a)
    maxA = max(maxA, a)
  }
  if !setupOn { noteForJitter(estimator.angle) }
  if tty {
    let lines = setupOn ? setupFrame() : frame()
    print(
      "\u{1b}[H" + lines.map { $0 + "\u{1b}[K" }.joined(separator: "\n") + "\u{1b}[J",
      terminator: "")
    fflush(stdout)
  } else if estimator.angle != nil && ticks % 10 == 0 {
    emit(angleLine())
  }
}

/// Reads the lid angle sensor, on a Mac that has one, and gives the estimator its reading.
func readAngleSensor(at t: Double) {
  guard let degrees = angleSensor?.read() else { return }
  estimator.sensor(degrees, at: t)
}

func tick() {
  ticks += 1
  let t = sensors.now()
  everySecond(t)
  readAngleSensor(at: t)
  estimator.step(at: t)
  if setupOn && estimator.ready { setupTick() }
  draw()
}

func quit() -> Never {
  sensors.stop()
  recorder?.close()
  if useKeys { tcsetattr(STDIN_FILENO, TCSANOW, &savedTerm) }
  if tty { print("\u{1b}[?25h") }
  exit(0)
}

// MARK: Keys

func stepRate(_ by: Int) {
  let i = rates.firstIndex { $0 >= rate } ?? rates.count - 1
  rate = rates[min(rates.count - 1, max(0, i + by))]
  _ = sensors.start(rate: rate)
}

func liveKey(_ ch: Character) {
  switch ch {
  case "c": estimator.calibrate(hinge: estimator.config.stop, source: "lid stop, by hand")
  case "r":
    estimator.reset()
    note = ""
    minA = 999
    maxA = -999
  case "s": startSetup()
  case "+", "=": stepRate(1)
  case "-": stepRate(-1)
  default: break
  }
}

func handleKey(_ k: UInt8) {
  let ch = Character(UnicodeScalar(k))
  if ch == "q" { quit() }
  // A measured angle has nothing to calibrate, set up or change the rate of.
  if measuring { return }
  if !setupOn { liveKey(ch) } else if ch == "x" { setupOn = false }
}

// MARK: Start

/// Stops with a message when nothing on this Mac gives a lid angle.
func refuseWithoutASource() {
  guard support.source == nil else { return }
  let why =
    support.accelerometer == .base
    ? "its accelerometer is in the base, where it can't see the lid"
    : "no accelerometer in its lid"
  let said = "this Mac (\(support.model)) has no lid angle sensor and \(why), so there is no"
  fail(
    said + " lid angle to give. Nothing was changed. Run `lidangle --support` to see what it has.")
}

/// Stops with a message when a flag asks for something only an estimate has. This Mac measures
/// the angle.
func refuseWhatNeedsTheEstimate() {
  let why = "this Mac has a lid angle sensor, so the angle is measured and "
  if args.contains("--setup") {
    fail(why + "there is no lid stop to set up. Nothing was changed. Run `lidangle` to see it.")
  }
  if value("--record") != nil {
    fail(why + "the motion sensors stay off. Nothing was written. Run `lidangle` without it.")
  }
}

/// Switches the motion sensors on, and passes their readings to the estimator and the recorder.
func startMotionSensors() {
  do {
    try sensors.open()
  } catch let failure as SensorFailure {
    fail(failure.message)
  } catch {
    fail("\(error)")
  }
  sensors.onAccel = { v, t in
    recorder?.accel(v, at: t)
    estimator.accel(v, at: t)
  }
  sensors.onGyro = { v, t in
    recorder?.gyro(v, at: t)
    estimator.gyro(v, at: t)
  }
  sensors.onLid = { closed, t in
    recorder?.lid(closed: closed, at: t)
    estimator.lid(closed: closed, at: t)
  }
  if !sensors.start(rate: rate) { fail(SensorFailure.refused.message) }
  let now = sensors.now()
  recorder?.lid(closed: sensors.lidClosed, at: now)
  estimator.lid(closed: sensors.lidClosed, at: now)
}

estimator.onEvent = handle
if args.contains("--support") {
  print(support.lines.joined(separator: "\n"))
  exit(0)
}
if let path = value("--replay") { replay(path) }
refuseWithoutASource()
if args.contains("--setup") && !useKeys {
  fail("setup needs a terminal. Nothing was changed. Run `lidangle --setup` in one.")
}
if rate < 1 || rate > 1000 { fail("--rate takes 1 to 1000 reports a second. Nothing was changed.") }
if measuring { refuseWhatNeedsTheEstimate() }
if let path = value("--record") {
  recorder = LidRecorder(path: path)
  if recorder == nil { fail("can't write the recording to \(path). Nothing was changed.") }
}
if !measuring { startMotionSensors() }
if !tty, let unchecked = uncheckedWarning() {
  FileHandle.standardError.write(("lidangle: " + unchecked + "\n").data(using: .utf8)!)
}
statTime = sensors.now()
statCPU = cpuSeconds()

signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
let signals = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
  let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
  s.setEventHandler { quit() }
  s.resume()
  return s
}
let keySource = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
if useKeys {
  // Keys arrive one at a time and aren't echoed. ctrl+c still works.
  tcgetattr(STDIN_FILENO, &savedTerm)
  var raw = savedTerm
  raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
  tcsetattr(STDIN_FILENO, TCSANOW, &raw)
  keySource.setEventHandler {
    var b: UInt8 = 0
    if read(STDIN_FILENO, &b, 1) == 1 { handleKey(b) }
  }
  keySource.resume()
  if args.contains("--setup") { startSetup() }
}
if tty { print("\u{1b}[2J\u{1b}[?25l", terminator: "") }
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 0.2, repeating: 0.1)
timer.setEventHandler { tick() }
timer.resume()
if limit > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + limit) { quit() } }
_ = signals
CFRunLoopRun()
