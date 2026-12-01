package com.iddigitals.quran_warsh_hifdh

/** Workarounds for the pinned ORT 1.23.0 runtime, selected by process bitness. */
internal data class CtcRuntimeProfile(
    val name: String,
    val useArena: Boolean,
    val sessionEntries: Map<String, String>,
) {
    companion object {
        fun forProcess(is64Bit: Boolean): CtcRuntimeProfile = if (is64Bit) {
            CtcRuntimeProfile("standard", true, emptyMap())
        } else {
            CtcRuntimeProfile(
                "arm32-low-memory-no-cse",
                false,
                mapOf(
                    "session.disable_prepacking" to "1",
                    // ORT #27311/#27312: CSE hashes scalar raw_data with an
                    // unaligned int64_t read. This SIGBUS cannot be caught by JVM.
                    // Disable only CSE, keeping ALL_OPT and its other transformers.
                    "optimization.disable_specified_optimizers" to "CommonSubexpressionElimination",
                ),
            )
        }
    }
}
