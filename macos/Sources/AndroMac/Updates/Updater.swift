// SPDX-FileCopyrightText: 2026 Anıl Metin and AndroMac contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AndroMacKit
import AppKit
import Combine
import CryptoKit
import Foundation
import Security

/// Downloads a release and puts it in place of the running app.
///
/// Verify the publisher's signature on the checksum manifest before expanding a GitHub archive.
/// macOS identity, version and bundle checks still apply before the application can be replaced.
@MainActor
final class Updater: ObservableObject {

    static let shared = Updater()

    enum Phase: Equatable {
        case idle
        /// Whole percent of the DMG received; 0 until the size is known.
        case downloading(Int)
        case verifying
        case installing
        case failed(String)

        var busy: Bool {
            switch self {
            case .idle, .failed: return false
            case .downloading, .verifying, .installing: return true
            }
        }

        var failed: Bool { if case .failed = self { true } else { false } }

        /// What is happening or why it stopped, in one line; nil while there is nothing to say.
        var line: String? {
            switch self {
            case .idle: nil
            case .downloading(let percent): String(localized: "Downloading… \(percent)%")
            case .verifying: String(localized: "Checking the download…")
            case .installing: String(localized: "Installing and restarting…")
            case .failed(let reason): reason
            }
        }
    }

    /// ANDROMAC_DEMO_UPDATE=3 is a download half way, for the screenshots.
    @Published private(set) var phase: Phase =
        DemoMode.isOn && ProcessInfo.processInfo.environment["ANDROMAC_DEMO_UPDATE"] == "3" ? .downloading(43) : .idle

    /// A downloaded, verified app waiting for its swap, and the release it came from.
    @Published private var prepared: (label: String, app: URL, staging: URL)?

    /// The release a verified download is waiting for its swap, so Settings can offer Install now.
    var readyLabel: String? { prepared?.label }
    /// The release the automatic install is waiting to put in place while the Mac is busy.
    private var waiting: Release?
    /// While `waiting`: the events that end a busy spell, so the install does not have to wait
    /// for the next panel open. No timer.
    private var watchers: [AnyCancellable] = []

