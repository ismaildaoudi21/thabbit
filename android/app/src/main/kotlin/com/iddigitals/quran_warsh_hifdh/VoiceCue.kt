package com.iddigitals.quran_warsh_hifdh

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import java.util.Locale

/**
 * Speaks short Arabic cues (حَسْبُكْ at the end of a mini-test round) with
 * the phone's own text-to-speech.
 *
 * The phone's default engine often has no Arabic voice (Huawei's or
 * Samsung's engines, for instance) while another installed engine, usually
 * Google's, does; every installed engine is tried before giving up. Reports
 * false when none can speak Arabic, so the app can say so instead of staying
 * silent.
 */
class VoiceCue(private val context: Context) {
    companion object {
        private const val GOOGLE_ENGINE = "com.google.android.tts"

        /**
         * The reader's chosen voice: the 7th of the phone's Arabic voices that
         * are not marked female, in the order of [loadArabicVoices]. With
         * Google's engine this is a man's voice.
         */
        private const val PREFERRED_VOICE_INDEX = 6
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var connecting = false
    private var initialised = false
    private var arabicAvailable = false
    private var otherEngines: MutableList<String>? = null
    private var arabicVoices: List<Voice> = emptyList()
    private val waiting = mutableListOf<(Boolean) -> Unit>()

    fun prepare(onReady: (Boolean) -> Unit) {
        if (initialised) {
            onReady(arabicAvailable)
            return
        }
        waiting.add(onReady)
        if (connecting) return
        connecting = true
        connect(null)
    }

    /**
     * Says [text] in a man's voice: the 7th Arabic voice when the phone has
     * that many, else a voice the engine marks as male. Engines such as
     * Google's do not say which of their voices are male, so an unknown
     * voice is lowered in pitch.
     */
    fun speak(text: String, onDone: (Boolean) -> Unit) {
        prepare { available ->
            val tts = engine
            if (!available || tts == null) {
                onDone(false)
                return@prepare
            }
            val candidates = arabicVoices.filter { genderOf(it) != "female" }
            val preferred = candidates.getOrNull(PREFERRED_VOICE_INDEX)
            val voice = preferred ?: candidates.firstOrNull { genderOf(it) == "male" }
            if (voice != null) {
                try {
                    tts.voice = voice
                } catch (_: Exception) {
                }
            }
            tts.setPitch(
                when {
                    voice != null && genderOf(voice) == "male" -> 0.95f
                    preferred != null -> 0.9f
                    else -> 0.78f
                },
            )
            // The media stream: the volume the reader already raised to listen
            // to recitations (system sounds are often low or muted).
            tts.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            tts.setSpeechRate(0.85f)
            val status = tts.speak(
                text,
                TextToSpeech.QUEUE_FLUSH,
                Bundle(),
                "thabbit-cue-${System.nanoTime()}",
            )
            onDone(status == TextToSpeech.SUCCESS)
        }
    }

    /** Opens the screen where the reader can add an Arabic voice. */
    fun openVoiceSettings(): Boolean {
        val intents = listOf(
            Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA).apply {
                if (isInstalled(GOOGLE_ENGINE)) setPackage(GOOGLE_ENGINE)
            },
            Intent("com.android.settings.TTS_SETTINGS"),
        )
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                // Look again for an Arabic voice next time.
                close()
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    fun close() {
        engine?.stop()
        engine?.shutdown()
        engine = null
        connecting = false
        initialised = false
        arabicAvailable = false
        otherEngines = null
    }

    private fun connect(enginePackage: String?) {
        engine = TextToSpeech(
            context.applicationContext,
            { status -> mainHandler.post { onConnected(status) } },
            enginePackage,
        )
    }

    private fun onConnected(status: Int) {
        val tts = engine ?: return finish(false)
        if (status == TextToSpeech.SUCCESS && selectArabic(tts)) {
            finish(true)
            return
        }
        val candidates = otherEngines ?: try {
            tts.engines
                .map { it.name }
                .filter { it != tts.defaultEngine }
                .sortedBy { if (it == GOOGLE_ENGINE) 0 else 1 }
                .toMutableList()
        } catch (_: Exception) {
            mutableListOf()
        }.also { otherEngines = it }
        val next = candidates.removeFirstOrNull()
        tts.shutdown()
        engine = null
        if (next == null) finish(false) else connect(next)
    }

    private fun finish(available: Boolean) {
        connecting = false
        initialised = true
        arabicAvailable = available
        arabicVoices = if (available) loadArabicVoices() else emptyList()
        val callbacks = waiting.toList()
        waiting.clear()
        callbacks.forEach { it(available) }
    }

    private fun selectArabic(tts: TextToSpeech): Boolean {
        for (tag in listOf("ar-SA", "ar-EG", "ar-MA", "ar-XA", "ar")) {
            val result = try {
                tts.setLanguage(Locale.forLanguageTag(tag))
            } catch (_: Exception) {
                TextToSpeech.LANG_NOT_SUPPORTED
            }
            if (result >= TextToSpeech.LANG_AVAILABLE) return true
        }
        return false
    }

    private fun loadArabicVoices(): List<Voice> = try {
        engine?.voices.orEmpty()
            .filter {
                it.locale.language == "ar" &&
                    !it.features.orEmpty()
                        .contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
            }
            .sortedWith(
                compareBy<Voice>({ it.isNetworkConnectionRequired }, { -it.quality }, { it.name }),
            )
    } catch (_: Exception) {
        emptyList()
    }

    private fun genderOf(voice: Voice): String {
        val text = (voice.name + " " + voice.features.orEmpty().joinToString(" "))
            .lowercase(Locale.ROOT)
        return when {
            "female" in text || Regex("smtf[0-9]").containsMatchIn(text) -> "female"
            "male" in text || Regex("smtm[0-9]").containsMatchIn(text) -> "male"
            else -> "unknown"
        }
    }

    private fun isInstalled(packageName: String): Boolean = try {
        @Suppress("DEPRECATION")
        context.packageManager.getPackageInfo(packageName, 0)
        true
    } catch (_: Exception) {
        false
    }
}
