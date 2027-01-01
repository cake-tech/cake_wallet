import Foundation
import IOKit
import IOKit.hid
import FlutterMacOS

/// Native macOS USB HID implementation of `MethodChannel('ledger_usb')` for `ledger_usb_plus`.
/// Supports all Ledger USB devices (VID 0x2c97, HID Usage Page 0xFFA0: Nano S/S+/X, Stax, Flex).
final class MacosLedgerUsbHandler: NSObject {
    private static let ledgerVendorID = 0x2c97
    private static let ledgerUsagePage = 0xFFA0
    private static let packetSize = 64

    private let controlQueue = DispatchQueue(label: "com.cake_wallet.ledger_usb.control", qos: .userInitiated)
    private let readQueue = DispatchQueue(label: "com.cake_wallet.ledger_usb.read", qos: .userInitiated)
    private let stateLock = NSLock()

    private var hidManager: IOHIDManager?
    private var hidRunLoop: CFRunLoop?
    private var hidThread: Thread?

    private var openDevice: IOHIDDevice?
    private var openDeviceIdentifier: String?
    private var reportBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)

    private var incomingPackets: [Data] = []
    private let packetSemaphore = DispatchSemaphore(value: 0)

    func register(binaryMessenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(
            name: "ledger_usb",
            binaryMessenger: binaryMessenger
        )
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(FlutterMethodNotImplemented)
                return
            }
            self.handle(call: call, result: result)
        }
        startHidThread()
    }

    deinit {
        closeOpenDeviceSync()
        if let rl = hidRunLoop {
            CFRunLoopStop(rl)
        }
        reportBuffer.deallocate()
    }

    private func startHidThread() {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self = self else {
                ready.signal()
                return
            }
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            let match: [String: Any] = [
                kIOHIDVendorIDKey as String: Self.ledgerVendorID,
                kIOHIDPrimaryUsagePageKey as String: Self.ledgerUsagePage,
            ]
            IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
            if let rl = CFRunLoopGetCurrent() {
                let context = Unmanaged.passUnretained(self).toOpaque()
                IOHIDManagerRegisterDeviceRemovalCallback(
                    manager,
                    { context, _, _, device in
                        guard let context = context else { return }
                        let handler = Unmanaged<MacosLedgerUsbHandler>.fromOpaque(context).takeUnretainedValue()
                        handler.handleDeviceRemoved(device)
                    },
                    context
                )
                IOHIDManagerScheduleWithRunLoop(manager, rl, CFRunLoopMode.defaultMode.rawValue)
                IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

                self.stateLock.lock()
                self.hidManager = manager
                self.hidRunLoop = rl
                self.stateLock.unlock()
            }

            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.cake_wallet.ledger_usb.runloop"
        thread.start()
        self.hidThread = thread
        _ = ready.wait(timeout: .now() + 2.0)
    }

    private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getDevices":
            controlQueue.async {
                let devices = self.enumerateDevices()
                DispatchQueue.main.async { result(devices) }
            }
        case "requestPermission":
            let args = call.arguments as? [String: Any]
            let identifier = args?["identifier"] as? String ?? ""
            controlQueue.async {
                let exists = self.findDevice(identifier: identifier) != nil
                DispatchQueue.main.async { result(exists) }
            }
        case "open":
            let args = call.arguments as? [String: Any]
            let identifier = args?["identifier"] as? String ?? ""
            controlQueue.async {
                let ok = self.openDevice(identifier: identifier)
                DispatchQueue.main.async { result(ok) }
            }
        case "close":
            controlQueue.async {
                self.closeOpenDeviceSync()
                DispatchQueue.main.async { result(true) }
            }
        case "transferOut":
            guard let args = call.arguments as? [String: Any],
                  let typedData = args["data"] as? FlutterStandardTypedData else {
                result(-1)
                return
            }
            let payload = typedData.data
            controlQueue.async {
                let written = self.writeReport(payload)
                DispatchQueue.main.async {
                    if written < 0 {
                        result(FlutterError(code: "USB_WRITE_FAILED", message: "Failed to write to Ledger USB device", details: nil))
                    } else {
                        result(written)
                    }
                }
            }
        case "transferIn":
            let args = call.arguments as? [String: Any]
            let timeoutMs = (args?["timeout"] as? NSNumber)?.intValue ?? 5000
            readQueue.async {
                let data = self.readReport(timeoutMs: timeoutMs)
                DispatchQueue.main.async {
                    if let data = data {
                        result(FlutterStandardTypedData(bytes: data))
                    } else {
                        result(FlutterError(code: "USB_TIMEOUT", message: "Ledger USB read timed out or disconnected", details: nil))
                    }
                }
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func currentHidDevices() -> [IOHIDDevice] {
        stateLock.lock()
        let manager = hidManager
        stateLock.unlock()
        guard let manager = manager,
              let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }
        return Array(deviceSet)
    }

    private func deviceIdentifier(for device: IOHIDDevice) -> String {
        let vid = intProperty(device, kIOHIDVendorIDKey)
        let pid = intProperty(device, kIOHIDProductIDKey)
        let loc = intProperty(device, kIOHIDLocationIDKey)
        return String(format: "%04x:%04x:%08x", vid, pid, loc)
    }

    private func intProperty(_ device: IOHIDDevice, _ key: String) -> Int {
        guard let val = IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber else {
            return 0
        }
        return val.intValue
    }

    private func stringProperty(_ device: IOHIDDevice, _ key: String) -> String {
        return (IOHIDDeviceGetProperty(device, key as CFString) as? String) ?? ""
    }

    private func enumerateDevices() -> [[String: Any]] {
        let devices = currentHidDevices()
        var seen = Set<String>()
        var result: [[String: Any]] = []

        for device in devices {
            let vid = intProperty(device, kIOHIDVendorIDKey)
            let pid = intProperty(device, kIOHIDProductIDKey)
            if vid != Self.ledgerVendorID { continue }

            let id = deviceIdentifier(for: device)
            if seen.contains(id) { continue }
            seen.insert(id)

            let loc = intProperty(device, kIOHIDLocationIDKey)
            let product = stringProperty(device, kIOHIDProductKey)
            let manufacturer = stringProperty(device, kIOHIDManufacturerKey)
            let displayName = product.isEmpty ? "Ledger" : product

            result.append([
                "identifier": id,
                "vendorId": vid,
                "productId": pid,
                "productName": displayName,
                "deviceId": loc,
                "deviceName": displayName,
                "manufacturerName": manufacturer.isEmpty ? "Ledger" : manufacturer,
                "configurationCount": 1,
            ])
        }
        return result
    }

    private func findDevice(identifier: String) -> IOHIDDevice? {
        for device in currentHidDevices() {
            if deviceIdentifier(for: device) == identifier {
                return device
            }
        }
        return nil
    }

    private func openDevice(identifier: String) -> Bool {
        closeOpenDeviceSync()

        guard let device = findDevice(identifier: identifier) else {
            return false
        }

        let status = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard status == kIOReturnSuccess else {
            return false
        }

        stateLock.lock()
        self.openDevice = device
        self.openDeviceIdentifier = identifier
        self.incomingPackets.removeAll()
        let rl = self.hidRunLoop
        stateLock.unlock()

        // Drain any stale semaphore counts
        while packetSemaphore.wait(timeout: .now()) == .success {}

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            reportBuffer,
            Self.packetSize,
            { context, _, _, _, _, report, reportLength in
                guard let context = context, reportLength > 0 else { return }
                let handler = Unmanaged<MacosLedgerUsbHandler>.fromOpaque(context).takeUnretainedValue()
                let data = Data(bytes: report, count: reportLength)
                handler.enqueuePacket(data)
            },
            context
        )

        if let rl = rl {
            IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)
        }
        return true
    }

    private func enqueuePacket(_ data: Data) {
        stateLock.lock()
        incomingPackets.append(data)
        stateLock.unlock()
        packetSemaphore.signal()
    }

    private func writeReport(_ data: Data) -> Int {
        stateLock.lock()
        let device = openDevice
        stateLock.unlock()
        guard let device = device else { return -1 }

        var buffer = [UInt8](repeating: 0, count: Self.packetSize)
        let copyLen = min(data.count, Self.packetSize)
        data.copyBytes(to: &buffer, count: copyLen)

        let status = IOHIDDeviceSetReport(
            device,
            kIOHIDReportTypeOutput,
            0,
            buffer,
            Self.packetSize
        )
        return status == kIOReturnSuccess ? copyLen : -1
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        stateLock.lock()
        let isCurrent = (openDevice != nil && openDevice == device)
        stateLock.unlock()
        if isCurrent {
            controlQueue.async {
                self.closeOpenDeviceSync()
            }
        }
    }

    private func readReport(timeoutMs: Int) -> Data? {
        // Ledger Monero ops / on-device confirmations can take >2s; use at least 30s unless disconnected
        let clampedMs = max(timeoutMs, 30_000)
        let waitResult = packetSemaphore.wait(timeout: .now() + .milliseconds(clampedMs))
        guard waitResult == .success else { return nil }

        stateLock.lock()
        defer { stateLock.unlock() }
        guard openDevice != nil, !incomingPackets.isEmpty else { return nil }
        return incomingPackets.removeFirst()
    }

    private func closeOpenDeviceSync() {
        stateLock.lock()
        let device = openDevice
        let rl = hidRunLoop
        openDevice = nil
        openDeviceIdentifier = nil
        incomingPackets.removeAll()
        stateLock.unlock()

        if let device = device {
            IOHIDDeviceRegisterInputReportCallback(device, reportBuffer, Self.packetSize, nil, nil)
            if let rl = rl {
                IOHIDDeviceUnscheduleFromRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        // Wake any blocked transferIn immediately so it returns USB_TIMEOUT cleanly
        packetSemaphore.signal()
    }
}
