package com.iddigitals.quran_warsh_hifdh

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.Process
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Inference AND greedy argmax stay off the UI thread. Only token IDs cross to Dart. */
class LocalCtcEngine(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var session: OrtSession? = null
    private val audioBuffer = CtcAudioBuffer()
    private val diagnostics = CtcDiagnostics(context)
    private val environment by lazy { OrtEnvironment.getEnvironment() }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            try {
                val value: Any? = when (call.method) {
                    "initialize" -> {
                        if (session == null) {
                            diagnostics.record("model-copy")
                            val asset = requireNotNull(call.argument<String>("modelAsset"))
                            require(asset.startsWith("assets/models/"))
                            val path = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
                            val model = File(context.noBackupFilesDir, "warsh-ctc-mobile-v1.onnx")
                            val expectedSize = 175830769L
                            if (!model.exists() || model.length() != expectedSize) {
                                val temporary = File(model.parentFile, model.name + ".tmp")
                                context.assets.open(path).use { source ->
                                    temporary.outputStream().use { source.copyTo(it) }
                                }
                                require(temporary.length() == expectedSize) { "Incomplete offline model" }
                                check(temporary.renameTo(model)) { "Could not install offline model" }
                            }
                            diagnostics.record("environment-create")
                            val runtimeEnvironment = environment
                            OrtSession.SessionOptions().use { options ->
                                options.setIntraOpNumThreads(2)
                                options.setInterOpNumThreads(1)
                                options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                                val profile = CtcRuntimeProfile.forProcess(Process.is64Bit())
                                options.setCPUArenaAllocator(profile.useArena)
                                options.setMemoryPatternOptimization(profile.useArena)
                                profile.sessionEntries.forEach { (key, value) ->
                                    options.addConfigEntry(key, value)
                                }
                                diagnostics.record("session-create")
                                session = runtimeEnvironment.createSession(model.absolutePath, options)
                            }
                            diagnostics.record("ready")
                        }
                        true
                    }
                    "transcribe" -> {
                        val current = checkNotNull(session) { "Model is not initialized" }
                        val samples = requireNotNull(call.argument<FloatArray>("waveform"))
                        val started = System.nanoTime()
                        // A rolling window runs several times a second. Reuse native memory
                        // instead of waiting for direct-buffer cleaners in a 32-bit process.
                        val buffer = audioBuffer.prepare(samples)
                        diagnostics.record("inference")
                        OnnxTensor.createTensor(environment, buffer, longArrayOf(1, samples.size.toLong())).use { input ->
                            current.run(mapOf(current.inputNames.single() to input)).use { output ->
                                val tensor = output[0] as OnnxTensor
                                val shape = tensor.info.shape
                                require(shape.size == 3 && shape[0] == 1L)
                                val frames = shape[1].toInt()
                                val classes = shape[2].toInt()
                                require(classes == call.argument<Int>("vocabularySize"))
                                val logits = requireNotNull(tensor.floatBuffer)
                                val ids = IntArray(frames)
                                for (frame in 0 until frames) {
                                    var bestId = 0
                                    var best = logits.get()
                                    for (token in 1 until classes) {
                                        val score = logits.get()
                                        if (score > best) { best = score; bestId = token }
                                    }
                                    ids[frame] = bestId
                                }
                                mapOf("tokenIds" to ids, "microseconds" to (System.nanoTime() - started) / 1000)
                            }
                        }
                    }
                    "dispose" -> { releaseSession(); diagnostics.record("disposed"); true }
                    "getDiagnostics" -> diagnostics.report()
                    else -> throw IllegalArgumentException("Unknown CTC operation")
                }
                main.post { result.success(value) }
            } catch (error: Exception) {
                diagnostics.record("failed", error)
                main.post { result.error("local-ctc", error.message ?: error.javaClass.simpleName, null) }
            } catch (error: LinkageError) {
                diagnostics.record("failed", error)
                main.post { result.error("native-runtime", error.message, null) }
            } catch (error: OutOfMemoryError) {
                // Best effort for a Java/direct-buffer allocation failure. Linux OOM kills
                // and native fatal signals still require Android's exit report/Play trace.
                releaseSession()
                diagnostics.record("memory-failed", error)
                main.post { result.error("recognition-memory", "Not enough memory for offline recognition", null) }
            }
        }
    }

    fun close() {
        executor.execute { releaseSession() }
        executor.shutdown()
    }

    private fun releaseSession() {
        val previous = session
        session = null
        audioBuffer.clear()
        try {
            previous?.close()
        } catch (_: Exception) {
            // The session may already be unusable after an allocation failure.
        }
    }
}
