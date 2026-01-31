//
//  HeartRateManager.swift
//  whoop-sports
//
//  Created by Julius Kopp on 1/31/26.
//

import SwiftUI
import CoreBluetooth
import Combine

@MainActor
final class HeartRateManager: NSObject, ObservableObject {
    // Published properties for SwiftUI
    @Published var bpm: Int?
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var statusMessage = "Initialisierung..."
    @Published var discoveredDevices: [CBPeripheral] = []
    @Published var batteryLevel: Int?
    
    // CoreBluetooth components
    private var centralManager: CBCentralManager!
    private var heartRatePeripheral: CBPeripheral?
    
    // Service and Characteristic UUIDs (Standard Bluetooth SIG)
    private let heartRateServiceUUID = CBUUID(string: "180D")
    private let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private let batteryServiceUUID = CBUUID(string: "180F")
    private let batteryLevelUUID = CBUUID(string: "2A19")
    
    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }
    
    func startScanning() {
        guard centralManager.state == .poweredOn else {
            statusMessage = "Bluetooth ist nicht bereit"
            return
        }
        
        isScanning = true
        statusMessage = "Suche nach WHOOP..."
        discoveredDevices.removeAll()
        
        // Scan specifically for devices offering the Heart Rate Service
        centralManager.scanForPeripherals(withServices: [heartRateServiceUUID], options: nil)
    }
    
    func stopScanning() {
        centralManager.stopScan()
        isScanning = false
        statusMessage = "Suche gestoppt"
    }
    
    func connect(to peripheral: CBPeripheral) {
        stopScanning()
        heartRatePeripheral = peripheral
        heartRatePeripheral?.delegate = self
        statusMessage = "Verbinde mit \(peripheral.name ?? "Gerät")..."
        centralManager.connect(peripheral, options: nil)
    }
    
    func disconnect() {
        if let peripheral = heartRatePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
    }
    
    // MARK: - Private Helpers
    
    private func parseHeartRate(from data: Data) -> Int? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }
        
        let flags = bytes[0]
        let is16Bit = (flags & 0x01) != 0
        
        if is16Bit {
            guard bytes.count >= 3 else { return nil }
            return Int(UInt16(bytes[1]) | (UInt16(bytes[2]) << 8))
        } else {
            return Int(bytes[1])
        }
    }
}

// MARK: - CBCentralManagerDelegate
extension HeartRateManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                self.statusMessage = "Bluetooth ist bereit"
                self.startScanning()
            case .poweredOff:
                self.statusMessage = "Bluetooth ist ausgeschaltet"
                self.bpm = nil
                self.isConnected = false
            case .unauthorized:
                self.statusMessage = "Bluetooth Berechtigung fehlt"
            case .unsupported:
                self.statusMessage = "BLE wird nicht unterstützt"
            case .resetting:
                self.statusMessage = "Bluetooth wird zurückgesetzt..."
            case .unknown:
                self.statusMessage = "Bluetooth Status unbekannt"
            @unknown default:
                self.statusMessage = "Unbekannter Bluetooth Status"
            }
        }
    }
    
    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        Task { @MainActor in
            if !self.discoveredDevices.contains(peripheral) {
                self.discoveredDevices.append(peripheral)
            }
            
            // Auto-connect if it's a WHOOP device
            if let name = peripheral.name, name.contains("WHOOP") {
                self.connect(to: peripheral)
            }
        }
    }
    
    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.isConnected = true
            self.statusMessage = "Verbunden"
            peripheral.discoverServices([self.heartRateServiceUUID, self.batteryServiceUUID])
        }
    }
    
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.isConnected = false
            self.bpm = nil
            self.batteryLevel = nil
            self.statusMessage = "Verbindung getrennt"
            self.startScanning()
        }
    }
    
    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.statusMessage = "Verbindung fehlgeschlagen"
            self.isConnected = false
        }
    }
}

// MARK: - CBPeripheralDelegate
extension HeartRateManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        
        Task { @MainActor in
            for service in services {
                if service.uuid == self.heartRateServiceUUID {
                    peripheral.discoverCharacteristics([self.heartRateMeasurementUUID], for: service)
                } else if service.uuid == self.batteryServiceUUID {
                    peripheral.discoverCharacteristics([self.batteryLevelUUID], for: service)
                }
            }
        }
    }
    
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        
        Task { @MainActor in
            for characteristic in characteristics {
                if characteristic.uuid == self.heartRateMeasurementUUID {
                    peripheral.setNotifyValue(true, for: characteristic)
                } else if characteristic.uuid == self.batteryLevelUUID {
                    peripheral.readValue(for: characteristic)
                }
            }
        }
    }
    
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        
        Task { @MainActor in
            if characteristic.uuid == self.heartRateMeasurementUUID {
                if let heartRate = self.parseHeartRate(from: data) {
                    self.bpm = heartRate
                }
            } else if characteristic.uuid == self.batteryLevelUUID {
                self.batteryLevel = Int(data[0])
            }
        }
    }
}
