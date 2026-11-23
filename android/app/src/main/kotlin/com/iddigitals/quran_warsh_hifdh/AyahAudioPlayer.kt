package com.iddigitals.quran_warsh_hifdh

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

/** Downloads only whole surahs on request. Playback can only open local files. */
class AyahAudioPlayer(context: Context) {
    private val root = File(context.noBackupFilesDir, "ayah_audio")
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val sources = mapOf("abdul-basit" to "warsh_Abdul_Basit_128kbps",
        "ibrahim" to "warsh_ibrahim_aldosary_128kbps", "yassin" to "warsh_yassin_al_jazaery_64kbps")
    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null
    private var generation = 0
    private var state = "stopped"
    private var playlist = emptyList<File>()
    private var clipIndex = 0
    private var repeat = false
    @Volatile private var closed = false
    @Volatile private var cancelled = false
    @Volatile private var connection: HttpURLConnection? = null
    @Volatile private var downloadState = "idle"
    @Volatile private var downloadReciter = ""
    @Volatile private var downloadSurah = 0
    @Volatile private var downloadDone = 0
    @Volatile private var downloadTotal = 0
    @Volatile private var downloadBytes = 0L
    private val focusListener = AudioManager.OnAudioFocusChangeListener { if (it < 0) pause() }
    private data class Clip(val file: File, val md5: String)

    private fun clips(call: MethodCall, wholeSurah: Boolean = false): List<Clip> {
        val reciter = requireNotNull(call.argument<String>("reciter"))
        require(sources.containsKey(reciter))
        val items = requireNotNull(call.argument<List<Map<String, String>>>("clips"))
        require(items.isNotEmpty() && items.size <= 286)
        val names = mutableSetOf<String>()
        val clips = items.map {
            val name = requireNotNull(it["file"])
            val hash = requireNotNull(it["md5"])
            require(Regex("[0-9]{6}\\.mp3").matches(name) && Regex("[0-9a-f]{32}").matches(hash))
            require(name.take(3).toInt() in 1..114 && name.substring(3, 6).toInt() in 1..286)
            require(names.add(name))
            Clip(File(File(root, reciter), name), hash)
        }
        if (wholeSurah) {
            val surah = requireNotNull(call.argument<Int>("surah"))
            require(surah in 1..114 && names.all { it.take(3).toInt() == surah })
            require(names.map { it.substring(3, 6).toInt() }.sorted() == (1..names.size).toList())
        }
        return clips
    }

