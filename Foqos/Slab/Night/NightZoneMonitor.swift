import CoreBluetooth
import CoreLocation
import SwiftUI
import UIKit

enum NightWarning: String, CaseIterable, Identifiable {
  case locationNotAlways
  case preciseLocationOff
  case bluetoothOff
  case bluetoothDenied
  case backgroundRefreshOff
  case scheduleMissing

  var id: String { rawValue }

  var title: String {
    switch self {
    case .locationNotAlways: "Always location is off"
    case .preciseLocationOff: "Precise location is off"
    case .bluetoothOff: "Bluetooth is off"
    case .bluetoothDenied: "Bluetooth access is off"
    case .backgroundRefreshOff: "Background refresh is off"
    case .scheduleMissing: "Night hours aren't running"
    }
  }

  var message: String {
    switch self {
    case .locationNotAlways:
      "Slab Night can't notice you entering the bedroom. In Settings, set Location to Always."
    case .preciseLocationOff:
      "iOS hides beacons from apps without precise location. Turn on Precise Location in Settings."
    case .bluetoothOff:
      "Slab Night can't hear your beacon. A block that's already on stays on until the hours end."
    case .bluetoothDenied:
      "Slab can't check that Bluetooth is on or set up your device. Allow Bluetooth in Settings."
    case .backgroundRefreshOff:
      "iOS may not open Slab when you enter the bedroom. Turn on Background App Refresh in Settings."
    case .scheduleMissing:
      "iOS is no longer tracking your Night hours. Blocking won't start until this is fixed."
    }
  }
}

/// Watches the bedroom beacon. Created at launch, because iOS relaunches the app in the background
/// to deliver region events and expects a location delegate straight away.
final class NightZoneMonitor: NSObject, ObservableObject {
  static let shared = NightZoneMonitor()

  @Published private(set) var data = NightData()
  @Published private(set) var latestRSSI: Int?
  @Published private(set) var warnings: [NightWarning] = []
  @Published private(set) var authorizationStatus = CLAuthorizationStatus.notDetermined
  @Published private(set) var isRecording = false

  private static let regionIdentifier = "slab-night"

  private let locationManager = CLLocationManager()
  private var bluetooth: CBCentralManager?
  private var isStarted = false
  private var isForeground = false
  private var rangingConstraint: CLBeaconIdentityConstraint?

  private var isChecking = false
  private var checkID = 0
  private var checkSamples: [Int] = []
  private var checkTask = UIBackgroundTaskIdentifier.invalid

  private var recordedSamples: [Int] = []
  private var leaveDetector = NightLeaveDetector()
  private var clockTimer: Timer?

  var config: NightConfig { data.config }
  var state: NightState { data.status.state }
  var isLocked: Bool { state == .blocking || state == .checking }
  var hasLocationAccess: Bool {
    authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
  }

  // MARK: Lifecycle

  func start() {
    guard !isStarted else { return }
    isStarted = true
    locationManager.delegate = self
    authorizationStatus = locationManager.authorizationStatus
    reload()
    updateRegion()
    startBluetoothMonitoring()
  }

