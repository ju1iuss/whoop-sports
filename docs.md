# WHOOP Heart Rate Broadcast - Complete Documentation

## Table of Contents
1. [WHOOP Heart Rate Broadcast Overview](#whoop-heart-rate-broadcast-overview)
2. [Bluetooth Low Energy (BLE) Heart Rate Service Specification](#bluetooth-low-energy-ble-heart-rate-service-specification)
3. [CoreBluetooth Framework for macOS](#corebluetooth-framework-for-macos)
4. [Implementation Guide](#implementation-guide)
5. [Common Difficulties and Troubleshooting](#common-difficulties-and-troubleshooting)
6. [Swift/macOS Specific Considerations](#swiftmacos-specific-considerations)

---

## WHOOP Heart Rate Broadcast Overview

### What is Heart Rate Broadcast?

WHOOP devices can broadcast heart rate data over **Bluetooth Low Energy (BLE)** to other devices, functioning as a standard heart rate monitor. This feature allows third-party applications and devices (like Peloton, Zwift, Strava, bike computers, treadmills) to connect to WHOOP as they would connect to any standard Bluetooth heart rate chest strap.

### Key Points

- **No Developer Account Required**: You don't need WHOOP's official Developer Platform or API keys
- **Standard BLE Protocol**: WHOOP uses the standard Bluetooth SIG Heart Rate Service (UUID: 0x180D)
- **Requires Active WHOOP Account**: You must have an active WHOOP subscription to enable HR Broadcast
- **Must Be Enabled**: HR Broadcast must be manually enabled in the official WHOOP app

### How to Enable HR Broadcast

1. Open the WHOOP app
2. Navigate to: **Device/Strap Settings** → **Heart Rate Broadcast**
3. Toggle the feature **ON**
4. Once enabled, your WHOOP device will appear as a standard BLE heart rate sensor to other devices

### Compatible Devices and Apps

WHOOP HR Broadcast works with:
- **Fitness Apps**: Strava, Peloton, Zwift, TrainerRoad, FITIV
- **Equipment**: Peloton Bike/Tread, Concept2 ergometers, Wahoo bike computers
- **Custom Apps**: Any app that can connect to standard BLE heart rate sensors

---

## Bluetooth Low Energy (BLE) Heart Rate Service Specification

### GATT Framework Overview

Bluetooth Low Energy uses the **Generic Attribute Profile (GATT)** framework:
- **Profiles**: High-level definitions (e.g., Heart Rate Profile)
- **Services**: Collections of related characteristics (e.g., Heart Rate Service)
- **Characteristics**: Individual data points (e.g., Heart Rate Measurement)
- **Descriptors**: Metadata about characteristics

### Heart Rate Service (UUID: 0x180D)

The Heart Rate Service is a standard Bluetooth SIG service identified by UUID `0x180D` (or `180D` in string format).

#### Service Characteristics

| Characteristic | UUID | Property | Requirement |
|----------------|------|----------|-------------|
| Heart Rate Measurement | 0x2A37 | Notify | Mandatory |
| Body Sensor Location | 0x2A38 | Read | Optional |
| Heart Rate Control Point | 0x2A39 | Write | Conditional |

### Heart Rate Measurement Characteristic (UUID: 0x2A37)

This is the **primary characteristic** used to receive heart rate data. It uses the **Notify** property, meaning the peripheral (WHOOP) pushes data to the central (your app) when new measurements are available.

#### Data Format

The Heart Rate Measurement characteristic sends data in a specific byte format:

```
Byte 0: Flags (8-bit, mandatory)
Byte 1+: Heart Rate Value (8-bit or 16-bit, depending on flags)
Byte 2-3: Energy Expended (16-bit, optional, if flag bit 3 is set)
Byte 4+: RR-Intervals (16-bit each, optional, if flag bit 4 is set)
```

#### Flags Byte Breakdown

The first byte (flags) contains important information:

| Bit | Name | Description |
|-----|------|-------------|
| 0 | Heart Rate Value Format | 0 = UINT8 (1 byte), 1 = UINT16 (2 bytes) |
| 1-2 | Sensor Contact | 00 = Not supported, 01 = Not detected, 10 = Detected, 11 = Supported and detected |
| 3 | Energy Expended | 0 = Not present, 1 = Present (2 bytes follow) |
| 4 | RR-Interval | 0 = Not present, 1 = Present (multiple 16-bit values) |
| 5-7 | Reserved | Reserved for future use (RFU) |

#### Parsing Heart Rate Data

**Step 1: Read the flags byte**
```swift
let flags = data[0]
```

**Step 2: Determine heart rate format**
```swift
let is16Bit = (flags & 0x01) != 0
```

**Step 3: Extract heart rate value**
```swift
var heartRate: UInt16

if is16Bit {
    // 16-bit format: bytes 1-2 (little-endian)
    heartRate = UInt16(data[1]) | (UInt16(data[2]) << 8)
} else {
    // 8-bit format: byte 1 only
    heartRate = UInt16(data[1])
}
```

**Step 4: Check for additional data (optional)**
```swift
let hasEnergyExpended = (flags & 0x08) != 0  // Bit 3
let hasRRIntervals = (flags & 0x10) != 0      // Bit 4

var energyExpended: UInt16? = nil
var rrIntervals: [UInt16] = []

if hasEnergyExpended {
    // Energy expended is at bytes 2-3 (if 8-bit HR) or bytes 3-4 (if 16-bit HR)
    let offset = is16Bit ? 3 : 2
    energyExpended = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
}

if hasRRIntervals {
    // RR-Intervals follow energy expended (if present)
    // Each RR-Interval is 16-bit (2 bytes)
    // Resolution: 1/1024 seconds
    let startOffset = (is16Bit ? 3 : 2) + (hasEnergyExpended ? 2 : 0)
    var offset = startOffset
    
    while offset + 1 < data.count {
        let rr = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
        rrIntervals.append(rr)
        offset += 2
    }
}
```

### Maximum Packet Size

- Standard BLE ATT MTU: 23 bytes
- With 8-bit HR format and no additional data: 2 bytes minimum
- With 16-bit HR format, energy expended, and RR-intervals: Up to 23 bytes

**RR-Interval Limits** (with 23-byte MTU):
- **8-bit HR format**:
  - With Energy Expended: Maximum 8 RR-intervals
  - Without Energy Expended: Maximum 9 RR-intervals
- **16-bit HR format**:
  - With Energy Expended: Maximum 7 RR-intervals
  - Without Energy Expended: Maximum 8 RR-intervals

---

## CoreBluetooth Framework for macOS

### Overview

**CoreBluetooth** is Apple's framework for interacting with Bluetooth Low Energy devices on macOS, iOS, iPadOS, watchOS, and tvOS. It provides a high-level API for:
- Scanning for BLE peripherals
- Connecting to peripherals
- Discovering services and characteristics
- Reading/writing characteristic values
- Receiving notifications

### Key Classes

#### CBCentralManager
- **Role**: Represents your app (Central)
- **Responsibilities**: 
  - Managing Bluetooth state
  - Scanning for peripherals
  - Connecting/disconnecting to peripherals
- **Delegate**: `CBCentralManagerDelegate`

#### CBPeripheral
- **Role**: Represents a remote BLE device (e.g., WHOOP)
- **Responsibilities**:
  - Discovering services
  - Discovering characteristics
  - Reading/writing characteristics
- **Delegate**: `CBPeripheralDelegate`

#### CBService
- Represents a service offered by a peripheral
- Contains characteristics

#### CBCharacteristic
- Represents a specific data point within a service
- Has properties (read, write, notify, etc.)
- Contains the actual data values

#### CBUUID
- Represents a UUID (16-bit or 128-bit)
- Used to identify services and characteristics

### CoreBluetooth Architecture

```
CBCentralManager (Your App)
    ↓ scans for
CBPeripheral (WHOOP Device)
    ↓ contains
CBService (Heart Rate Service: 0x180D)
    ↓ contains
CBCharacteristic (Heart Rate Measurement: 0x2A37)
    ↓ sends notifications
Your App receives heart rate data
```

---

## Implementation Guide

### Step 1: Project Setup

#### 1.1 Create macOS App
- Create a new macOS app project in Xcode
- Choose **SwiftUI** or **AppKit** (SwiftUI recommended)

#### 1.2 Add Bluetooth Entitlement
1. Select your target in Xcode
2. Go to **Signing & Capabilities**
3. Click **+ Capability**
4. Add **App Sandbox**
5. Check **Bluetooth** under App Sandbox

#### 1.3 Add Info.plist Permissions

**For SwiftUI Projects** (Info.plist may not exist by default):
1. Right-click your project
2. Select **New File** → **Property List**
3. Name it `Info.plist`
4. Add to your target's **Build Settings** → **Info.plist File**

**Add Required Keys**:
```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>This app needs Bluetooth access to connect to your WHOOP device and display heart rate data.</string>
```

**Note**: `NSBluetoothPeripheralUsageDescription` is deprecated for iOS 13+ and macOS, but may be required for older deployment targets.

#### 1.4 Import Framework
```swift
import CoreBluetooth
```

### Step 2: Create Heart Rate Manager

#### 2.1 ObservableObject Class
```swift
import SwiftUI
import CoreBluetooth

class HeartRateManager: NSObject, ObservableObject {
    // Published properties for SwiftUI
    @Published var bpm: Int?
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var statusMessage = "Ready"
    
    // CoreBluetooth components
    private var centralManager: CBCentralManager!
    private var heartRatePeripheral: CBPeripheral?
    
    // Service and Characteristic UUIDs
    private let heartRateServiceUUID = CBUUID(string: "180D")
    private let heartRateMeasurementUUID = CBUUID(string: "2A37")
    
    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }
}
```

### Step 3: Implement CBCentralManagerDelegate

```swift
extension HeartRateManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            statusMessage = "Bluetooth is ON"
            // Ready to scan
        case .poweredOff:
            statusMessage = "Bluetooth is OFF"
            bpm = nil
            isConnected = false
        case .unauthorized:
            statusMessage = "Bluetooth permission denied"
        case .unsupported:
            statusMessage = "Bluetooth LE not supported"
        case .resetting:
            statusMessage = "Bluetooth resetting..."
        case .unknown:
            statusMessage = "Bluetooth state unknown"
        @unknown default:
            statusMessage = "Unknown Bluetooth state"
        }
    }
    
    func centralManager(_ central: CBCentralManager, 
                       didDiscover peripheral: CBPeripheral,
                       advertisementData: [String : Any],
                       rssi RSSI: NSNumber) {
        
        // Check if peripheral advertises Heart Rate Service
        if let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
           serviceUUIDs.contains(heartRateServiceUUID) {
            
            // Found a heart rate device
            heartRatePeripheral = peripheral
            centralManager.stopScan()
            isScanning = false
            statusMessage = "Connecting to \(peripheral.name ?? "Unknown")..."
            
            // Connect to the peripheral
            centralManager.connect(peripheral, options: nil)
        }
    }
    
    func centralManager(_ central: CBCentralManager, 
                       didConnect peripheral: CBPeripheral) {
        statusMessage = "Connected"
        isConnected = true
        
        // Set peripheral delegate
        peripheral.delegate = self
        
        // Discover Heart Rate Service
        peripheral.discoverServices([heartRateServiceUUID])
    }
    
    func centralManager(_ central: CBCentralManager, 
                       didDisconnectPeripheral peripheral: CBPeripheral,
                       error: Error?) {
        statusMessage = "Disconnected"
        isConnected = false
        bpm = nil
        heartRatePeripheral = nil
        
        if let error = error {
            statusMessage = "Disconnected: \(error.localizedDescription)"
        }
    }
    
    func centralManager(_ central: CBCentralManager, 
                       didFailToConnect peripheral: CBPeripheral,
                       error: Error?) {
        statusMessage = "Failed to connect: \(error?.localizedDescription ?? "Unknown error")"
        isConnected = false
        heartRatePeripheral = nil
    }
}
```

### Step 4: Implement CBPeripheralDelegate

```swift
extension HeartRateManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, 
                   didDiscoverServices error: Error?) {
        if let error = error {
            statusMessage = "Service discovery failed: \(error.localizedDescription)"
            return
        }
        
        guard let services = peripheral.services else { return }
        
        // Find Heart Rate Service
        for service in services {
            if service.uuid == heartRateServiceUUID {
                // Discover Heart Rate Measurement Characteristic
                peripheral.discoverCharacteristics([heartRateMeasurementUUID], 
                                                 for: service)
                break
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral,
                   didDiscoverCharacteristicsFor service: CBService,
                   error: Error?) {
        if let error = error {
            statusMessage = "Characteristic discovery failed: \(error.localizedDescription)"
            return
        }
        
        guard let characteristics = service.characteristics else { return }
        
        // Find Heart Rate Measurement Characteristic
        for characteristic in characteristics {
            if characteristic.uuid == heartRateMeasurementUUID {
                // Enable notifications
                peripheral.setNotifyValue(true, for: characteristic)
                statusMessage = "Receiving heart rate data..."
                break
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral,
                   didUpdateValueFor characteristic: CBCharacteristic,
                   error: Error?) {
        if let error = error {
            statusMessage = "Update failed: \(error.localizedDescription)"
            return
        }
        
        guard let data = characteristic.value else { return }
        
        // Parse heart rate data
        let heartRate = parseHeartRateData(data)
        
        DispatchQueue.main.async {
            self.bpm = heartRate
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral,
                   didUpdateNotificationStateFor characteristic: CBCharacteristic,
                   error: Error?) {
        if let error = error {
            statusMessage = "Notification setup failed: \(error.localizedDescription)"
            return
        }
        
        if characteristic.isNotifying {
            statusMessage = "Notifications enabled"
        } else {
            statusMessage = "Notifications disabled"
        }
    }
}
```

### Step 5: Parse Heart Rate Data

```swift
private func parseHeartRateData(_ data: Data) -> Int? {
    guard data.count >= 2 else { return nil }
    
    let bytes = [UInt8](data)
    let flags = bytes[0]
    
    // Check if heart rate is 8-bit or 16-bit
    let is16Bit = (flags & 0x01) != 0
    
    var heartRate: UInt16
    
    if is16Bit {
        // 16-bit format
        guard data.count >= 3 else { return nil }
        heartRate = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
    } else {
        // 8-bit format
        heartRate = UInt16(bytes[1])
    }
    
    return Int(heartRate)
}
```

### Step 6: Add Scan/Disconnect Methods

```swift
func startScanning() {
    guard centralManager.state == .poweredOn else {
        statusMessage = "Bluetooth is not available"
        return
    }
    
    isScanning = true
    statusMessage = "Scanning for heart rate devices..."
    
    // Scan for peripherals advertising Heart Rate Service
    centralManager.scanForPeripherals(withServices: [heartRateServiceUUID], 
                                     options: nil)
}

func stopScanning() {
    centralManager.stopScan()
    isScanning = false
    statusMessage = "Scan stopped"
}

func disconnect() {
    if let peripheral = heartRatePeripheral {
        centralManager.cancelPeripheralConnection(peripheral)
    }
}
```

### Step 7: Create SwiftUI View

```swift
import SwiftUI

struct ContentView: View {
    @StateObject private var heartRateManager = HeartRateManager()
    
    var body: some View {
        VStack(spacing: 30) {
            // Status
            Text(heartRateManager.statusMessage)
                .font(.headline)
                .foregroundColor(.secondary)
            
            // Heart Rate Display
            if let bpm = heartRateManager.bpm {
                VStack {
                    Text("\(bpm)")
                        .font(.system(size: 80, weight: .bold))
                    Text("BPM")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            } else {
                Text("--")
                    .font(.system(size: 80, weight: .bold))
                    .foregroundColor(.secondary)
            }
            
            // Controls
            HStack(spacing: 20) {
                if !heartRateManager.isConnected {
                    Button(action: {
                        heartRateManager.startScanning()
                    }) {
                        Text("Scan")
                            .frame(width: 100, height: 40)
                    }
                    .disabled(heartRateManager.isScanning)
                } else {
                    Button(action: {
                        heartRateManager.disconnect()
                    }) {
                        Text("Disconnect")
                            .frame(width: 100, height: 40)
                    }
                }
            }
        }
        .padding()
        .frame(width: 400, height: 300)
    }
}
```

---

## Common Difficulties and Troubleshooting

### 1. Bluetooth Permissions Issues

#### Problem: App crashes with "NSBluetoothAlwaysUsageDescription" error

**Solution**:
- Ensure `Info.plist` contains `NSBluetoothAlwaysUsageDescription` key
- For SwiftUI projects, you may need to manually create `Info.plist`
- Add the key in Xcode: Target → Info → Custom iOS Target Properties → Add "Privacy - Bluetooth Always Usage Description"

#### Problem: Bluetooth state remains `.unauthorized`

**Solution**:
- Check System Preferences → Security & Privacy → Privacy → Bluetooth
- Ensure your app is listed and enabled
- If denied, user must manually enable in System Preferences
- Delete and reinstall app to trigger permission dialog again

#### Problem: Permission dialog doesn't appear

**Solution**:
- Ensure `NSBluetoothAlwaysUsageDescription` is in `Info.plist`
- Check that the key value is not empty
- Verify Info.plist is included in target's build settings
- Try deleting app and reinstalling

### 2. Connection Issues

#### Problem: Device not found during scan

**Possible Causes**:
- HR Broadcast not enabled in WHOOP app
- WHOOP device not powered on or not in range
- Scanning for wrong service UUID
- Bluetooth not powered on

**Solutions**:
- Verify HR Broadcast is ON in WHOOP app
- Check WHOOP device battery level
- Ensure Bluetooth is enabled on Mac
- Try scanning without service filter: `scanForPeripherals(withServices: nil, options: nil)`
- Check device name in advertisement data

#### Problem: Connection fails immediately

**Possible Causes**:
- Peripheral already connected to another device
- Peripheral rejected connection
- Bluetooth stack issue

**Solutions**:
- Disconnect WHOOP from other devices/apps first
- Wait a few seconds before retrying
- Restart Bluetooth on Mac: System Preferences → Bluetooth → Turn Off/On
- Reset WHOOP device

#### Problem: Connection succeeds but no data received

**Possible Causes**:
- Notifications not enabled
- Wrong characteristic UUID
- Characteristic doesn't support notifications
- Peripheral not sending data

**Solutions**:
- Verify `setNotifyValue(true, for: characteristic)` is called
- Check `didUpdateNotificationStateFor` delegate method for errors
- Verify characteristic UUID is `0x2A37`
- Ensure WHOOP is actively measuring (worn properly)

### 3. Data Parsing Issues

#### Problem: Heart rate values are incorrect (too high/low)

**Possible Causes**:
- Wrong byte order (endianness)
- Incorrect flag interpretation
- Reading wrong bytes

**Solutions**:
- Verify flag bit 0 interpretation (0 = 8-bit, 1 = 16-bit)
- Check byte order: BLE uses little-endian
- Use proper bitwise operations: `(flags & 0x01) != 0`
- Log raw bytes for debugging

#### Problem: App crashes when parsing data

**Possible Causes**:
- Array index out of bounds
- Data length shorter than expected
- Nil data

**Solutions**:
- Always check `data.count` before accessing bytes
- Use guard statements: `guard data.count >= 2 else { return }`
- Handle optional data: `guard let data = characteristic.value else { return }`

### 4. macOS-Specific Issues

#### Problem: App Sandbox prevents Bluetooth access

**Solution**:
- Enable Bluetooth capability in Signing & Capabilities
- Check "Bluetooth" under App Sandbox
- Ensure entitlement is added to project

#### Problem: Bluetooth state never reaches `.poweredOn`

**Possible Causes**:
- Bluetooth hardware disabled
- macOS Bluetooth daemon issue
- Permission denied

**Solutions**:
- Check System Preferences → Bluetooth
- Restart Bluetooth: `sudo killall bluetoothd` (requires admin)
- Reset Bluetooth: Hold Shift+Option, click Bluetooth menu, select "Reset the Bluetooth module"
- Check Console.app for Bluetooth errors

#### Problem: App works in debug but not when distributed

**Possible Causes**:
- Missing entitlements in release build
- Code signing issues
- Hardened Runtime restrictions

**Solutions**:
- Verify entitlements are included in release build
- Check code signing settings
- Add Bluetooth exception to Hardened Runtime if needed

### 5. Performance Issues

#### Problem: High CPU usage

**Possible Causes**:
- Too frequent UI updates
- Not using main queue for UI updates
- Continuous scanning

**Solutions**:
- Stop scanning after finding device
- Use `DispatchQueue.main.async` for UI updates
- Throttle updates if needed (e.g., update UI max once per second)

#### Problem: Battery drain

**Solutions**:
- Stop scanning when connected
- Disconnect when app is backgrounded (if appropriate)
- Use efficient notification handling

### 6. WHOOP-Specific Issues

#### Problem: WHOOP device not broadcasting

**Solutions**:
- Verify HR Broadcast is enabled in WHOOP app
- Check WHOOP device battery level
- Ensure WHOOP strap is worn properly (good skin contact)
- Restart WHOOP device
- Update WHOOP app to latest version

#### Problem: Heart rate readings are 0 or invalid

**Possible Causes**:
- Poor sensor contact
- WHOOP device not properly positioned
- Device needs calibration

**Solutions**:
- Ensure WHOOP strap is tight enough
- Clean sensor area
- Wait for device to stabilize (may take 30-60 seconds)
- Check WHOOP app for device status

---

## Swift/macOS Specific Considerations

### 1. Threading

**Important**: All CoreBluetooth delegate methods are called on a background queue. Always update UI on the main queue:

```swift
func peripheral(_ peripheral: CBPeripheral,
               didUpdateValueFor characteristic: CBCharacteristic,
               error: Error?) {
    // Parse on background queue (OK)
    let heartRate = parseHeartRateData(data)
    
    // Update UI on main queue (REQUIRED)
    DispatchQueue.main.async {
        self.bpm = heartRate
    }
}
```

### 2. State Management

**CBCentralManager State**:
- Always check `centralManager.state == .poweredOn` before scanning/connecting
- Handle all state transitions in `centralManagerDidUpdateState`
- Don't assume state remains constant

**Peripheral State**:
- Retain peripheral reference: `self.heartRatePeripheral = peripheral`
- Set delegate: `peripheral.delegate = self`
- Check connection state: `peripheral.state == .connected`

### 3. Memory Management

- **Retain Peripherals**: CoreBluetooth doesn't retain discovered peripherals
- **Weak References**: Use `weak` for delegates if needed to avoid retain cycles
- **Cleanup**: Cancel connections and stop scanning when done

### 4. Error Handling

Always implement error handling in delegate methods:

```swift
func peripheral(_ peripheral: CBPeripheral,
               didDiscoverServices error: Error?) {
    if let error = error {
        // Handle error appropriately
        print("Error: \(error.localizedDescription)")
        return
    }
    // Continue with success path
}
```

### 5. UUID Format

**16-bit UUIDs** (standard services/characteristics):
```swift
let uuid = CBUUID(string: "180D")  // Heart Rate Service
let uuid = CBUUID(string: "2A37")  // Heart Rate Measurement
```

**128-bit UUIDs** (custom services):
```swift
let uuid = CBUUID(string: "0000180D-0000-1000-8000-00805F9B34FB")
```

**Note**: CoreBluetooth automatically converts 16-bit UUIDs to full 128-bit format internally.

### 6. Scanning Options

**Scan with Service Filter** (recommended for efficiency):
```swift
centralManager.scanForPeripherals(withServices: [heartRateServiceUUID], 
                                 options: nil)
```

**Scan All Devices** (for debugging):
```swift
centralManager.scanForPeripherals(withServices: nil, options: nil)
```

**Scan Options**:
```swift
let options: [String: Any] = [
    CBCentralManagerScanOptionAllowDuplicatesKey: false  // Don't report same device multiple times
]
centralManager.scanForPeripherals(withServices: [heartRateServiceUUID], 
                                 options: options)
```

### 7. Connection Options

**Basic Connection**:
```swift
centralManager.connect(peripheral, options: nil)
```

**Connection with Options**:
```swift
let options: [String: Any] = [
    CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
]
centralManager.connect(peripheral, options: options)
```

### 8. Notification Handling

**Enable Notifications**:
```swift
peripheral.setNotifyValue(true, for: characteristic)
```

**Disable Notifications**:
```swift
peripheral.setNotifyValue(false, for: characteristic)
```

**Check Notification State**:
```swift
if characteristic.isNotifying {
    // Receiving notifications
}
```

### 9. Reading Characteristics

**Read Once** (if characteristic supports read):
```swift
peripheral.readValue(for: characteristic)
```

**Receive Updates** (preferred for heart rate):
```swift
peripheral.setNotifyValue(true, for: characteristic)
// Updates received in didUpdateValueFor delegate method
```

### 10. App Lifecycle

**Handle App Activation/Deactivation**:
```swift
// In AppDelegate or SceneDelegate
func applicationDidBecomeActive(_ application: NSApplication) {
    // Reconnect if needed
}

func applicationWillResignActive(_ application: NSApplication) {
    // Optionally disconnect to save battery
}
```

### 11. Debugging Tips

**Enable CoreBluetooth Logging**:
- Set environment variable: `-com.apple.bluetoothd`
- Check Console.app for Bluetooth logs

**Log Advertisement Data**:
```swift
func centralManager(_ central: CBCentralManager, 
                   didDiscover peripheral: CBPeripheral,
                   advertisementData: [String : Any],
                   rssi RSSI: NSNumber) {
    print("Found: \(peripheral.name ?? "Unknown")")
    print("RSSI: \(RSSI)")
    print("Advertisement Data: \(advertisementData)")
}
```

**Log Raw Data**:
```swift
func peripheral(_ peripheral: CBPeripheral,
               didUpdateValueFor characteristic: CBCharacteristic,
               error: Error?) {
    if let data = characteristic.value {
        print("Raw data: \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")
    }
}
```

---

## Additional Resources

### Official Documentation
- [Apple CoreBluetooth Documentation](https://developer.apple.com/documentation/corebluetooth)
- [Bluetooth SIG Heart Rate Service Specification](https://www.bluetooth.com/specifications/specs/heart-rate-service-1-0/)
- [Bluetooth SIG GATT Specifications](https://www.bluetooth.com/specifications/specs/core-specification/)

### WHOOP Resources
- WHOOP Support: Enable Heart Rate Broadcast
- WHOOP Community Forums

### Example Projects
- Apple's CoreBluetooth sample code
- GitHub repositories for BLE heart rate monitor implementations

---

## Summary

Building a macOS Swift app to connect to WHOOP via Heart Rate Broadcast involves:

1. **Setup**: Add Bluetooth entitlement and Info.plist permissions
2. **CoreBluetooth**: Implement CBCentralManager and CBPeripheral delegates
3. **Scanning**: Scan for devices advertising Heart Rate Service (0x180D)
4. **Connection**: Connect to discovered peripheral
5. **Discovery**: Discover Heart Rate Service and Heart Rate Measurement Characteristic (0x2A37)
6. **Notifications**: Enable notifications to receive heart rate data
7. **Parsing**: Parse the data according to BLE Heart Rate specification
8. **UI**: Display heart rate in real-time using SwiftUI

The main challenges are:
- Proper permission setup
- Correct UUID usage
- Proper data parsing (flags, byte order)
- Threading (UI updates on main queue)
- Error handling
- Connection state management

With proper implementation, you can create a beautiful real-time heart rate display app that connects to WHOOP without needing the official Developer Platform.