    private init() {
        // A prepared copy nobody installed is not left in the temporary directory.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if let staging = Updater.shared.prepared?.staging { try? FileManager.default.removeItem(at: staging) }
            }
        }
    }

    static func canInstall(_ release: Release) -> Bool { release.canInstallArchive }

    // MARK: install

    /// A release the user asked to install while an automatic download was still running: it
    /// goes in as soon as that download is ready, without waiting for the Mac to be idle.
    private var requested: Release?

    /// Later was pressed after Install now: the download is kept, the restart is not made.
    private var postponed = false

    func postpone() {
        requested = nil
        postponed = true
    }

    /// Install `release` now, then relaunch: the button the user pressed. Returns when the app is
    /// about to quit or when something went wrong (the reason is in `phase`).
    func install(_ release: Release) async {
        guard !DemoMode.isOn else { return }
        postponed = false
        if phase.busy {
            if phase != .installing { requested = release }
            return
        }
        requested = nil
        waiting = nil
        watchers = []
        guard !refusesLocation(release), await prepare(release), !postponed else { return }
        swapAndQuit(release)
    }

    /// Whether the automatic install is going to put `release` in place, so no window has to ask:
    /// it is on, the release is installable from here, and the last attempt at it did not fail.
    static func installsItself(_ release: Release) -> Bool {
        Store.shared.updateAutoInstall && canInstall(release) && !triedBefore(release)
            && locationProblem == nil
    }

    /// The automatic install: download and verify now, in the background, and swap once nothing
    /// is running that a restart would cut short (`isIdle`).
    ///
    /// Called while another download runs (the Beta switch moved mid-download), the newest call
    /// wins: that download looks at `waiting` when it ends and starts this one.
    func installWhenIdle(_ release: Release) {
        guard !DemoMode.isOn, Self.installsItself(release) else { return }
        waiting = release
        if phase.busy { return }
        if prepared?.label == release.label {
            installIfWaiting()
            return
        }
        Task {
            let ready = await prepare(release)
            let asked = requested
            requested = nil
            if let asked {
                // The user pressed Install now meanwhile: that wins over waiting for idle.
                waiting = nil
                watchers = []
                if asked.label == release.label { if ready { swapAndQuit(release) } }
                else { await install(asked) }
                return
            }
            // Cancelled meanwhile, or another release asked for while this one downloaded.
            guard let next = waiting else { return }
            if next.label != release.label { return installWhenIdle(next) }
            guard ready else { waiting = nil; return }
            installIfWaiting()
        }
    }

    /// The waiting install, if the Mac is idle now; otherwise it watches for that moment.
    /// Called once the download is ready and whenever a busy spell or an open window ends.
    func installIfWaiting() {
        guard let release = waiting, !phase.busy else { return }
        // What the user chose since the download started wins: automatic install off, this
        // release skipped, or the stable channel picked again under a prepared beta.
        guard Store.shared.updateAutoInstall, release.label != Store.shared.updateSkipped,
              !release.prerelease || Store.shared.updateBeta else { return cancelWaiting() }
        guard prepared?.label == release.label else { return }
        guard Self.isIdle else { watchBusyState(); return }
        waiting = nil
        watchers = []
        swapAndQuit(release)
    }

    /// Drops the waiting automatic install and the copy it prepared. Called when automatic
    /// install is turned off, the channel changes, or the release is skipped. A download still
    /// running finds nothing waiting when it ends and installs nothing.
    func cancelWaiting() {
        waiting = nil
        watchers = []
        guard !phase.busy, let prepared else { return }
        try? FileManager.default.removeItem(at: prepared.staging)
        self.prepared = nil
    }

    /// Nothing a restart would cut short: no call, no file transfer, no screen mirroring, no pairing prompt,
    /// and no AndroMac window in front of the user, the menu bar panel included. Only the status
    /// item's own window, which is on screen for as long as the icon is in the menu bar, does not
    /// count.
    private static var isIdle: Bool {
        !NSApp.windows.contains { $0.isVisible && !String(describing: type(of: $0)).contains("StatusBarWindow") }
            // One that waits for an absent phone is kept over a restart.
            && FileTransfer.shared.progress?.waiting != false
            && !ScreenMirror.shared.inUse
            && AppState.shared.pairing == nil
            && !BluetoothCalls.shared.active && !BluetoothCalls.shared.incoming
    }

    private func watchBusyState() {
        guard watchers.isEmpty else { return }
        // `@Published` emits before the value is stored; one runloop turn later it is.
        let retry: (Any) -> Void = { _ in MainActor.assumeIsolated { Updater.shared.installIfWaiting() } }
        watchers = [
            FileTransfer.shared.$progress.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            ScreenMirror.shared.$phases.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            ScreenMirror.shared.$open.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            AppState.shared.$pairing.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            BluetoothCalls.shared.$active.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            BluetoothCalls.shared.$incoming.dropFirst().receive(on: RunLoop.main).sink(receiveValue: retry),
            NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)
                .receive(on: RunLoop.main).sink(receiveValue: retry),
            // The menu bar panel is ordered out rather than closed; the app losing focus is what
            // its closing looks like from here.
            NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
                .receive(on: RunLoop.main).sink(receiveValue: retry),
        ]
    }

    /// Download, verify, unpack and validate; `prepared` holds the result. False on failure, the
    /// reason in `phase`.
    private func prepare(_ release: Release) async -> Bool {
        if prepared?.label == release.label { return true }
        if let old = prepared { try? FileManager.default.removeItem(at: old.staging); prepared = nil }
        guard let image = release.macImage, let sums = release.checksums, let signature = release.manifestSignature,
              release.build != nil else {
            phase = .failed(String(localized: "This release has no macOS build to install."))
            return false
        }
        var staging: URL?
        // Whatever happens the temporary copies go, except on the path that keeps them for the
        // installer script, which clears them itself once the new app is in place.
        defer { if let staging { try? FileManager.default.removeItem(at: staging) } }
        do {
            phase = .downloading(0)
            let archive = try await download(image)
            staging = archive.deletingLastPathComponent()

            phase = .verifying
            let expected = try await checksum(named: image.name, from: sums, signature: signature)
            let app = try await Self.verifyAndUnpack(archive, sha256: expected, release: release)
            prepared = (release.label, app, staging!)
            staging = nil
            phase = .idle
            return true
        } catch {
            phase = .failed((error as? UpdateError)?.text ?? error.localizedDescription)
            return false
        }
    }

    /// The disk and process half of `prepare`, off the main actor: hashing the archive
    /// and `ditto` take seconds, and the menu bar would hang for all of them.
    @concurrent
    private nonisolated static func verifyAndUnpack(_ archive: URL, sha256 expected: String,
                                                    release: Release) async throws -> URL {
        guard try sha256(of: archive) == expected else {
            throw UpdateError.message(String(localized: "The downloaded file is not the same as the published one."))
        }
        return try validate(try unpack(archive), expecting: release)
    }

    // MARK: where it runs

    /// Why this copy cannot replace itself where it is, or nil when it can. A copy run from the
    /// disk image, from another volume, from a translocated path, or from a folder the user
    /// cannot write to would fail in the installer script after the app has already quit.
    nonisolated static var locationProblem: String? {
        let bundle = Bundle.main.bundleURL
        let path = bundle.path
        guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
                || !FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
        else { return nil }
        return String(localized: "AndroMac can’t update itself in this folder. Move it to Applications and try again.")
    }

    /// True, with the reason in `phase` and the update window back up, when this copy cannot
    /// replace itself where it is.
    private func refusesLocation(_ release: Release) -> Bool {
        guard let problem = Self.locationProblem else { return false }
        phase = .failed(problem)
        UpdateWindow.show(release)
        return true
    }

    // MARK: install loop guard

    /// This build, as `announceIfUpdated` names it.
    private static func attempt(_ label: String) -> String { label + "\n" + UpdateCheck.runningBuild }

    /// The last install quit for this release, and this is still the build that quit: it did
    /// not take (the swap failed). Trying it again at every
    /// launch would be a restart loop, so the window asks instead.
    static func triedBefore(_ release: Release) -> Bool {
        Store.shared.updateAttempt == attempt(release.label)
    }

    private func swapAndQuit(_ release: Release) {
        guard let prepared, prepared.label == release.label, !refusesLocation(release) else { return }
        phase = .installing
        do {
            // It may have waited here since it was checked.
            try Self.checkSignature(of: prepared.app)
            try Self.swap(into: Bundle.main.bundleURL, from: prepared.app, staging: prepared.staging)
            self.prepared = nil                 // the installer script owns these files now
            Store.shared.updateAttempt = Self.attempt(release.label)
            Store.shared.updateNews = release
            NSApp.terminate(nil)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: steps

    private enum UpdateError: Error {
        case message(String)
        var text: String { if case .message(let t) = self { return t }; return "" }
    }

    /// The asset, into a fresh temporary directory of our own.
    ///
    /// `download(from:)` streams to disk rather than holding the archive in memory, and it is the
    /// one API here that does not iterate byte by byte — a 20 MB zip through `URLSession.bytes`
    /// means twenty million awaits, which is slower than the download itself.
    private func download(_ asset: Release.Asset) async throws -> URL {
        let progress = DownloadProgress { percent in
            Task { @MainActor in
                // A late report must not pull the phase back from verifying.
                if case .downloading = Updater.shared.phase { Updater.shared.phase = .downloading(percent) }
            }
        }
        let (temporary, response) = try await URLSession.shared.download(from: asset.url, delegate: progress)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: temporary)
            throw UpdateError.message(String(localized: "The download could not be started."))
        }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard Int64(size) <= Self.maxDownload else {
            try? FileManager.default.removeItem(at: temporary)
            throw UpdateError.message(String(localized: "The download is larger than expected."))
        }
        let directory = try Self.scratchDirectory()
        let file = directory.appendingPathComponent(asset.name)
        do {
            try FileManager.default.moveItem(at: temporary, to: file)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        return file
    }

    /// The hash for `name` in the release's `SHA256SUMS.txt` (`Release.checksum`).
    private func checksum(named name: String, from asset: Release.Asset, signature: Release.Asset) async throws -> String {
        let (data, response) = try await URLSession.shared.data(from: asset.url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 64 * 1024,
              let text = String(data: data, encoding: .utf8) else {
            throw UpdateError.message(String(localized: "This update could not be checked, so it was not installed. Try again later."))
        }
        let (proof, proofResponse) = try await URLSession.shared.data(from: signature.url)
        guard (proofResponse as? HTTPURLResponse)?.statusCode == 200, Release.validManifest(data, signature: proof),
              let hash = Release.checksum(for: name, in: text) else {
            throw UpdateError.message(String(localized: "This update could not be checked, so it was not installed. Try again later."))
        }
        return hash
    }

    private nonisolated static func unpack(_ archive: URL) throws -> URL {
        let destination = archive.deletingLastPathComponent().appendingPathComponent("unpacked")
        guard run("/usr/bin/ditto", ["-x", "-k", archive.path, destination.path]) else {
            throw UpdateError.message(String(localized: "This update could not be checked, so it was not installed. Try again later."))
        }
        return destination
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }

    /// The unpacked directory must contain exactly the app we expect, and nothing is installed
    /// until it does: identifier, name, version and build are all checked against the release,
    /// and the signature against this copy's own (`checkSignature`).
    private nonisolated static func validate(_ directory: URL, expecting release: Release) throws -> URL {
        let app = directory.appendingPathComponent("AndroMac.app")
        guard FileManager.default.fileExists(atPath: app.path),
              let bundle = Bundle(url: app),
              let expected = Bundle.main.bundleIdentifier,
              bundle.bundleIdentifier == expected else {
            throw UpdateError.message(String(localized: "The download does not contain AndroMac."))
        }
        let short = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? ""
        guard release.matches(shortVersion: short, bundleVersion: build) else {
            throw UpdateError.message(String(localized: "The download is not the version the release announced."))
        }
        try checkSignature(of: app)
        return app
    }

    /// Even local builds require a valid nested code signature. A signed distribution additionally
    /// requires the installed app's own designated requirement.
    private nonisolated static func checkSignature(of app: URL) throws {
        var code: SecStaticCode?
        // Nested too: without it an altered adb, scrcpy or share extension inside passed.
        let flags = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, ownRequirement) == errSecSuccess
        else {
            throw UpdateError.message(String(localized: "The download is not signed like this copy of AndroMac."))
        }
    }

    /// `checkSignature` for the scripts that finish an update once this process is gone; empty without `ownRequirement`.
    private nonisolated static let signer: String = {
        var text: CFString?
        guard let ownRequirement, SecRequirementCopyString(ownRequirement, [], &text) == errSecSuccess, let own = text as String? else { return "" }
        return "=" + own
    }()

    /// This copy's designated requirement, or nil when it is unsigned or signed ad hoc: an ad-hoc
    /// requirement is its own cdhash, which no other build can meet. Read, and logged, once.
    private nonisolated(unsafe) static let ownRequirement: SecRequirement? = {
        var me: SecCode?
        var mine: SecStaticCode?
        var info: CFDictionary?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? NSNumber,
              flags.uint32Value & SecCodeSignatureFlags.adhoc.rawValue == 0,
              SecCodeCopyDesignatedRequirement(mine, [], &requirement) == errSecSuccess, let requirement
        else {
            Journal.note("this copy is unsigned or signed ad hoc; updates require the publisher signature and valid nested code")
            return nil
        }
        var text: CFString?
        if SecRequirementCopyString(requirement, [], &text) == errSecSuccess,
           (text as String?)?.hasPrefix("cdhash") == true {
            Journal.note("this copy's requirement is a cdhash; updates require the publisher signature and valid nested code")
            return nil
        }
        return requirement
    }()

    /// Replace `current` with `new` once this process is gone, then start it again.
    ///
    /// The old bundle is moved aside rather than deleted, and only removed after the new one is in
    /// place — if the copy fails, the script puts the old app back and starts that instead, so a
    /// failed update cannot leave the user without an app.
    ///
    /// The copy goes next to the app under a name that is not a bundle, and a rename puts it in
    /// place: a half-copied bundle at the app's own path was registered as an app without an
    /// icon, and Notification Center kept showing that blank icon after the update. Its signature is
    /// checked there once more, because `ditto` exits 0 on a full disk with files missing.
    private nonisolated static func swap(into current: URL, from new: URL, staging: URL) throws {
        // Every path is passed as an argument and quoted; the script interpolates nothing.
        let script = """
        #!/bin/sh
        current="$1"
        new="$2"
        backup="$3"
        staging="$4"
        pid="$5"
        scratch="$6"
        signer="$7"
        incoming="$current.incoming"
        while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
        /bin/rm -r -f "$incoming"
        if ditto "$new" "$incoming" && codesign --verify --deep --strict ${signer:+-R "$signer"} "$incoming" && mv "$current" "$backup"; then
            if mv "$incoming" "$current"; then
                /bin/rm -r -f "$backup"
            else
                mv "$backup" "$current"
            fi
        fi
        /bin/rm -r -f "$incoming" "$staging"
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$current"
        open "$current"
        /bin/rm -r -f "$scratch"
        """
        // The script sits in its own directory, not in the one it clears.
        let directory = try scratchDirectory()
        let file = directory.appendingPathComponent("install.sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)

        let backup = directory.appendingPathComponent("AndroMac.app.previous")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = [
            file.path, current.path, new.path, backup.path,
            staging.path,
            String(ProcessInfo.processInfo.processIdentifier),
            directory.path, signer,
        ]
        try task.run()
    }

    private nonisolated static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().lowercaseHex
    }

    private nonisolated static func scratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AndroMacUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 500 MB: two orders of magnitude above the real archive, and still a bound.
    private nonisolated static let maxDownload: Int64 = 500 * 1024 * 1024
}

/// The download's whole percent, once per change. The task's own `Progress` follows the
/// Content-Length of the final response, redirects included; the async `download` calls no
/// per-chunk delegate method, so this watches that instead.
private final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let report: @Sendable (Int) -> Void
    // Set once in didCreateTask; the observation fires on the session's serial delegate queue.
    private var observation: NSKeyValueObservation?
    private var last = -1

    init(_ report: @escaping @Sendable (Int) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let percent = min(100, max(0, Int(progress.fractionCompleted * 100)))
            guard let self, percent != last else { return }
            last = percent
            report(percent)
        }
    }
}
