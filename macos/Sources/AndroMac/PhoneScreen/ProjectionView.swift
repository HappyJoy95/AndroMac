// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.


import AndroMacKit
import AVFoundation
import AppKit

/// The visible image and the pointer use the same aspect-fit rectangle, with an upper-left origin.
@MainActor
final class ProjectionView: NSView {
    private let video = AVSampleBufferDisplayLayer()
    private var format: CMVideoFormatDescription?
    private var size = CGSize.zero
    private var revision = 0
    private var start: CGPoint?
    private var dragging = false
    private var lastScroll = -1.0
    var command: ((String, Int, CGPoint) -> Void)?
    var controlsBar: NSLayoutConstraint?
    var control = false {
        didSet { if !control { start = nil; dragging = false } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        video.videoGravity = .resizeAspect
        layer?.addSublayer(video)
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.frame = bounds
        CATransaction.commit()
    }

    func clear() {
        video.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        format = nil
        start = nil
        dragging = false
    }

    func present(_ frame: ScreenFrame) -> Bool {
        if frame.revision < revision { return true }
        if frame.revision != revision {
            let rotate = revision != 0 && (size.width > size.height) != (frame.size.width > frame.size.height)
            clear()
            revision = frame.revision
            size = frame.size
            if let window, !window.styleMask.contains(.fullScreen), rotate || size.width > size.height {
                let long = max(bounds.width, bounds.height)
                let scale = long / max(size.width, size.height)
                window.setContentSize(NSSize(width: max(240, size.width * scale),
                                             height: max(200, size.height * scale + (control ? 38 : 0))))
            }
        }
        if let sps = frame.sps, let pps = frame.pps {
            var desc: CMFormatDescription?
            let status = sps.withUnsafeBytes { s in
                pps.withUnsafeBytes { p in
                    CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: nil, parameterSetCount: 2,
                        parameterSetPointers: [s.bindMemory(to: UInt8.self).baseAddress!, p.bindMemory(to: UInt8.self).baseAddress!],
                        parameterSetSizes: [s.count, p.count], nalUnitHeaderLength: 4, formatDescriptionOut: &desc)
                }
            }
            guard status == noErr, let desc else { return false }
            let dimensions = CMVideoFormatDescriptionGetDimensions(desc)
            guard Int(dimensions.width) == Int(size.width), Int(dimensions.height) == Int(size.height) else { return false }
            format = desc
        }
        guard let format, frame.size == size else { return false }
        var length = frame.sample.count
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
                  customBlockSource: nil, offsetToData: 0, dataLength: length, flags: 0, blockBufferOut: &block) == noErr,
              let block, frame.sample.withUnsafeBytes({
                  CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
              }) == noErr else { return false }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                  sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &length,
                  sampleBufferOut: &sample) == noErr, let sample else { return false }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        let renderer = video.sampleBufferRenderer
        if renderer.status == .failed { return false }
        renderer.enqueue(sample)
        return true
    }

    private func point(_ event: NSEvent) -> CGPoint? {
        guard control, format != nil else { return nil }
        return ScreenFrame.position(convert(event.locationInWindow, from: nil), window: bounds.size, video: size)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        start = point(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let next = point(event) else { return }
        if !dragging {
            dragging = true
            command?("down", revision, start)
        }
        command?("move", revision, next)
        self.start = next
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            if let end = point(event) { start = end }
            endDrag()
        } else if start != nil {
            if let end = point(event) { command?("tap", revision, end) }
            start = nil
        }
    }

    func endDrag() {
        if dragging, let start { command?("up", revision, start) }
        start = nil
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) {
        if let p = point(event) { command?("long", revision, p) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard let p = point(event), event.scrollingDeltaY != 0, event.timestamp - lastScroll >= 0.12 else { return }
        lastScroll = event.timestamp
        command?(event.scrollingDeltaY < 0 ? "scrollDown" : "scrollUp", revision, p)
    }

    func navigate(_ op: String) {
        guard control, format != nil else { return }
        command?(op, revision, CGPoint(x: 0.5, y: 0.5))
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53, 51: navigate("back")
        case 115: navigate("home")
        default: super.keyDown(with: event)
        }
    }
}
