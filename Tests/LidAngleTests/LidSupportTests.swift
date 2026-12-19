import LidAngle
import Testing

@Test func aLidAngleSensorIsTheSourceWhereverTheAccelerometerIs() {
  let mac = LidSupport(
    model: "MacBookPro18,4", angleSensor: true, accelerometer: true, gyroscope: true)
  #expect(mac.accelerometer == .base)
  #expect(mac.source == .sensor)
  #expect(mac.isChecked)
}

@Test func aCheckedModelWithItsAccelerometerInTheLidIsEstimated() {
  let mac = LidSupport(model: "Mac17,11", angleSensor: false, accelerometer: true, gyroscope: true)
  #expect(mac.accelerometer == .lid)
  #expect(mac.source == .estimate)
  #expect(mac.isChecked)
}

@Test func aModelThatWasntCheckedIsEstimatedAndSaysItWasntChecked() {
  let mac = LidSupport(model: "Mac99,1", angleSensor: false, accelerometer: true, gyroscope: true)
  #expect(mac.accelerometer == .unknown)
  #expect(mac.source == .estimate)
  #expect(!mac.isChecked)
}

@Test func anAccelerometerInTheBaseWithNoLidAngleSensorGivesNoAngle() {
  let mac = LidSupport(
    model: "MacBookPro18,4", angleSensor: false, accelerometer: true, gyroscope: true)
  #expect(mac.source == nil)
  #expect(!mac.isChecked)
}

@Test func aMacWithNeitherSensorGivesNoAngle() {
  let mac = LidSupport(model: "Mac99,2", angleSensor: false, accelerometer: false, gyroscope: false)
  #expect(mac.accelerometer == .none)
  #expect(mac.source == nil)
  #expect(
    mac.lines == [
      "model Mac99,2", "lid-angle-sensor no", "accelerometer none", "gyroscope no",
      "angle-from nothing", "checked no",
    ])
}