  func didBecomeActive() {
    isForeground = true
    leaveDetector.reset()
    apply(.clock)
    startBluetoothMonitoring()
    updateRegion()
    requestRegionState()
    updateRanging()
    refreshWarnings()

    clockTimer?.invalidate()
    clockTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
      self?.apply(.clock)
      self?.refreshWarnings()
    }
  }

  func didEnterBackground() {
    isForeground = false
    clockTimer?.invalidate()
    clockTimer = nil
    latestRSSI = nil
    updateRanging()
  }

  func updateConfig(_ change: (inout NightConfig) -> Void) {
    let previous = data.config
    guard let updated = NightStore.update({ change(&$0.config) }) else { return }
    data = updated

    if previous.isEnabled != config.isEnabled || previous.schedule != config.schedule
      || previous.isReady != config.isReady
    {
      repairSchedule()
    }
    apply(.clock)
    updateRegion()
    requestRegionState()
    startBluetoothMonitoring()
    updateRanging()
    refreshWarnings()
  }

  func repairSchedule() {
    do {
      try NightController.applySchedule(for: config)
    } catch {
      log("Could not register Night hours", detail: error.localizedDescription)
    }
    refreshWarnings()
  }

  func requestLocationAccess() {
    switch locationManager.authorizationStatus {
    case .notDetermined: locationManager.requestWhenInUseAuthorization()
    case .authorizedWhenInUse: locationManager.requestAlwaysAuthorization()
    default: Self.openSettings()
    }
  }

  static func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
  }

  func endNightEarly(reason: String) {
    apply(.endedEarly, detail: reason)
  }

  func reload() {
    data = NightStore.load()
  }

  func log(_ title: String, detail: String? = nil) {
    if let updated = NightStore.update({ $0.addLog(title, detail: detail) }) { data = updated }
  }

  @discardableResult
  private func apply(_ event: NightEvent, detail: String? = nil) -> NightState {
    let state = NightController.handle(event, detail: detail).state
    reload()
    return state
  }

  // MARK: Calibration

  /// Collects readings for one calibration spot. The app has to stay open.
  func recordSignal() async -> [Int] {
    await MainActor.run {
      recordedSamples = []
      isRecording = true
      updateRanging()
    }
    try? await Task.sleep(for: .seconds(NightSignal.calibrationDuration))
    return await MainActor.run {
      isRecording = false
      updateRanging()
      return recordedSamples
    }
  }

  // MARK: Region

  private func constraint(for unit: NightUnit) -> CLBeaconIdentityConstraint {
    CLBeaconIdentityConstraint(uuid: unit.beaconUUID, major: unit.major, minor: unit.minor)
  }

  private var monitoredRegion: CLBeaconRegion? {
    locationManager.monitoredRegions
      .first { $0.identifier == Self.regionIdentifier } as? CLBeaconRegion
  }

  private func updateRegion() {
    guard let unit = config.unit else {
      if let monitoredRegion { locationManager.stopMonitoring(for: monitoredRegion) }
      return
    }
    guard hasLocationAccess, CLLocationManager.isMonitoringAvailable(for: CLBeaconRegion.self)
    else { return }

    // Registering again would reset what iOS knows about being inside, so only do it on a change.
    if let current = monitoredRegion, current.uuid == unit.beaconUUID,
      current.major?.uint16Value == unit.major, current.minor?.uint16Value == unit.minor
    {
      return
    }
    let region = CLBeaconRegion(
      beaconIdentityConstraint: constraint(for: unit), identifier: Self.regionIdentifier)
    region.notifyOnEntry = true
    region.notifyOnExit = true
    // No enter event comes if you're already in bed when the hours start, or if the first check
    // was too weak. This makes turning on the screen inside the room run a new check.
    region.notifyEntryStateOnDisplay = true
    locationManager.startMonitoring(for: region)
    log("Watching for \(unit.name)")
  }

  private func requestRegionState() {
    if let monitoredRegion { locationManager.requestState(for: monitoredRegion) }
  }

  // MARK: Ranging

  private func updateRanging() {
    let wanted =
      (isForeground || isChecking || isRecording) && hasLocationAccess
      ? config.unit.map(constraint) : nil

    if let current = rangingConstraint, current != wanted {
      locationManager.stopRangingBeacons(satisfying: current)
      rangingConstraint = nil
    }
    if let wanted, rangingConstraint == nil {
      locationManager.startRangingBeacons(satisfying: wanted)
      rangingConstraint = wanted
    }
  }

  private func didRead(rssi: Int) {
    latestRSSI = rssi
    if isRecording { recordedSamples.append(rssi) }
    if isChecking {
      checkSamples.append(rssi)
      return
    }
    // A calibration walk must not start or end a block.
    guard isForeground, !isRecording, let calibration = config.calibration else { return }

    switch state {
    case .armed where rssi >= calibration.enterCutoff:
      beginCheck(reason: "Strong signal while Slab is open")
    case .blocking:
      if leaveDetector.add(rssi: rssi, at: Date(), exitCutoff: calibration.exitCutoff) {
        leaveDetector.reset()
        apply(
          .leftRoom,
          detail: "Signal under \(calibration.exitCutoff) dBm for 60 s, last \(rssi) dBm")
      }
    default:
      leaveDetector.reset()
    }
  }

  // MARK: Room check

  private func beginCheck(reason: String) {
    guard !isChecking, config.calibration != nil else { return }
    reload()
    guard state != .blocking else { return }

    // Ask for time before doing anything else: a region event only gives a few seconds.
    checkTask = UIApplication.shared.beginBackgroundTask(withName: "Slab room check") {
      [weak self] in
      self?.finishCheck(expired: true)
    }
    guard apply(.checkStarted, detail: reason) == .checking else {
      endCheckTask()
      return
    }

    isChecking = true
    checkID += 1
    checkSamples = []
    updateRanging()

    let id = checkID
    DispatchQueue.main.asyncAfter(deadline: .now() + NightSignal.checkDuration) { [weak self] in
      guard let self, self.checkID == id else { return }
      self.finishCheck(expired: false)
    }
  }

  private func finishCheck(expired: Bool) {
    guard isChecking else {
      endCheckTask()
      return
    }
    isChecking = false

    if let calibration = config.calibration {
      let median = NightSignal.median(checkSamples).map { "\($0) dBm" } ?? "none"
      let detail =
        "Median \(median) from \(checkSamples.count) readings, cutoff \(calibration.enterCutoff) dBm"
        + (expired ? ". iOS ended the check early" : "")
      let passed =
        !expired
        && NightSignal.isInRoom(samples: checkSamples, enterCutoff: calibration.enterCutoff)
      log("Room check \(passed ? "passed" : "failed")", detail: detail)
      apply(passed ? .checkPassed : .checkFailed, detail: detail)
    } else {
      apply(.checkFailed, detail: "No calibration")
    }
    leaveDetector.reset()
    updateRanging()
    endCheckTask()
  }

  private func endCheckTask() {
    guard checkTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(checkTask)
    checkTask = .invalid
  }

  // MARK: Leaving

  private func regionDidExit(reason: String) {
    reload()
    guard state == .blocking || state == .checking else {
      apply(.regionExit)
      return
    }

    // With Bluetooth off the beacon goes quiet too, but that doesn't mean the phone left.
    let task = UIApplication.shared.beginBackgroundTask(withName: "Slab region exit")
    waitForBluetoothState(attemptsLeft: 20) { [weak self] state in
      if state == .poweredOff {
        self?.log("Kept the current state", detail: "Beacon lost because Bluetooth is off")
      } else {
        self?.apply(.regionExit, detail: reason)
      }
      self?.refreshWarnings()
      if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }
  }

  // MARK: Bluetooth power

  /// Only used to tell "Bluetooth is off" from "the phone left". Never prompts for permission.
  private func startBluetoothMonitoring() {
    guard bluetooth == nil, config.unit != nil, CBCentralManager.authorization == .allowedAlways
    else { return }
    bluetooth = CBCentralManager(
      delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
  }

  private func waitForBluetoothState(
    attemptsLeft: Int, completion: @escaping (CBManagerState) -> Void
  ) {
    guard let bluetooth else {
      completion(.unknown)
      return
    }
    if (bluetooth.state == .unknown || bluetooth.state == .resetting) && attemptsLeft > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        self?.waitForBluetoothState(attemptsLeft: attemptsLeft - 1, completion: completion)
      }
      return
    }
    completion(bluetooth.state)
  }

  // MARK: Warnings

  func refreshWarnings() {
    var updated: [NightWarning] = []
    if config.isEnabled {
      if authorizationStatus != .authorizedAlways { updated.append(.locationNotAlways) }
      if hasLocationAccess && locationManager.accuracyAuthorization == .reducedAccuracy {
        updated.append(.preciseLocationOff)
      }
      if bluetooth?.state == .poweredOff { updated.append(.bluetoothOff) }
      if CBCentralManager.authorization == .denied { updated.append(.bluetoothDenied) }
      if UIApplication.shared.backgroundRefreshStatus != .available {
        updated.append(.backgroundRefreshOff)
      }
      if config.isReady && !NightController.isScheduleRegistered {
        updated.append(.scheduleMissing)
      }
    }
    if updated != warnings { warnings = updated }
  }
}

