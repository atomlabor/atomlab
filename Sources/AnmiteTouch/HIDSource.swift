// HIDSource.swift
// Liest den Touch-Chip des Anmite A140W05T (USB 27C0:0859) direkt aus und nimmt ihn exklusiv,
// damit macOS die Berührungen nicht zusätzlich als Mausbewegung auf dem falschen Bildschirm deutet.

import Foundation
import IOKit
import IOKit.hid

final class HIDSource {
    static let vendorID = 0x27C0, productID = 0x0859

    struct State: Equatable {
        var connected = false, exclusive = false, notPermitted = false, multitouch = false
        var lastError: String?
    }

    /// Vollständiger Bericht inklusive Report-ID an erster Stelle.
    var onReport: (([UInt8]) -> Void)?
    var onState: ((State) -> Void)?
    private(set) var state = State() { didSet { if state != oldValue { onState?(state) } } }

    private final class Interface {
        let device: IOHIDDevice, isDigitizer: Bool, buffer: UnsafeMutablePointer<UInt8>
        unowned let source: HIDSource
        var open = false, exclusive = false
        static let size = 256
        init(_ d: IOHIDDevice, digitizer: Bool, source: HIDSource) {
            device = d; isDigitizer = digitizer; self.source = source
            buffer = .allocate(capacity: Self.size); buffer.initialize(repeating: 0, count: Self.size)
        }
        deinit { buffer.deallocate() }
    }

    private var manager: IOHIDManager?
    private var interfaces: [Interface] = []
    private var retry: Timer?

    func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        func match(_ page: Int, _ usage: Int) -> [String: Any] {
            [kIOHIDVendorIDKey: Self.vendorID, kIOHIDProductIDKey: Self.productID,
             kIOHIDDeviceUsagePageKey: page, kIOHIDDeviceUsageKey: usage]
        }
        IOHIDManagerSetDeviceMatchingMultiple(m, [
            match(kHIDPage_Digitizer, kHIDUsage_Dig_TouchScreen),
            match(kHIDPage_GenericDesktop, kHIDUsage_GD_Mouse),
        ] as CFArray)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, dev in
            Unmanaged<HIDSource>.fromOpaque(ctx!).takeUnretainedValue().attach(dev)
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, dev in
            Unmanaged<HIDSource>.fromOpaque(ctx!).takeUnretainedValue().detach(dev)
        }, me)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        manager = m
    }

    func stop() {
        retry?.invalidate(); retry = nil
        interfaces.forEach(close); interfaces = []
        if let m = manager {
            IOHIDManagerRegisterDeviceMatchingCallback(m, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(m, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }
        manager = nil
        state = State()
    }

    /// Nach dem Aufwachen und nach erteilten Rechten alles frisch öffnen.
    func restart() { stop(); start() }

    private func attach(_ d: IOHIDDevice) {
        guard !interfaces.contains(where: { $0.device == d }) else { return }
        let page = IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int
        interfaces.append(Interface(d, digitizer: page == kHIDPage_Digitizer, source: self))
        openPending()
    }

    private func detach(_ d: IOHIDDevice) {
        interfaces.filter { $0.device == d }.forEach(close)
        interfaces.removeAll { $0.device == d }
        refresh()
    }

    private func openPending() {
        var denied = false, problem: String?
        for i in interfaces where !i.open {
            var r = IOHIDDeviceOpen(i.device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            i.exclusive = r == kIOReturnSuccess
            if r == kIOReturnExclusiveAccess { r = IOHIDDeviceOpen(i.device, IOOptionBits(kIOHIDOptionsTypeNone)) }
            guard r == kIOReturnSuccess else {
                denied = denied || r == kIOReturnNotPermitted || r == kIOReturnNotPrivileged
                problem = String(format: "0x%08X", UInt32(bitPattern: r))
                continue
            }
            i.open = true
            IOHIDDeviceRegisterInputReportCallback(i.device, i.buffer, Interface.size, { ctx, _, _, _, id, bytes, n in
                guard let ctx, n > 0 else { return }
                let i = Unmanaged<Interface>.fromOpaque(ctx).takeUnretainedValue()
                var report = Array(UnsafeBufferPointer(start: bytes, count: n))
                if id != 0, report[0] != UInt8(truncatingIfNeeded: id) { report.insert(UInt8(truncatingIfNeeded: id), at: 0) }
                i.source.received(report, from: i)
            }, Unmanaged.passUnretained(i).toOpaque())
            IOHIDDeviceScheduleWithRunLoop(i.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            if i.isDigitizer { requestMultitouch(i.device) }
        }
        refresh(denied: denied, problem: problem)
        retry?.invalidate(); retry = nil
        if interfaces.contains(where: { !$0.open }) {
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.openPending() }
        }
    }

    /// Der Standardgruß eines Windows-Rechners an einen HID-Touchscreen: erst die Zahl der Finger lesen,
    /// dann Input Mode 2 (Multitouch) setzen. Der A140W05T quittiert das am Mac, sendet aber weiter nur einen
    /// Finger. Kommt der Mehrfingerbericht doch, schaltet `received` von selbst um.
    private func requestMultitouch(_ d: IOHIDDevice) {
        var buf = [UInt8](repeating: 0, count: 8), n: CFIndex = 2
        buf[0] = 0x0A
        _ = IOHIDDeviceGetReport(d, kIOHIDReportTypeFeature, 0x0A, &buf, &n)
        let mode: [UInt8] = [0x21, 0x02, 0x00]
        _ = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 0x21, mode, mode.count)
    }

    private func received(_ report: [UInt8], from i: Interface) {
        if i.isDigitizer { if !state.multitouch { state.multitouch = true } }
        else if state.multitouch { return }            // sonst käme jede Berührung doppelt an
        onReport?(report)
    }

    private func close(_ i: Interface) {
        guard i.open else { return }
        IOHIDDeviceUnscheduleFromRunLoop(i.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(i.device, IOOptionBits(kIOHIDOptionsTypeNone))
        i.open = false
    }

    private func refresh(denied: Bool = false, problem: String? = nil) {
        var s = State()
        let open = interfaces.filter(\.open)
        s.connected = !interfaces.isEmpty
        s.exclusive = !open.isEmpty && open.allSatisfy(\.exclusive)
        s.notPermitted = denied && open.isEmpty
        s.multitouch = state.multitouch && !open.isEmpty
        s.lastError = problem
        state = s
    }
}
