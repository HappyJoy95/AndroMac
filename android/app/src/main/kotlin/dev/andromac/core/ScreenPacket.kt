// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac.core

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream

/** One H.264 access unit per encrypted frame, with four-byte NAL lengths. */
object ScreenPacket {
    fun allows(active: String, revision: Int, controlling: Boolean, id: String, frame: Int) =
        controlling && id == active && frame == revision

    fun encode(revision: Int, width: Int, height: Int, config: List<ByteArray>, picture: ByteArray): ByteArray {
        val bytes = ByteArrayOutputStream(picture.size + 256)
        val out = DataOutputStream(bytes)
        out.writeInt(revision)
        out.writeInt(width)
        out.writeInt(height)
        // Android encoders normally supply Annex B, with either 3- or 4-byte prefixes.
        for (data in config + listOf(picture)) {
            var start = 0
            var zeros = 0
            for (i in data.indices) {
                if (data[i] == 0.toByte()) {
                    zeros++
                    continue
                }
                if (data[i] == 1.toByte() && zeros >= 2) {
                    if (start != 0 && i - zeros > start) {
                        out.writeInt(i - zeros - start)
                        out.write(data, start, i - zeros - start)
                    }
                    start = i + 1
                } else if (start == 0) break
                zeros = 0
            }
            if (start == 0 && data.firstOrNull() == 0.toByte()) {
                out.write(data) // Already length-prefixed.
            } else if (start < data.size) {
                out.writeInt(data.size - start)
                out.write(data, start, data.size - start)
            }
        }
        return bytes.toByteArray()
    }
}
