// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

#if !APPSTORE
import AndroMacKit
import AppKit
import Combine
import IOKit.hidsystem

/// Listen only for system buttons, and only while a connected phone is playing.
@MainActor
final class VolumeKeyControl: ObservableObject {
    static let shared = VolumeKeyControl()
    @Published var enabled = Store.shared.smartVolumeKeys {
        didSet { Store.shared.smartVolumeKeys = enabled }
    }
    @Published private(set) var unavailable = false

    private var watching: AnyCancellable?
    private var target: String?
    private var keys = PhoneVolumeKeys()
    private var tap: CFMachPort?

    func start() {
        guard !DemoMode.isOn else { return }
        let state = AppState.shared
        // Independent of Now Playing: a paused track stays there for a minute, but releases the keys immediately.
        watching = state.$devices.merge(with: state.mediaChanged)
            .combineLatest($enabled, MacControl.shared.$trusted)
            .map { devices, enabled, trusted -> String? in
                guard enabled, trusted else { return nil }
                return devices.first { $0.controls.media?.playing == true }?.id
            }
            .removeDuplicates()
            .sink { id in MainActor.assumeIsolated { VolumeKeyControl.shared.route(to: id) } }
    }

    private func route(to id: String?) {
        target = id
        keys = PhoneVolumeKeys()
        if unavailable { unavailable = false }
        guard id != nil else {
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            return
        }
        guard tap == nil else { return }
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                     eventsOfInterest: CGEventMask(NSEvent.EventTypeMask.systemDefined.rawValue),
                                     callback: { _, type, event, _ in
            let handled = MainActor.assumeIsolated { VolumeKeyControl.shared.consume(type, event) }
            return handled ? nil : .passUnretained(event)
        }, userInfo: nil)
        guard let port else { unavailable = true; return }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout, let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return false
        }
        guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
              let button = NSEvent(cgEvent: event), button.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS,
              let target, let system = AppState.shared.devices.first(where: { $0.id == target })?.controls.system else {
            return false
        }
        switch keys.handle(button.data1, control: button.modifierFlags.contains(.control),
                           volume: system.volume, maximum: system.volumeMax, at: button.timestamp) {
        case .pass: return false
        case .consume: return true
        case .set(let level):
            PhoneControls.send("volume", level: level, to: target)
            return true
        }
    }
}
#endif
