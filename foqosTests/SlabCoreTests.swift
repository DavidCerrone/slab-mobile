import XCTest

@testable import foqos

final class SlabCoreTests: XCTestCase {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 1) -> Date {
    calendar.date(
      from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
  }

  // MARK: Slab Tap

  func testTapIDParsing() {
    XCTAssertEqual(SlabTapID(urlString: "slab://tap/9C41E07B")?.value, "9C41E07B")
    XCTAssertEqual(SlabTapID(urlString: "SLAB://TAP/9c41e07b")?.urlString, "slab://tap/9C41E07B")
    XCTAssertEqual(
      SlabTapID(urlString: "https://davidcerrone.com/tap/9C41E07B")?.urlString,
      "slab://tap/9C41E07B")
    for invalid in [
      "http://davidcerrone.com/tap/9C41E07B", "https://example.com/tap/9C41E07B",
      "https://davidcerrone.com.example.com/tap/9C41E07B", "https://davidcerrone.com/9C41E07B",
      "https://davidcerrone.com/tap/9C41E07B?a=1", "https://davidcerrone.com/notes/9C41E07B",
      "slab://tap/9C41E07", "slab://tap/9C41E07B0", "slab://tap/9C41E07G", "slab://tap/",
      "slab://tap/9C41E07B/x", "slab://tap/9C41E07B?a=1", "slab://app/9C41E07B",
      "https://tap/9C41E07B", "",
    ] {
      XCTAssertNil(SlabTapID(urlString: invalid), invalid)
    }
  }

  func testRandomTapIDRoundTrips() {
    for _ in 0..<200 {
      let id = SlabTapID.random()
      XCTAssertEqual(SlabTapID(urlString: id.urlString), id)
      XCTAssertEqual(SlabTapID(urlString: id.tagURLString), id)
    }
  }

  // MARK: Firmware contract

  func testDeviceNames() {
    XCTAssertEqual(SlabContract.deviceName(minor: 0x3F9A), "Slab-3F9A")
    XCTAssertEqual(SlabContract.deviceName(minor: 0x000A), "Slab-000A")
    XCTAssertEqual(SlabContract.minor(fromDeviceName: "Slab-3F9A"), 0x3F9A)
    XCTAssertNil(SlabContract.minor(fromDeviceName: "Slab-3F9"))
    XCTAssertNil(SlabContract.minor(fromDeviceName: "Slab-+F9A"))
    XCTAssertNil(SlabContract.minor(fromDeviceName: "Other-3F9A"))
  }

  func testCharacteristicUUIDs() {
    XCTAssertEqual(
      SlabContract.Characteristic.beaconUUID.uuidString, "40A10001-8BC6-4311-B8D2-D5EB570DFFBF")
    XCTAssertEqual(
      SlabContract.Characteristic.apply.uuidString, "40A10008-8BC6-4311-B8D2-D5EB570DFFBF")
  }

  func testConfigCodec() {
    XCTAssertEqual(SlabConfigCodec.uint16(Data([0x9A, 0x3F])), 0x3F9A)
    XCTAssertEqual(SlabConfigCodec.data(UInt16(200)), Data([0xC8, 0x00]))
    XCTAssertEqual(SlabConfigCodec.int8(Data([0xC5])), -59)
    XCTAssertEqual(SlabConfigCodec.data(Int8(-59)), Data([0xC5]))
    XCTAssertNil(SlabConfigCodec.uint16(Data([1])))
    let frameOrder = Data([
      0x65, 0x8C, 0x7A, 0x23, 0x11, 0xC0, 0x43, 0x55, 0xB7, 0x55, 0xA6, 0xE2, 0x69, 0x63, 0x41,
      0xFA,
    ])
    XCTAssertEqual(SlabConfigCodec.uuid(frameOrder), SlabContract.defaultBeaconUUID)
  }

  // MARK: Schedule

  func testWindowCrossingMidnight() {
    let schedule = NightSchedule(startMinuteOfDay: 22 * 60, endMinuteOfDay: 7 * 60)
    let expected = DateInterval(start: date(5, 22), end: date(6, 7))
    XCTAssertEqual(schedule.window(containing: date(5, 22), calendar: calendar), expected)
    XCTAssertEqual(schedule.window(containing: date(6, 3), calendar: calendar), expected)
    XCTAssertNil(schedule.window(containing: date(6, 7), calendar: calendar))
    XCTAssertNil(schedule.window(containing: date(5, 21, 59), calendar: calendar))
  }

  func testSameDayWindowAndValidity() {
    let schedule = NightSchedule(startMinuteOfDay: 60, endMinuteOfDay: 6 * 60)
    XCTAssertNotNil(schedule.window(containing: date(5, 2), calendar: calendar))
    XCTAssertNil(schedule.window(containing: date(5, 0, 59), calendar: calendar))
    XCTAssertFalse(NightSchedule(startMinuteOfDay: 60, endMinuteOfDay: 60).isValid)
    XCTAssertFalse(NightSchedule(startMinuteOfDay: 60, endMinuteOfDay: 70).isValid)
    XCTAssertTrue(NightSchedule(startMinuteOfDay: 1430, endMinuteOfDay: 5).isValid)
  }

  func testWindowAcrossDaylightSavingChange() {
    let schedule = NightSchedule(startMinuteOfDay: 22 * 60, endMinuteOfDay: 7 * 60)
    let window = schedule.window(containing: date(14, 5, month: 3), calendar: calendar)
    XCTAssertEqual(window?.end, date(14, 7, month: 3))
    XCTAssertEqual(window?.duration, 8 * 3600)
  }

