// SPDX-FileCopyrightText: 2026 Anıl Metin and AndroMac contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac

import dev.andromac.core.TouchPad
import dev.andromac.core.inParts
import dev.andromac.core.typed
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TouchPadTest {
    private val log = mutableListOf<String>()
    private var movedX = 0f
    private val pad = TouchPad(object : TouchPad.Out {
        override fun move(dx: Float, dy: Float) { movedX += dx; log += "move" }
        override fun scroll(dx: Float, dy: Float) { log += "scroll" }
        override fun click(right: Boolean) { log += if (right) "right" else "click" }
        override fun hold(down: Boolean) { log += if (down) "hold" else "release" }
    })

    @Test fun aTapClicksAndTwoFingersRightClick() {
        pad.down(0); pad.up(100)
        pad.down(1000); pad.moved(2, 1f, 0f); pad.up(1100)
        assertEquals(listOf("click", "right"), log)
    }

    @Test fun aSlowTouchOrAMoveIsNoClick() {
        pad.down(0); pad.up(600)
        pad.down(1000); pad.moved(1, 20f, 0f); pad.up(1100)
        assertEquals(listOf("move"), log)
    }

    @Test fun tapThenDragHoldsTheButtonAndAlwaysLetsGo() {
        pad.down(0); pad.up(80)
        pad.down(200); pad.moved(1, 20f, 0f); pad.moved(1, 5f, 0f); pad.up(900)
        assertEquals(listOf("click", "hold", "move", "move", "release"), log)
        log.clear()
        pad.down(2000); pad.up(2080); pad.down(2200); pad.moved(1, 20f, 0f); pad.release()
        assertEquals("release", log.last())
    }

    @Test fun theLastFingerOfAScrollDoesNotMoveThePointer() {
        pad.down(0); pad.moved(2, 0f, 20f); pad.moved(1, 0f, 20f); pad.up(300)
        assertEquals(listOf("scroll"), log)
    }

    @Test fun threeFingersDragDirectlyWithoutClickingFirst() {
        pad.down(0)
        pad.moved(2, 0f, 0f); pad.moved(3, 0f, 0f)
        pad.moved(3, 2f, 0f); pad.moved(3, 2f, 0f); pad.moved(3, 1f, 0f)
        pad.up(170)
        assertEquals(listOf("hold", "move", "move", "release"), log)
    }

    @Test fun aThreeFingerTapOrTremorDoesNotRightClickOrDrag() {
        pad.down(0); pad.moved(3, 0f, 0f); pad.moved(2, 0f, 0f); pad.up(120)
        pad.down(500)
        repeat(6) { pad.moved(3, 1f, 0f); pad.moved(3, -1f, 0f) }
        pad.up(1100)
        assertEquals(emptyList(), log)
    }

    @Test fun aSlowDragKeepsTheDistanceTravelledBeforeItStarts() {
        pad.down(0)
        repeat(4) { pad.moved(3, 1f, 0f) }
        pad.up(600)
        assertEquals(listOf("hold", "move", "release"), log)
        assertTrue(movedX >= 4f, "Initial drag moved only $movedX points")
    }

    @Test fun pointingCanLeadIntoADragWithoutScrollingOnTheWay() {
        pad.down(0); pad.moved(1, 16f, 0f)
        pad.moved(2, 1f, 0f); pad.moved(3, 0f, 0f)
        pad.moved(3, 0f, 10f); pad.up(1800)
        assertEquals(listOf("move", "hold", "move", "release"), log)
    }

    @Test fun restingFingersKeepTheDragButDoNotSteerOrScroll() {
        pad.down(0); pad.moved(3, 0f, 12f)
        pad.moved(2, 0f, 12f); pad.moved(1, 20f, 0f)
        pad.moved(2, 0f, 0f); pad.moved(3, 0f, 0f)
        assertEquals(listOf("hold", "move"), log)
        pad.moved(3, 0f, 2f); pad.moved(1, 5f, 0f); pad.up(1800)
        assertEquals(listOf("hold", "move", "move", "release"), log)
    }

    @Test fun anExtraFingerDoesNotTurnAScrollIntoADrag() {
        pad.down(0); pad.moved(2, 0f, 9f); pad.moved(3, 3f, 8f)
        pad.moved(2, 0f, 5f); pad.up(400)
        assertEquals(listOf("scroll", "scroll"), log)
    }

    @Test fun cancellingADragReleasesOnceAndTheNextGestureStartsFresh() {
        pad.down(0); pad.moved(3, 21f, 0f); pad.release(); pad.release()
        pad.moved(3, 10f, 0f); pad.up(90)
        pad.down(120); pad.moved(1, 12f, 0f); pad.up(180)
        assertEquals(listOf("hold", "move", "release", "move"), log)
    }

    @Test fun fourFingersDoNotOperateTheMouse() {
        pad.down(0); pad.moved(4, 0f, 0f); pad.up(80)
        pad.down(300); pad.moved(4, 0f, 15f); pad.moved(3, 12f, 0f); pad.up(510)
        assertEquals(emptyList(), log)
    }

    @Test fun aTapOnlyArmsTheVeryNextGestureForDragging() {
        pad.down(0); pad.up(40)
        pad.down(70); pad.moved(2, 0f, 0f); pad.up(150)
        pad.down(200); pad.moved(1, 0f, 10f); pad.up(300)
        assertEquals(listOf("click", "right", "move"), log)
    }

    @Test fun aSingleFingerCanStartDraggingAtAMoreRelaxedPace() {
        pad.down(0); pad.up(50)
        pad.down(340); pad.moved(1, 9f, 0f); pad.up(650)
        pad.down(1000); pad.up(1060)
        pad.down(1400); pad.moved(1, 10f, 0f); pad.up(1700)
        assertEquals(listOf("click", "hold", "move", "release", "click", "move"), log)
    }

    @Test fun onlyTheChangedTextIsSent() {
        assertEquals(0 to "a", typed("mer", "mera"))
        assertEquals(2 to "haba", typed("mera", "mehaba"))
        assertEquals(1 to "", typed("ok😀", "ok"))
        assertEquals(1 to "", typed("a👍🏽", "a"))
        assertEquals(1 to "", typed("a🇹🇷", "a"))
        assertEquals(1 to "👍🏽", typed("a👍", "a👍🏽"))
        assertEquals(0 to "", typed("a", "a"))
    }

    @Test fun aLongPasteGoesInParts() {
        assertEquals(emptyList<Pair<Int, String>>(), inParts(0 to ""))
        assertEquals(listOf(1 to "ab"), inParts(1 to "ab"))
        assertEquals(listOf(3 to "", 2 to "abc", 0 to "d"), inParts(5 to "abcd", most = 3))
        assertEquals(listOf(0 to "ab", 0 to "😀c"), inParts(0 to "ab😀c", most = 3))
    }
}