// MARK: - CLLocationManagerDelegate
extension NightZoneMonitor: CLLocationManagerDelegate {
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let previous = authorizationStatus
    authorizationStatus = manager.authorizationStatus
    if previous != authorizationStatus {
      log("Location permission changed", detail: authorizationStatus.slabDescription)
    }
    updateRegion()
    updateRanging()
    refreshWarnings()
  }

  func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
    guard region.identifier == Self.regionIdentifier else { return }
    reload()
    let isNight = config.activeWindow(at: Date()) != nil
    log("Region enter", detail: isNight ? nil : "Ignored, outside Night hours")
    if isNight { beginCheck(reason: "Entered the beacon's range") }
  }

  func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
    guard region.identifier == Self.regionIdentifier else { return }
    log("Region exit")
    regionDidExit(reason: "Left the beacon's range")
  }

  func locationManager(
    _ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion
  ) {
    guard region.identifier == Self.regionIdentifier else { return }
    reload()
    switch state {
    case .inside:
      if config.activeWindow(at: Date()) != nil {
        beginCheck(reason: "Screen on or app opened in the beacon's range")
      }
    case .outside:
      if self.state == .blocking { regionDidExit(reason: "iOS reports the phone is out of range") }
    case .unknown:
      break
    @unknown default:
      break
    }
  }

  func locationManager(
    _ manager: CLLocationManager, didRange beacons: [CLBeacon],
    satisfying beaconConstraint: CLBeaconIdentityConstraint
  ) {
    guard let rssi = beacons.first?.rssi, NightSignal.isUsable(rssi) else {
      latestRSSI = nil
      return
    }
    didRead(rssi: rssi)
  }

  func locationManager(
    _ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error
  ) {
    log("Region monitoring failed", detail: error.localizedDescription)
  }

  func locationManager(
    _ manager: CLLocationManager, didFailRangingFor beaconConstraint: CLBeaconIdentityConstraint,
    error: Error
  ) {
    log("Signal reading failed", detail: error.localizedDescription)
  }
}

// MARK: - CBCentralManagerDelegate
extension NightZoneMonitor: CBCentralManagerDelegate {
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    refreshWarnings()
    guard central.state == .poweredOn else { return }
    // Give iOS time to hear the beacon again before asking whether the phone is still in range.
    DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in
      self?.requestRegionState()
    }
  }
}

extension CLAuthorizationStatus {
  fileprivate var slabDescription: String {
    switch self {
    case .notDetermined: "Not asked yet"
    case .restricted: "Restricted"
    case .denied: "Off"
    case .authorizedAlways: "Always"
    case .authorizedWhenInUse: "While using the app"
    @unknown default: "Unknown"
    }
  }
}
