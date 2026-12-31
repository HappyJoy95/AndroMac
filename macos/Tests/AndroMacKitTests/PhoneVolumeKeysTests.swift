// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AndroMacKit
import Testing

struct PhoneVolumeKeysTests {
    // NX_SUBTYPE_AUX_CONTROL_BUTTONS packs the key in the high word and the press in the low word.
    private let up = 0x00000a00, down = 0x00010a00, mute = 0x00070a00

    @Test func controlAndOtherMediaKeysStayOnTheMac() {
        var keys = PhoneVolumeKeys()
        for key in [up, down, mute, up | 1, 0x00010b00] {
            #expect(keys.handle(key, control: true, volume: 5, maximum: 15, at: 1) == .pass)
        }
        for key in [0x00100a00, 0x00020a00, 0x00070c00] {
            #expect(keys.handle(key, control: false, volume: 5, maximum: 15, at: 1) == .pass)
        }
        #expect(keys.handle(up, control: false, volume: 0, maximum: 0, at: 1) == .pass)
    }

    @Test func holdAdvancesWhileThePhoneIsStillReplying() {
        var keys = PhoneVolumeKeys()
        #expect(keys.handle(up, control: false, volume: 7, maximum: 15, at: 1) == .set(9))
        #expect(keys.handle(up | 1, control: false, volume: 7, maximum: 15, at: 1.06) == .set(10))
        #expect(keys.handle(up | 1, control: false, volume: 8, maximum: 15, at: 1.12) == .set(11))
        #expect(keys.handle(0x00000b00, control: false, volume: 9, maximum: 15, at: 1.15) == .consume)
        #expect(keys.handle(down, control: false, volume: 9, maximum: 15, at: 1.2) == .set(9))
        #expect(keys.handle(down, control: false, volume: 4, maximum: 15, at: 3) == .set(2))
    }

    @Test func tapsUseThePhonesRangeAndRepeatsRemainFineGrained() {
        for (max, step) in [(7, 1), (15, 2), (30, 3), (100, 10)] {
            var keys = PhoneVolumeKeys()
            #expect(keys.handle(up, control: false, volume: 0, maximum: max, at: 1) == .set(step))
            #expect(keys.handle(up, control: false, volume: 0, maximum: max, at: 1.1) == .set(2 * step))
            #expect(keys.handle(down, control: false, volume: 0, maximum: max, at: 1.2) == .set(step))
            #expect(keys.handle(down | 1, control: false, volume: 0, maximum: max, at: 1.3) == .set(step - 1))
        }
    }

    @Test func endStopsDoNotChangeTheMacVolume() {
        var keys = PhoneVolumeKeys()
        #expect(keys.handle(up, control: false, volume: 29, maximum: 30, at: 0) == .set(30))
        #expect(keys.handle(up, control: false, volume: 30, maximum: 30, at: 1) == .limit(30))
        #expect(keys.handle(down, control: false, volume: 1, maximum: 30, at: 1.5) == .set(0))
        #expect(keys.handle(down, control: false, volume: 0, maximum: 30, at: 2) == .limit(0))
        #expect(keys.handle(down | 1, control: false, volume: 1, maximum: 30, at: 3) == .set(0))
    }

    @Test func muteOnlyTogglesOncePerPressAndRestoresTheLastLevel() {
        var keys = PhoneVolumeKeys()
        #expect(keys.handle(mute, control: false, volume: 11, maximum: 15, at: 1) == .set(0))
        #expect(keys.handle(mute | 1, control: false, volume: 0, maximum: 15, at: 1.2) == .consume)
        #expect(keys.handle(mute, control: false, volume: 0, maximum: 15, at: 4) == .set(11))
        #expect(keys.handle(mute, control: false, volume: 9, maximum: 15, at: 6) == .set(0))
        #expect(keys.handle(mute, control: false, volume: 0, maximum: 7, at: 8) == .set(7))
    }
}
