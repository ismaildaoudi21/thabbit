package com.iddigitals.quran_warsh_hifdh

import org.junit.Assert.*
import org.junit.Test

class CtcRuntimeProfileTest {
    @Test fun arm32ExcludesTheUnsafeOptimizerAndKeepsItsMemoryPolicy() {
        val profile = CtcRuntimeProfile.forProcess(false)
        assertFalse(profile.useArena)
        assertEquals("arm32-low-memory-no-cse", profile.name)
        assertEquals("CommonSubexpressionElimination",
            profile.sessionEntries["optimization.disable_specified_optimizers"])
        assertEquals("1", profile.sessionEntries["session.disable_prepacking"])
        assertEquals(2, profile.sessionEntries.size)
    }

    @Test fun arm64KeepsItsExistingOptimizationAndMemoryDefaults() {
        val profile = CtcRuntimeProfile.forProcess(true)
        assertTrue(profile.useArena)
        assertEquals("standard", profile.name)
        assertTrue(profile.sessionEntries.isEmpty())
    }
}
