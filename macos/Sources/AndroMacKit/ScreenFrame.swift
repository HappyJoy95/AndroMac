// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import CoreGraphics
import Foundation

/// A single authenticated access unit. Geometry changes are applied with the next IDR.
public struct ScreenFrame: Sendable {
    public let revision: Int
    public let size: CGSize
    public let sps: Data?
    public let pps: Data?
    public let sample: Data

    public init?(_ data: Data) {
        func word(_ i: Int) -> Int {
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self).bigEndian })
        }
        guard data.count > 16 else { return nil }
        revision = word(0)
        let w = word(4), h = word(8)
        guard revision > 0, (1...4096).contains(w), (1...4096).contains(h) else { return nil }
        size = CGSize(width: w, height: h)
        var i = 12, picture = false, seq: Data?, pic: Data?, payload = Data()
        while i < data.count {
            guard i + 4 < data.count else { return nil }
            let count = word(i)
            guard count > 0, count <= data.count - i - 4 else { return nil }
            let a = data.startIndex + i, b = a + 4 + count
            let type = data[a + 4] & 31
            switch type {
            case 7: seq = data.subdata(in: a + 4 ..< b)
            case 8: pic = data.subdata(in: a + 4 ..< b)
            default:
                if type == 1 || type == 5 { picture = true }
                payload.append(data[a..<b])
            }
            i += 4 + count
        }
        guard picture, (seq == nil) == (pic == nil) else { return nil }
        sps = seq
        pps = pic
        sample = payload
    }

    /// Flipped view coordinates to a unit position in the aspect-fit video.
    public static func position(_ p: CGPoint, window: CGSize, video: CGSize) -> CGPoint? {
        let s = min(window.width / video.width, window.height / video.height)
        let w = video.width * s, h = video.height * s
        let x = (p.x - (window.width - w) / 2) / w
        let y = (p.y - (window.height - h) / 2) / h
        guard (0..<1).contains(x), (0..<1).contains(y) else { return nil }
        return CGPoint(x:x,y:y)
    }
}
