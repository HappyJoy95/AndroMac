// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

#if !APPSTORE
import AndroMacKit
import AppKit
import Combine
import IOKit.hidsystem
import SwiftUI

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
    private var indicator: NSPanel?
    private var feedback: Task<Void, Never>?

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
        feedback?.cancel()
        indicator?.orderOut(nil)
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
        case .pass:
            if button.modifierFlags.contains(.control) {
                feedback?.cancel()
                indicator?.orderOut(nil)
            }
            return false
        case .consume: return true
        case .set(let level):
            PhoneControls.send("volume", level: level, to: target)
            showVolume(level, maximum: system.volumeMax, phone: target)
        case .limit(let level):
            showVolume(level, maximum: system.volumeMax, phone: target)
        }
        return true
    }

    private func showVolume(_ level: Int, maximum: Int, phone: String) {
        // Keep UI work outside the system event callback. Repeated presses reuse the same panel.
        feedback?.cancel()
        feedback = Task { @MainActor in
            guard !Task.isCancelled, let screen = NSScreen.main else { return }
            let panel: NSPanel
            if let indicator {
                panel = indicator
            } else {
                panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 278, height: 66),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.level = .popUpMenu
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
                panel.ignoresMouseEvents = true
                panel.hidesOnDeactivate = false
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.animationBehavior = .none
                panel.isReleasedWhenClosed = false
                indicator = panel
            }
            let content = VolumeDisplay(level: level, maximum: maximum)
            let host: NSHostingView<VolumeDisplay>
            if let existing = panel.contentView as? NSHostingView<VolumeDisplay> {
                host = existing
                host.rootView = content
            } else {
                host = NSHostingView(rootView: content)
                host.sizingOptions = []
                panel.contentView = host
            }
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: (frame.midX - panel.frame.width / 2).rounded(), y: frame.minY + 48))
            if !panel.isVisible { panel.orderFrontRegardless() }
            // Once the press sequence has settled, reflect any limit applied by the phone.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            if let reported = AppState.shared.devices.first(where: { $0.id == phone })?.controls.system,
               reported.volumeMax > 0, reported.volume != level || reported.volumeMax != maximum {
                host.rootView = VolumeDisplay(level: reported.volume, maximum: reported.volumeMax)
            }
            try? await Task.sleep(for: .milliseconds(850))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }
}

private struct VolumeDisplay: View {
    let level: Int
    let maximum: Int

    var body: some View {
        let fraction = CGFloat(level) / CGFloat(maximum)
        let percent = Int((fraction * 100).rounded())
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "iphone")
                Text("Phone volume")
                Spacer()
                Image(systemName: level == 0 ? "speaker.slash.fill" :
                        fraction < 0.34 ? "speaker.wave.1.fill" : fraction < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
                Text("\(percent)%").monospacedDigit()
            }
            .font(.system(size: 14, weight: .medium))
            GeometryReader { track in
                Capsule().fill(.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: track.size.width * fraction)
                    }
            }
            .frame(height: 6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.11, opacity: 0.95), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
#endif