    private fun digest(file: File): String {
        val md5 = MessageDigest.getInstance("MD5")
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) { val n = input.read(buffer); if (n < 0) break; md5.update(buffer, 0, n) }
        }
        return md5.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
    }
    private fun valid(clip: Clip) = clip.file.isFile && clip.file.length() > 0 && digest(clip.file) == clip.md5

    private fun download(call: MethodCall, items: List<Clip>) {
        val directory = sources.getValue(downloadReciter)
        val number = downloadSurah.toString().padStart(3, '0')
        val expected = items.associateBy { it.file.name }
        val seen = mutableSetOf<String>()
        val http = URL("https://everyayah.com/data/warsh/$directory/zips/$number.zip")
            .openConnection() as HttpURLConnection
        connection = http
        http.connectTimeout = 15000
        http.readTimeout = 20000
        http.instanceFollowRedirects = false
        try {
            check(!closed && !cancelled)
            check(http.responseCode == 200) { "Surah archive unavailable (${http.responseCode})" }
            ZipInputStream(http.inputStream.buffered()).use { zip ->
                var entries = 0
                while (true) {
                    check(!closed && !cancelled)
                    val entry = zip.nextEntry ?: break
                    check(++entries <= 400) { "Invalid archive" }
                    if (entry.isDirectory) { zip.closeEntry(); continue }
                    val name = entry.name.substringAfterLast('/')
                    val clip = expected[name]
                    if (clip == null) {
                        // Provider archives include a license and sometimes 001000.
                        var skipped = 0
                        val buffer = ByteArray(8192)
                        while (true) {
                            check(!closed && !cancelled)
                            val n = zip.read(buffer); if (n < 0) break
                            skipped += n; check(skipped <= 1024 * 1024)
                        }
                        zip.closeEntry(); continue
                    }
                    check(seen.add(name)) { "Duplicate recording" }
                    check(clip.file.parentFile!!.mkdirs() || clip.file.parentFile!!.isDirectory)
                    val partial = File(clip.file.path + ".part")
                    try {
                        val hash = MessageDigest.getInstance("MD5")
                        var bytes = 0L
                        partial.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            while (true) {
                                check(!closed && !cancelled)
                                val n = zip.read(buffer); if (n < 0) break
                                bytes += n; downloadBytes += n
                                // The pinned Al-Baqarah archives reach 168 MB.
                                check(bytes <= 32L * 1024 * 1024 && downloadBytes <= 256L * 1024 * 1024)
                                hash.update(buffer, 0, n); output.write(buffer, 0, n)
                            }
                        }
                        val actual = hash.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
                        check(bytes > 0 && actual == clip.md5) { "Incomplete recording" }
                        check(partial.renameTo(clip.file)) { "Cannot save recording" }
                        downloadDone = seen.size
                    } finally { partial.delete() }
                    zip.closeEntry()
                }
            }
            check(seen == expected.keys && items.all { valid(it) }) { "Surah is incomplete" }
        } finally { http.disconnect(); connection = null }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "cacheSurah", "deleteSurah" -> worker.execute {
                try {
                    val items = clips(call, true)
                    if (call.method == "deleteSurah") {
                        check(!(downloadState == "downloading" && downloadSurah == call.argument<Int>("surah") &&
                            downloadReciter == call.argument<String>("reciter"))) { "Download is active" }
                        items.forEach { check(!it.file.exists() || it.file.delete()) }
                        main.post { result.success(true) }
                    } else {
                        val complete = items.count { valid(it) }
                        main.post { result.success(mapOf("saved" to (complete == items.size),
                            "complete" to complete, "total" to items.size,
                            "bytes" to items.filter { it.file.isFile }.sumOf { it.file.length() })) }
                    }
                } catch (error: Exception) { main.post { result.error(call.method, error.message, null) } }
            }
            "downloadSurah" -> {
                if (downloadState == "downloading") { result.error("busy", "A download is active", null); return }
                downloadState = "downloading"; cancelled = false
                downloadReciter = call.argument<String>("reciter").orEmpty()
                downloadSurah = call.argument<Int>("surah") ?: 0
                downloadDone = 0; downloadBytes = 0; downloadTotal = 0
                worker.execute {
                    try {
                        val items = clips(call, true); downloadTotal = items.size
                        download(call, items)
                        downloadState = "completed"
                        main.post { result.success(true) }
                    } catch (error: Exception) {
                        downloadState = if (cancelled || closed) "cancelled" else "error"
                        main.post { result.error(downloadState, error.message, null) }
                    }
                }
            }
            "cancelDownload" -> { cancelled = true; connection?.disconnect(); result.success(true) }
            "play" -> {
                stop(); val request = generation; state = "loading"
                worker.execute {
                    try {
                        val items = clips(call)
                        check(items.all { valid(it) }) { "Download the whole surah first" }
                        main.post {
                            if (closed || request != generation) result.error("cancelled", "Playback cancelled", null)
                            else if (!requestFocus()) { state = "error"; result.error("focus", "Audio is in use", null) }
                            else {
                                playlist = items.map { it.file }; clipIndex = 0
                                repeat = call.argument<Boolean>("repeat") == true
                                prepare(request); result.success(true)
                            }
                        }
                    } catch (error: Exception) {
                        main.post { if (request == generation) state = "error"; result.error("play", error.message, null) }
                    }
                }
            }
            "pause" -> { pause(); result.success(true) }
            "resume" -> { if (state == "paused" && requestFocus()) { player?.start(); state = "playing" }; result.success(true) }
            "repeat" -> { repeat = call.argument<Boolean>("enabled") == true; result.success(true) }
            "seek" -> {
                if (state in listOf("playing", "paused", "completed")) player?.seekTo((call.argument<Int>("position") ?: 0).coerceAtLeast(0))
                result.success(true)
            }
            "status" -> result.success(mapOf("state" to state, "clip" to clipIndex,
                "position" to if (state in listOf("playing", "paused", "completed")) player?.currentPosition else 0,
                "duration" to if (state in listOf("playing", "paused", "completed")) player?.duration else 0,
                "downloadState" to downloadState, "downloadReciter" to downloadReciter,
                "downloadSurah" to downloadSurah, "downloadDone" to downloadDone,
                "downloadTotal" to downloadTotal, "downloadBytes" to downloadBytes))
            "stop" -> { stop(); result.success(true) }
            else -> result.notImplemented()
        }
    }

    private fun prepare(request: Int) {
        player?.release(); state = "loading"
        try {
            val current = MediaPlayer(); player = current
            current.setAudioAttributes(attributes)
            current.setOnPreparedListener { if (generation == request) { it.start(); state = "playing" } }
            current.setOnCompletionListener {
                if (generation == request) {
                    if (clipIndex + 1 < playlist.size) { clipIndex++; prepare(request) }
                    else if (repeat) { clipIndex = 0; prepare(request) }
                    else { state = "completed"; abandonFocus() }
                }
            }
            current.setOnErrorListener { _, _, _ -> state = "error"; abandonFocus(); true }
            current.setDataSource(playlist[clipIndex].absolutePath)
            current.prepareAsync()
        } catch (_: Exception) { state = "error"; abandonFocus() }
    }
    private fun pause() {
        if (state == "playing") { player?.pause(); state = "paused"; abandonFocus() }
        else if (state == "loading") stop()
    }
    private fun requestFocus(): Boolean {
        val response = if (Build.VERSION.SDK_INT >= 26) {
            val request = focus ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attributes).setOnAudioFocusChangeListener(focusListener).build().also { focus = it }
            manager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            manager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        return response == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }
    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) focus?.let { manager.abandonAudioFocusRequest(it) }
        else { @Suppress("DEPRECATION") manager.abandonAudioFocus(focusListener) }
    }
    fun stop() {
        generation++; player?.release(); player = null
        playlist = emptyList(); clipIndex = 0; state = "stopped"; abandonFocus()
    }
    fun close() { closed = true; cancelled = true; connection?.disconnect(); stop(); worker.shutdownNow() }
}
