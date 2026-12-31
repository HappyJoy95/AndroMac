// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import IOKit.hidsystem

/// Volume keys for one playing phone. Only the three sound keys can be consumed.
public struct PhoneVolumeKeys {
    public enum Action: Equatable { case pass, consume, set(Int), limit(Int) }

    private var pending: (level: Int, time: Double)?
    private var beforeMute: Int?

    public init() {}

    /// The high word identifies the button. The low word contains the key state and repeat bit.
    public mutating func handle(_ data: Int, control: Bool, volume: Int, maximum: Int, at time: Double) -> Action {
        guard !control, maximum > 0 else { return .pass }
        let key = Int32(data >> 16)
        guard key == NX_KEYTYPE_SOUND_UP || key == NX_KEYTYPE_SOUND_DOWN || key == NX_KEYTYPE_MUTE else { return .pass }
        let phase = Int32((data >> 8) & 0xff)
        if phase == NX_KEYUP { return .consume }
        guard phase == NX_KEYDOWN else { return .pass }

        // Repeats can overtake the phone's reports. After a pause use its actual volume again.
        let level = if let pending, time - pending.time < 0.5 { min(pending.level, maximum) } else { volume }
        let next: Int
        if key == NX_KEYTYPE_MUTE {
            guard data & 1 == 0 else { return .consume }
            if level > 0 {
                beforeMute = level
                next = 0
            } else {
                next = min(beforeMute ?? max(1, maximum / 3), maximum)
            }
        } else {
            // A press moves about a tenth of the phone's scale. A held key then repeats by one native level.
            let step = data & 1 == 0 ? max(1, (maximum + 5) / 10) : 1
            next = key == NX_KEYTYPE_SOUND_UP ? min(level + step, maximum) : max(level - step, 0)
        }
        guard next != level else { return .limit(level) }
        pending = (next, time)
        return .set(next)
    }
}
