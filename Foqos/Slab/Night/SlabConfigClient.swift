import CoreBluetooth
import SwiftUI

struct SlabDeviceSettings: Equatable {
  var beaconUUID = SlabContract.defaultBeaconUUID
  var major = SlabContract.nightMajor
  var minor: UInt16 = 0
  var measuredPower: Int8 = 0
  var txPower: Int8 = 0
  var advertisingInterval: UInt16 = 0
  var firmwareVersion = ""
  var batteryLevel: Int?
}

/// Talks to a Slab Night device in setup mode. Used only while a setup screen is open.
final class SlabConfigClient: NSObject, ObservableObject {
  enum Phase: Equatable {
    case idle
    case scanning
    case connecting
    case reading
    case ready
    case saving
    case saved
    case failed(String)
  }

  struct Device: Identifiable {
    let peripheral: CBPeripheral
    let minor: UInt16
    var id: UUID { peripheral.identifier }
    var name: String { SlabContract.deviceName(minor: minor) }
  }

  @Published private(set) var phase = Phase.idle
  @Published private(set) var devices: [Device] = []
  @Published private(set) var settings = SlabDeviceSettings()

  private enum Operation {
    case read(CBCharacteristic)
    case write(CBCharacteristic, Data)
  }

  private static let configService = CBUUID(string: SlabContract.configServiceUUID)
  private static let batteryService = CBUUID(string: SlabContract.batteryServiceUUID)
  private static let batteryLevel = CBUUID(string: SlabContract.batteryLevelUUID)
  /// Setup mode ends after 60 s without a read or write, so read something while the screen is open.
  private static let keepAliveInterval: TimeInterval = 20

  private var central: CBCentralManager?
  private var device: Device?
  private var targetMinor: UInt16?
  private var characteristics: [CBUUID: CBCharacteristic] = [:]
  private var servicesLeft = 0
  private var operations: [Operation] = []
  private var keepAliveTimer: Timer?
  private var timeout: DispatchWorkItem?

  /// Pass a minor to connect to that unit as soon as it appears.
  func startScanning(for minor: UInt16? = nil) {
    stop()
    targetMinor = minor
    devices = []
    phase = .scanning
    if let central {
      scanIfPossible(central)
    } else {
      central = CBCentralManager(delegate: self, queue: nil)
    }
  }

  func connect(to device: Device) {
    guard let central, phase == .scanning else { return }
    central.stopScan()
    self.device = device
    characteristics = [:]
    phase = .connecting
    device.peripheral.delegate = self
    central.connect(device.peripheral)
    // connect() never gives up by itself.
    startTimeout(after: 15, message: "Couldn't connect. Hold the button for 3 seconds and retry.")
  }

  /// Writes the changed values, then Apply. The device puts them on air once it disconnects.
  func save(txPower: Int8, measuredPower: Int8, advertisingInterval: UInt16) {
    guard phase == .ready || phase == .saved else { return }
    var writes: [Operation] = []
    func add(_ kind: SlabContract.Characteristic, _ data: Data) {
      if let characteristic = characteristic(kind) { writes.append(.write(characteristic, data)) }
    }
    add(.txPower, SlabConfigCodec.data(txPower))
    add(.measuredPower, SlabConfigCodec.data(measuredPower))
    add(.advertisingInterval, SlabConfigCodec.data(advertisingInterval))
    add(.apply, Data([0x01]))

    phase = .saving
    enqueue(writes)
  }

  func stop() {
    timeout?.cancel()
    keepAliveTimer?.invalidate()
    keepAliveTimer = nil
    operations = []
    let peripheral = device?.peripheral
    device = nil
    phase = .idle
    guard let central, central.state == .poweredOn else { return }
    central.stopScan()
    if let peripheral { central.cancelPeripheralConnection(peripheral) }
  }

  private func fail(_ message: String) {
    stop()
    phase = .failed(message)
  }

