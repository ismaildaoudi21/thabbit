package com.iddigitals.quran_warsh_hifdh

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/** One bounded direct allocation shared by successive inference calls on the same worker. */
internal class CtcAudioBuffer {
    private var storage: FloatBuffer? = null

    fun prepare(samples: FloatArray): FloatBuffer {
        require(samples.isNotEmpty() && samples.size <= MAX_SAMPLES)
        val buffer = storage ?: ByteBuffer.allocateDirect(MAX_SAMPLES * 4)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().also { storage = it }
        buffer.clear()
        buffer.limit(samples.size)
        buffer.put(samples).rewind()
        return buffer
    }

    fun clear() { storage = null }

    companion object {
        const val MAX_SAMPLES = 96000
    }
}