  // MARK: State machine

  private var window: DateInterval { DateInterval(start: date(5, 22), end: date(6, 7)) }

  private func run(
    _ events: [NightEvent], from status: NightStatus = NightStatus(), at now: Date? = nil
  ) -> NightStatus {
    let now = now ?? date(5, 23)
    let current = window.start <= now && now < window.end ? window : nil
    return events.reduce(status) {
      NightMachine.reduce($0, event: $1, window: current, now: now)
    }
  }

  func testEveryTransition() {
    XCTAssertEqual(run([.clock]).state, .armed)
    XCTAssertEqual(run([.checkStarted]).state, .checking)
    XCTAssertEqual(run([.checkStarted, .checkFailed]).state, .armed)
    XCTAssertEqual(run([.checkStarted, .checkPassed]).state, .blocking)
    XCTAssertEqual(run([.checkStarted, .checkPassed, .regionExit]).state, .armed)
    XCTAssertEqual(run([.checkStarted, .checkPassed, .leftRoom]).state, .armed)
    XCTAssertEqual(run([.checkStarted, .checkPassed, .hoursEnded]).state, .idle)
  }

  func testBlockingNeedsACheck() {
    XCTAssertEqual(run([.checkPassed]).state, .armed)
    // The phone left during the check, so a late pass must not block.
    XCTAssertEqual(run([.checkStarted, .regionExit, .checkPassed]).state, .armed)
  }

  func testRepeatedEventsDoNotFlap() {
    let blocking = run([.checkStarted, .checkPassed])
    XCTAssertEqual(run([.clock, .checkStarted, .checkFailed], from: blocking), blocking)
  }

  func testNothingHappensOutsideHours() {
    XCTAssertEqual(run([.checkStarted, .checkPassed], at: date(5, 12)).state, .idle)
  }

  func testAnyEventAfterHoursClearsTheBlock() {
    let blocking = run([.checkStarted, .checkPassed])
    XCTAssertEqual(run([.checkStarted], from: blocking, at: date(6, 7)).state, .idle)
  }

  func testEarlyEndLastsUntilNextNight() {
    let ended = run([.checkStarted, .checkPassed, .endedEarly])
    XCTAssertEqual(run([.checkStarted, .checkPassed], from: ended, at: date(6, 6)).state, .idle)
    let nextWindow = DateInterval(start: date(6, 22), end: date(7, 7))
    let next = NightMachine.reduce(ended, event: .clock, window: nextWindow, now: date(6, 22))
    XCTAssertEqual(next.state, .armed)
    XCTAssertNil(next.suppressedUntil)
  }

  func testInterruptedCheckRecovers() {
    let checking = run([.checkStarted])
    XCTAssertEqual(run([.clock], from: checking, at: date(5, 23, 2)).state, .armed)
    XCTAssertEqual(run([.checkStarted], from: checking, at: date(5, 23, 2)).state, .checking)
  }

  // MARK: Signal

  func testCalibration() throws {
    let good = try XCTUnwrap(
      NightCalibration(
        bed: [-60, -61, -59, -60, -90], doorway: [-80, -79, -81, -80, -80], date: date(5, 12)))
    XCTAssertEqual(good.enterCutoff, -70)
    XCTAssertEqual(good.exitCutoff, -76)
    XCTAssertFalse(good.isDoorwayTooStrong)

    let flat = try XCTUnwrap(
      NightCalibration(
        bed: Array(repeating: -65, count: 5), doorway: Array(repeating: -60, count: 5),
        date: date(5, 12)))
    XCTAssertTrue(flat.isDoorwayTooStrong)
    XCTAssertLessThan(flat.enterCutoff, flat.bedMedian)
    XCTAssertNil(NightCalibration(bed: [-60], doorway: [-80], date: date(5, 12)))
  }

  func testRoomCheck() {
    XCTAssertTrue(NightSignal.isInRoom(samples: [-60, -62, -95, -61, -60], enterCutoff: -65))
    XCTAssertFalse(NightSignal.isInRoom(samples: [-80, -62, -81, -79, -80], enterCutoff: -65))
    XCTAssertFalse(NightSignal.isInRoom(samples: [-50, -50], enterCutoff: -65))
    XCTAssertFalse(NightSignal.isUsable(0))
  }

  func testLeavingTakesSixtySeconds() {
    var detector = NightLeaveDetector()
    let start = date(5, 23)
    for second in 0..<60 {
      XCTAssertFalse(
        detector.add(rssi: -90, at: start.addingTimeInterval(Double(second)), exitCutoff: -76))
    }
    XCTAssertTrue(detector.add(rssi: -90, at: start.addingTimeInterval(60), exitCutoff: -76))
  }

  func testRecoveryAndSilenceRestartTheLeaveClock() {
    var detector = NightLeaveDetector()
    let start = date(5, 23)
    for second in 0..<120 {
      let rssi = (28..<34).contains(second) || (80..<86).contains(second) ? -60 : -90
      XCTAssertFalse(
        detector.add(rssi: rssi, at: start.addingTimeInterval(Double(second)), exitCutoff: -76))
    }
    detector.reset()
    XCTAssertFalse(detector.add(rssi: -90, at: start, exitCutoff: -76))
    XCTAssertFalse(detector.add(rssi: -90, at: start.addingTimeInterval(300), exitCutoff: -76))
  }
}