  private func startTimeout(after seconds: TimeInterval, message: String) {
    timeout?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.fail(message) }
    timeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  }

  private func scanIfPossible(_ central: CBCentralManager) {
    guard phase == .scanning else { return }
    switch central.state {
    case .poweredOn:
      // The contract identifies devices by name, not by an advertised service.
      central.scanForPeripherals(withServices: nil)
    case .poweredOff:
      fail("Bluetooth is off. Turn it on and try again.")
    case .unauthorized:
      fail("Slab isn't allowed to use Bluetooth. Allow it in Settings.")
    case .unsupported:
      fail("This device doesn't support Bluetooth.")
    default:
      break
    }
  }

  // MARK: Operations, one at a time

  private func characteristic(_ kind: SlabContract.Characteristic) -> CBCharacteristic? {
    characteristics[CBUUID(string: kind.uuidString)]
  }

  private func enqueue(_ new: [Operation]) {
    let wasEmpty = operations.isEmpty
    operations += new
    if wasEmpty { runNext() }
  }

  private func runNext() {
    guard let peripheral = device?.peripheral else { return }
    guard let operation = operations.first else {
      operationsFinished()
      return
    }
    switch operation {
    case .read(let characteristic): peripheral.readValue(for: characteristic)
    case .write(let characteristic, let data):
      peripheral.writeValue(data, for: characteristic, type: .withResponse)
    }
  }

  private func operationsFinished() {
    switch phase {
    case .reading:
      guard settings.major == SlabContract.nightMajor, settings.minor == device?.minor else {
        fail("This device's settings don't match its name. Factory reset it and try again.")
        return
      }
      phase = .ready
      startKeepAlive()
    case .saving:
      phase = .saved
    default:
      break
    }
  }

  private func startKeepAlive() {
    keepAliveTimer?.invalidate()
    keepAliveTimer = Timer.scheduledTimer(withTimeInterval: Self.keepAliveInterval, repeats: true) {
      [weak self] _ in
      guard let self, self.operations.isEmpty,
        let characteristic = self.characteristic(.firmwareVersion)
      else { return }
      self.enqueue([.read(characteristic)])
    }
  }

  private func startReading() {
    let required = SlabContract.Characteristic.allCases
    guard required.allSatisfy({ characteristic($0) != nil }) else {
      fail("This device is missing some Slab settings. Update its firmware.")
      return
    }
    phase = .reading
    var reads = required.filter(\.isReadable).compactMap { characteristic($0) }
    if let battery = characteristics[Self.batteryLevel] { reads.append(battery) }
    enqueue(reads.map { .read($0) })
  }

  private func store(_ data: Data, for characteristic: CBCharacteristic) -> Bool {
    if characteristic.uuid == Self.batteryLevel {
      settings.batteryLevel = data.first.map(Int.init)
      return true
    }
    guard
      let kind = SlabContract.Characteristic.allCases.first(where: {
        CBUUID(string: $0.uuidString) == characteristic.uuid
      })
    else { return true }

    switch kind {
    case .beaconUUID:
      guard let value = SlabConfigCodec.uuid(data) else { return false }
      settings.beaconUUID = value
    case .major:
      guard let value = SlabConfigCodec.uint16(data) else { return false }
      settings.major = value
    case .minor:
      guard let value = SlabConfigCodec.uint16(data) else { return false }
      settings.minor = value
    case .measuredPower:
      guard let value = SlabConfigCodec.int8(data) else { return false }
      settings.measuredPower = value
    case .txPower:
      guard let value = SlabConfigCodec.int8(data) else { return false }
      settings.txPower = value
    case .advertisingInterval:
      guard let value = SlabConfigCodec.uint16(data) else { return false }
      settings.advertisingInterval = value
    case .firmwareVersion:
      settings.firmwareVersion = String(decoding: data, as: UTF8.self)
    case .apply:
      break
    }
    return true
  }

  private func message(for error: Error) -> String {
    let error = error as NSError
    if error.domain == CBATTErrorDomain {
      switch error.code {
      case 0x0D, 0x13:
        return "The device rejected a value. Nothing was changed."
      case CBATTError.insufficientAuthentication.rawValue,
        CBATTError.insufficientEncryption.rawValue,
        CBATTError.insufficientAuthorization.rawValue:
        return "Pairing didn't finish. Try again and tap Pair when iOS asks."
      default: break
      }
    }
    if error.domain == CBErrorDomain, error.code == CBError.peerRemovedPairingInformation.rawValue {
      return
        "The device was reset. In iOS Settings, open Bluetooth, forget it, then pair again."
    }
    return error.localizedDescription
  }
}

