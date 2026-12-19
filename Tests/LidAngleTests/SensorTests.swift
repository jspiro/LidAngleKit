import Testing

@testable import LidAngle

@Test func aLidAngleReportHoldsWholeDegreesAfterItsNumber() {
  #expect(LidAngleSensor.degrees(in: [1, 117, 0]) == 117)
  #expect(LidAngleSensor.degrees(in: [1, 0x2C, 0x01, 0, 0, 0, 0, 0]) == 300)
}

@Test func aLidAngleReportThatIsShortOrPastAFullTurnGivesNoAngle() {
  #expect(LidAngleSensor.degrees(in: [1, 117]) == nil)
  #expect(LidAngleSensor.degrees(in: [1, 0xFF, 0xFF]) == nil)
}
