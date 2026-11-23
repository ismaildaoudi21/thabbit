package com.iddigitals.quran_warsh_hifdh

import java.nio.ByteOrder
import org.junit.Assert.*
import org.junit.Test

class CtcAudioBufferTest {
    @Test fun rollingWindowsReuseMemoryAndDoNotExposeThePreviousTail() {
        val input = CtcAudioBuffer()
        val first = input.prepare(FloatArray(16000) { 0.25f })
        assertTrue(first.isDirect)
        assertEquals(ByteOrder.nativeOrder(), first.order())
        val longest = input.prepare(FloatArray(96000) { 0.5f })
        assertSame(first, longest)
        assertEquals(96000, longest.remaining())
        // Simulate a consumer that advances the input position.
        longest.position(longest.limit())
        val shorter = input.prepare(floatArrayOf(-1f, 0f, 1f))
        assertSame(first, shorter)
        assertEquals(0, shorter.position())
        assertEquals(3, shorter.remaining())
        assertEquals(-1f, shorter.get(), 0f)
        assertEquals(0f, shorter.get(), 0f)
        assertEquals(1f, shorter.get(), 0f)
        assertFalse(shorter.hasRemaining())
        input.clear()
        assertNotSame(first, input.prepare(floatArrayOf(1f)))
    }

    @Test fun unsupportedWindowSizesAreRejectedBeforeAllocating() {
        val input = CtcAudioBuffer()
        assertThrows(IllegalArgumentException::class.java) { input.prepare(floatArrayOf()) }
        assertThrows(IllegalArgumentException::class.java) { input.prepare(FloatArray(96001)) }
    }
}
