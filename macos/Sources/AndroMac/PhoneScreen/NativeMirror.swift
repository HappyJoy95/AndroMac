// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.


import AndroMacKit
import AppKit
import AVFoundation

/// One local request, a dedicated encrypted video connection and a single window.
@MainActor
final class NativeMirror: NSObject, NSWindowDelegate {
    let id = UUID().uuidString
    private let deviceID: String
    private let window: NSWindow
    private let video = ProjectionView()
    private let canControl: Bool
    private let navigation = NSStackView()
    private let status = NSTextField(wrappingLabelWithString: String(localized: "Confirm screen sharing in AndroMac on your phone."))
    private var stream: Session?
    private var reader: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var ended = false

    init(deviceID: String, title: String, canControl: Bool) {
        self.deviceID = deviceID
        self.canControl = canControl
        let h = min(700, (NSScreen.main?.visibleFrame.height ?? 900) * 0.8)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: max(310, h * 0.5), height: h),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 240, height: 200)
        window.isRestorable = false
        let root = window.contentView!
        let back = NSButton(title: String(localized: "Back"), target: self, action: #selector(goBack))
        let home = NSButton(title: String(localized: "Home"), target: self, action: #selector(goHome))
        navigation.addArrangedSubview(back)
        navigation.addArrangedSubview(home)
        navigation.isHidden = true
        status.alignment = .center
        status.textColor = .white
        for view in [video, status, navigation] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let bottom = video.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        bottom.isActive = true
        video.controlsBar = bottom
        NSLayoutConstraint.activate([
            video.topAnchor.constraint(equalTo: root.topAnchor),
            video.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            video.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            status.centerXAnchor.constraint(equalTo: video.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: video.centerYAnchor),
            status.widthAnchor.constraint(equalTo: video.widthAnchor, constant: -36),
            navigation.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            navigation.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
        ])
        video.command = { [weak self] op, revision, point in
            guard let self else { return }
            Task { [deviceID, id] in
                await Server.shared.send(["t": "screen_input", "id": id, "op": op, "rev": revision,
                                          "x": point.x, "y": point.y], to: deviceID)
            }
        }
        window.center()
    }

    @objc private func goBack() { video.navigate("back") }
    @objc private func goHome() { video.navigate("home") }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(video)
        timer = Task { [weak self, deviceID, id] in
            guard await Server.shared.send(["t": "screen_request", "id": id], to: deviceID) else {
                return self?.explain("failed") ?? ()
            }
            try? await Task.sleep(for: .seconds(125))
            if !Task.isCancelled { self?.explain("expired") }
        }
    }

    func attach(_ session: Session) -> Bool {
        guard !ended, stream == nil else { return false }
        stream = session
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { self?.explain("failed") }
        }
        reader = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    let bytes = try await session.receiveFrame()
                    guard let self, !self.ended else { return }
                    guard let frame = ScreenFrame(bytes), self.video.present(frame) else { break }
                    if !self.status.isHidden {
                        self.timer?.cancel()
                        self.status.isHidden = true
                    }
                }
            } catch { /* Closing the socket also wakes the reader. */ }
            if !Task.isCancelled { self?.explain("failed") }
        }
        return true
    }

    func allowControl(_ allowed: Bool) {
        guard !ended else { return }
        let active = allowed && canControl
        video.control = active
        video.controlsBar?.constant = active ? -38 : 0
        video.toolTip = active ? String(localized: "Click to tap, right-click to hold, drag or scroll to swipe.") : nil
        navigation.isHidden = !active
        window.subtitle = active ? String(localized: "Control enabled") : String(localized: "View only")
    }

    func explain(_ state: String) {
        guard !ended else { return }
        finish(notify: state == "failed" || state == "expired")
        switch state {
        case "declined": status.stringValue = String(localized: "The phone declined screen sharing.")
        case "expired": status.stringValue = String(localized: "Screen sharing request expired. Try again.")
        default: status.stringValue = String(localized: "Screen sharing stopped. Check the phone and try again.")
        }
        status.isHidden = false
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if let self, !Task.isCancelled { ScreenMirror.shared.stop(self.deviceID) }
        }
    }

    private func finish(notify: Bool) {
        timer?.cancel()
        guard !ended else { return }
        allowControl(false)
        ended = true
        video.clear()
        reader?.cancel()
        Task { [stream, deviceID, id] in
            if notify { await Server.shared.send(["t": "screen_stop", "id": id], to: deviceID) }
            await stream?.close()
        }
    }

    func shutdown(notify: Bool) {
        finish(notify: notify)
        if window.delegate != nil {
            window.delegate = nil
            window.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        window.delegate = nil
        ScreenMirror.shared.stop(deviceID)
    }

    func windowDidResignKey(_ notification: Notification) { video.endDrag() }
}
