// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac

import dev.andromac.core.ScreenPacket
import kotlin.test.*

class ScreenPacketTest {
    @Test fun annexBMatchesMacFixture() {
        val frame = ScreenPacket.encode(1,720,1280,listOf(byteArrayOf(0,0,0,1,103,1),byteArrayOf(0,0,1,104,2)),byteArrayOf(0,0,1,101,3))
        assertContentEquals(byteArrayOf(0,0,0,1, 0,0,2,-48, 0,0,5,0, 0,0,0,2,103,1, 0,0,0,2,104,2, 0,0,0,2,101,3), frame)
    }

    @Test fun multiSliceAndLengthPrefixed() {
        val expected = byteArrayOf(0,0,0,2,65,5,0,0,0,2,65,6)
        for (data in listOf(byteArrayOf(0,0,0,1,65,5,0,0,1,65,6),expected))
            assertContentEquals(expected, ScreenPacket.encode(2,1280,720,emptyList(),data).copyOfRange(12,24))
    }

    @Test fun onlyControlAnApprovedCurrentScreen() {
        val id = "sample"
        assertTrue(ScreenPacket.allows(id,1,true,id,1))
        assertFalse(ScreenPacket.allows(id,1,false,id,1))
        assertFalse(ScreenPacket.allows(id,2,true,id,1))
        assertFalse(ScreenPacket.allows(id,1,true,"other",1))
    }
}
