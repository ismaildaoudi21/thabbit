package com.iddigitals.quran_warsh_hifdh

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var ctcEngine: LocalCtcEngine? = null
    private var ayahAudioPlayer: AyahAudioPlayer? = null
    private var voiceCue: VoiceCue? = null
    companion object {
        private const val DEVICE_FEEDBACK_CHANNEL = "thabbit/device_feedback"
        private const val EXTERNAL_LINKS_CHANNEL = "thabbit/external_links"
        private const val PRIVACY_POLICY_URL =
            "https://appthabbit.com/privacy-policy/"
        private const val CREDITS_URL = "https://appthabbit.com/credits/"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ctcEngine = LocalCtcEngine(applicationContext)
        ayahAudioPlayer = AyahAudioPlayer(applicationContext)
        val cue = VoiceCue(applicationContext)
        voiceCue = cue
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thabbit/ayah_audio")
            .setMethodCallHandler { call, result -> ayahAudioPlayer?.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thabbit/local_ctc")
            .setMethodCallHandler { call, result -> ctcEngine?.handle(call, result) }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_FEEDBACK_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "vibrateMistake" -> {
                    vibrateMistake()
                    result.success(true)
                }
                "prepareVoiceCue" -> cue.prepare { available -> result.success(available) }
                "speakVoiceCue" -> cue.speak(
                    call.argument<String>("text") ?: "حَسْبُكْ",
                    call.argument<String>("voice"),
                ) { spoken -> result.success(spoken) }
                "listVoiceCues" -> cue.listVoices { voices -> result.success(voices) }
                "openVoiceSettings" -> result.success(cue.openVoiceSettings())
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            EXTERNAL_LINKS_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openPrivacyPolicy" -> result.success(openExternalUrl(PRIVACY_POLICY_URL))
                "openCredits" -> result.success(openExternalUrl(CREDITS_URL))
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        ctcEngine?.close()
        ctcEngine = null
        ayahAudioPlayer?.close()
        ayahAudioPlayer = null
        voiceCue?.close()
        voiceCue = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun openExternalUrl(url: String): Boolean = try {
        startActivity(
            Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
            },
        )
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    private fun vibrateMistake() {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (!vibrator.hasVibrator()) return

        val timings = longArrayOf(0, 120, 70, 180)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val amplitudes = intArrayOf(0, 255, 0, 255)
            vibrator.vibrate(
                VibrationEffect.createWaveform(timings, amplitudes, -1),
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(timings, -1)
        }
    }
}
