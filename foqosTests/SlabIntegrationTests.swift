import SwiftData
import XCTest

@testable import foqos

/// Runs against the real App Group files, so existing data is put back afterwards.
final class SlabIntegrationTests: ModelRegressionTestCase {
  private var savedNight = NightData()
  private var savedPucks: Data?
  private var savedUnblocks: Any?
  private let suite = UserDefaults(suiteName: NightStore.appGroup)!
  private let unblocksKey = "emergencyUnblocksRemaining"
  private let manager = StrategyManager.shared

  override func setUpWithError() throws {
    try super.setUpWithError()
    savedNight = NightStore.load()
    savedPucks = suite.data(forKey: "slabPucks")
    savedUnblocks = UserDefaults.standard.object(forKey: unblocksKey)
    UserDefaults.standard.set(5, forKey: unblocksKey)
    NightStore.update { $0 = NightData() }
    manager.activeSession = nil
  }

  override func tearDownWithError() throws {
    NightController.handle(.hoursEnded)
    NightStore.update { $0 = savedNight }
    NightZoneMonitor.shared.reload()
    AppBlockerUtil().deactivateRestrictions()
    suite.set(savedPucks, forKey: "slabPucks")
    UserDefaults.standard.set(savedUnblocks, forKey: unblocksKey)
    manager.activeSession = nil
    try super.tearDownWithError()
  }

  /// Night hours that contain now, whatever time the tests run.
  private func startNight(allowPuck: Bool = false) throws {
    let minute = NightSchedule.minuteOfDay(for: Date())
    let calibration = try XCTUnwrap(
      NightCalibration(
        bed: Array(repeating: -60, count: 5), doorway: Array(repeating: -80, count: 5),
        date: Date()))
    NightStore.update {
      $0.config.isEnabled = true
      $0.config.schedule = NightSchedule(
        startMinuteOfDay: (minute + 1380) % 1440, endMinuteOfDay: (minute + 120) % 1440)
      $0.config.domains = ["example.com"]
      $0.config.allowPuckToEndNight = allowPuck
      $0.config.unit = NightUnit(
        beaconUUID: SlabContract.defaultBeaconUUID, major: 1, minor: 0x3F9A, pairedAt: Date())
      $0.config.calibration = calibration
    }
    NightController.handle(.checkStarted)
    XCTAssertEqual(NightController.handle(.checkPassed).state, .blocking)
  }

  private func pairPuck(_ id: String = "9C41E07B") throws -> (SlabTapID, BlockedProfiles) {
    let profile = BlockedProfiles(name: "Desk", blockingStrategyId: NFCBlockingStrategy.id)
    context.insert(profile)
    try context.save()
    let tapID = try XCTUnwrap(SlabTapID(id))
    SlabPuckStore.shared.save(SlabPuck(id: tapID, name: "Desk", profileId: profile.id))
    addTeardownBlock { @MainActor in
      if let puck = SlabPuckStore.shared.puck(with: tapID) { SlabPuckStore.shared.remove(puck) }
    }
    return (tapID, profile)
  }

  func testNightStateIsSharedAndLogged() throws {
    try startNight()
    XCTAssertEqual(NightStore.load().status.state, .blocking)
    XCTAssertTrue(NightStore.load().log.contains { $0.title == "Block on" })
    XCTAssertEqual(NightController.handle(.regionExit).state, .armed)
    XCTAssertEqual(NightStore.load().log.last?.title, "Block off")
  }

  func testReplacingTheScheduleMidNightKeepsTheBlock() throws {
    try startNight()
    // iOS reports the end of an interval when its schedule is replaced.
    NightController.hoursDidEnd()
    XCTAssertEqual(NightStore.load().status.state, .blocking)
    NightController.hoursDidEnd(now: Date().addingTimeInterval(3 * 3600))
    XCTAssertEqual(NightStore.load().status.state, .idle)
  }

  func testLogIsCapped() {
    NightStore.update { data in
      for index in 0..<600 { data.addLog("\(index)") }
    }
    let log = NightStore.load().log
    XCTAssertEqual(log.count, NightData.maximumLogEntries)
    XCTAssertEqual(log.last?.title, "599")
  }

  func testConcurrentUpdatesAreNotLost() {
    DispatchQueue.concurrentPerform(iterations: 100) { index in
      NightStore.update { $0.addLog("\(index)") }
    }
    XCTAssertEqual(NightStore.load().log.count, 100)
  }

  func testPuckStartsAndStopsItsProfile() throws {
    let (id, profile) = try pairPuck()
    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertEqual(manager.activeSession?.blockedProfile.id, profile.id)
    XCTAssertEqual(manager.activeSession?.tag, "slab://tap/9C41E07B")
    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertNil(manager.activeSession)
  }

  func testPuckLinkOpenedWithoutATagIsNotAScan() {
    let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
    activity.webpageURL = URL(string: "https://davidcerrone.com/tap/9C41E07B")
    XCTAssertNil(SlabTapID(scannedIn: activity))
  }

  func testUnknownPuckIsIgnored() throws {
    let (id, _) = try pairPuck()
    let unknown = try XCTUnwrap(SlabTapID("00000000"))
    XCTAssertNotNil(manager.togglePuck(unknown, context: context))
    XCTAssertNil(manager.activeSession)

    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertNotNil(manager.togglePuck(unknown, context: context))
    XCTAssertNotNil(manager.activeSession)
  }

  func testTapSessionDoesNotTouchNight() throws {
    let (id, _) = try pairPuck()
    try startNight()
    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertEqual(NightStore.load().status.state, .blocking)
  }

  func testPuckEndsNightOnlyWhenAllowed() throws {
    let (id, _) = try pairPuck()
    try startNight(allowPuck: true)
    XCTAssertNil(manager.togglePuck(id, context: context))
    XCTAssertNil(manager.activeSession)
    XCTAssertEqual(NightStore.load().status.state, .idle)
    XCTAssertEqual(NightController.handle(.checkStarted).state, .idle)
  }

  func testEmergencyUnblockEndsTapAndNightForOneUnblock() throws {
    let (id, _) = try pairPuck()
    try startNight()
    XCTAssertNil(manager.togglePuck(id, context: context))
    let before = manager.getRemainingEmergencyUnblocks()

    manager.emergencyUnblock(context: context)
    XCTAssertNil(manager.activeSession)
    XCTAssertEqual(NightStore.load().status.state, .idle)
    XCTAssertEqual(manager.getRemainingEmergencyUnblocks(), before - 1)

    // Nothing is on, so nothing is spent.
    manager.emergencyUnblock(context: context)
    XCTAssertEqual(manager.getRemainingEmergencyUnblocks(), before - 1)
  }
}
