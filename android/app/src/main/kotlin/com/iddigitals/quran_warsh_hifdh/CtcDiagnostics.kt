package com.iddigitals.quran_warsh_hifdh

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.Debug
import android.os.Process
import android.util.Log

/** Local technical metadata only. Never stores audio, transcripts or Quran progress. */
class CtcDiagnostics(private val context: Context) {
    private val preferences = context.getSharedPreferences("ctc_diagnostics_v1", Context.MODE_PRIVATE)
    private var stage: String? = null

    fun record(nextStage: String, error: Throwable? = null) {
        if (stage == nextStage && error == null) return
        stage = nextStage
        try {
            // Persist before entering native code: a native signal cannot be caught by Kotlin.
            preferences.edit()
                .putString("stage", nextStage)
                .putString("error", error?.javaClass?.simpleName ?: "none")
                .putLong("timestamp", System.currentTimeMillis())
                .putInt("pid", Process.myPid())
                .commit()
            Log.i("ThabbitCTC", "stage=$nextStage process64=${Process.is64Bit()} nativeMb=${Debug.getNativeHeapAllocatedSize() / 1048576}")
        } catch (failure: Exception) {
            Log.w("ThabbitCTC", "Could not save local diagnostic stage", failure)
        }
    }

    fun report(): String = buildString {
        @Suppress("DEPRECATION")
        val packageInfo = context.packageManager.getPackageInfo(context.packageName, 0)
        @Suppress("DEPRECATION")
        val code = if (Build.VERSION.SDK_INT >= 28) packageInfo.longVersionCode else packageInfo.versionCode.toLong()
        appendLine("Thabbit ${packageInfo.versionName} ($code)")
        appendLine("device=${Build.MANUFACTURER} ${Build.MODEL}")
        appendLine("android=${Build.VERSION.RELEASE} sdk=${Build.VERSION.SDK_INT}")
        appendLine("abis=${Build.SUPPORTED_ABIS.joinToString(",")} process64=${Process.is64Bit()}")
        appendLine("runtime=onnxruntime-android 1.23.0 cpu")
        val profile = CtcRuntimeProfile.forProcess(Process.is64Bit())
        appendLine("profile=${profile.name}")
        appendLine("disabled_optimizers=${profile.sessionEntries["optimization.disable_specified_optimizers"] ?: "none"}")
        appendLine("last_stage=${preferences.getString("stage", "not-started")}")
        appendLine("last_error=${preferences.getString("error", "none")}")
        appendLine("stage_time_ms=${preferences.getLong("timestamp", 0)}")
        appendLine("stage_pid=${preferences.getInt("pid", 0)} current_pid=${Process.myPid()}")
        val manager = context.getSystemService(ActivityManager::class.java)
        val memory = ActivityManager.MemoryInfo().also(manager::getMemoryInfo)
        appendLine("device_memory_mb=${memory.totalMem / 1048576} available_mb=${memory.availMem / 1048576} low_memory=${memory.lowMemory}")
        appendLine("java_limit_mb=${Runtime.getRuntime().maxMemory() / 1048576} native_heap_mb=${Debug.getNativeHeapAllocatedSize() / 1048576}")
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val exit = manager.getHistoricalProcessExitReasons(context.packageName, 0, 5)
                    .firstOrNull { it.processName == context.packageName && it.pid != Process.myPid() }
                if (exit != null) {
                    val reason = when (exit.reason) {
                        ApplicationExitInfo.REASON_CRASH -> "java-crash"
                        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native-crash"
                        ApplicationExitInfo.REASON_LOW_MEMORY -> "low-memory"
                        ApplicationExitInfo.REASON_ANR -> "anr"
                        ApplicationExitInfo.REASON_SIGNALED -> "signal"
                        ApplicationExitInfo.REASON_USER_REQUESTED -> "user-requested"
                        else -> "other-${exit.reason}"
                    }
                    appendLine("previous_exit=$reason status=${exit.status} time_ms=${exit.timestamp}")
                    appendLine("previous_rss_mb=${exit.rss / 1024} previous_pss_mb=${exit.pss / 1024}")
                } else {
                    appendLine("previous_exit=unavailable")
                }
            } catch (_: Exception) {
                appendLine("previous_exit=unavailable")
            }
        } else {
            appendLine("previous_exit=requires-android-11")
        }
        appendLine("No audio or transcripts are included. Nothing is sent automatically.")
    }
}