// MARK: - CBCentralManagerDelegate
extension SlabConfigClient: CBCentralManagerDelegate {
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if central.state == .poweredOn {
      scanIfPossible(central)
    } else if phase == .scanning {
      scanIfPossible(central)
    } else if central.state == .poweredOff, device != nil {
      fail("Bluetooth is off. Turn it on and try again.")
    }
  }

  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    // The advertised name is current; peripheral.name can be cached.
    let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
    guard let name, let minor = SlabContract.minor(fromDeviceName: name),
      targetMinor == nil || targetMinor == minor,
      !devices.contains(where: { $0.id == peripheral.identifier })
    else { return }

    let device = Device(peripheral: peripheral, minor: minor)
    devices.append(device)
    if targetMinor == minor { connect(to: device) }
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard peripheral == device?.peripheral else { return }
    timeout?.cancel()
    peripheral.discoverServices([Self.configService, Self.batteryService])
  }

  func centralManager(
    _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
  ) {
    guard peripheral == device?.peripheral else { return }
    fail(error.map(message) ?? "Couldn't connect to the device.")
  }

  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
  ) {
    guard peripheral == device?.peripheral else { return }
    if phase == .saved {
      stop()
      phase = .saved
      return
    }
    let nsError = error as NSError?
    let isLostBond =
      nsError?.domain == CBErrorDomain
      && nsError?.code == CBError.peerRemovedPairingInformation.rawValue
    fail(
      isLostBond
        ? message(for: error!)
        : "The device left setup mode. Hold its button for 3 seconds and try again.")
  }
}

// MARK: - CBPeripheralDelegate
extension SlabConfigClient: CBPeripheralDelegate {
  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard peripheral == device?.peripheral else { return }
    if let error {
      fail(message(for: error))
      return
    }
    let services = peripheral.services ?? []
    guard services.contains(where: { $0.uuid == Self.configService }) else {
      fail("This device doesn't have the Slab settings service.")
      return
    }
    servicesLeft = services.count
    for service in services { peripheral.discoverCharacteristics(nil, for: service) }
  }

  func peripheral(
    _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard peripheral == device?.peripheral else { return }
    if let error {
      fail(message(for: error))
      return
    }
    for characteristic in service.characteristics ?? [] {
      characteristics[characteristic.uuid] = characteristic
    }
    servicesLeft -= 1
    if servicesLeft == 0 { startReading() }
  }

  func peripheral(
    _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard peripheral == device?.peripheral, case .read(let expected)? = operations.first,
      expected.uuid == characteristic.uuid
    else { return }
    if let error {
      fail(message(for: error))
      return
    }
    guard let data = characteristic.value, store(data, for: characteristic) else {
      fail("The device sent a value Slab doesn't understand. Update its firmware.")
      return
    }
    operations.removeFirst()
    runNext()
  }

  func peripheral(
    _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard peripheral == device?.peripheral, case .write(let expected, let data)? = operations.first,
      expected.uuid == characteristic.uuid
    else { return }
    if let error {
      // Failing disconnects, and the device then drops values that were written but not applied.
      fail(message(for: error))
      return
    }
    _ = store(data, for: characteristic)
    operations.removeFirst()
    runNext()
  }
}
