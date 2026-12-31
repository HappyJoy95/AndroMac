// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import CoreGraphics
import Foundation
import Testing
@testable import AndroMacKit

struct ProjectionTests {
    let key = Data([0,0,0,1, 0,0,2,208, 0,0,5,0, 0,0,0,2,103,1, 0,0,0,2,104,2, 0,0,0,2,101,3])

    @Test func readsVideoNoticesAndRejectsBrokenLengths() throws {
        let frame = try #require(ScreenFrame(key))
        #expect(frame.revision == 1)
        #expect(frame.size == CGSize(width:720, height:1280))
        #expect(frame.sps == Data([103,1]))
        #expect(frame.pps == Data([104,2]))
        #expect(frame.sample == Data([0,0,0,2,101,3]))
        for n in 0..<key.count { #expect(ScreenFrame(key.prefix(n)) == nil) }
        var bad = key
        bad[12] = 255
        #expect(ScreenFrame(bad) == nil)
        bad = key
        bad[7] = 0
        bad[6] = 0
        #expect(ScreenFrame(bad) == nil)
    }

    @Test func mapsOnlyPictureAndNotLetterbox() {
        let frame = CGSize(width:720,height:1280)
        let window = CGSize(width:1000,height:640)
        #expect(ScreenFrame.position(CGPoint(x:500,y:320), window:window, video:frame) == CGPoint(x:0.5,y:0.5))
        #expect(ScreenFrame.position(CGPoint(x:320,y:0), window:window, video:frame) == .zero)
        #expect(ScreenFrame.position(CGPoint(x:100,y:0), window:window, video:frame) == nil)
        #expect(ScreenFrame.position(CGPoint(x:680,y:320), window:window, video:frame) == nil)
        #expect(ScreenFrame.position(CGPoint(x:80,y:20), window:CGSize(width:640,height:640), video:CGSize(width:1280,height:720)) == nil)
    }
}
