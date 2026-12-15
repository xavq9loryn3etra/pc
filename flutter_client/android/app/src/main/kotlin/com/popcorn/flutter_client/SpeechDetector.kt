package com.popcorn.flutter_client

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.util.concurrent.Executors

/**
 * The speech detector on trial (lib/services/speech_detector.dart): Silero
 * VAD (MIT licence, assets/silero_vad.ort: ONNX Runtime's own format,
 * which its trimmed build reads) run by ONNX Runtime on one
 * core, on a thread of its own. Given 16 kHz mono 16-bit sound, it answers
 * how likely someone is talking in each 512 samples (32 ms), and what that
 * took: the thread's processor time and the time it took.
 */
object SpeechDetector {
    private const val CHUNK = 512
    private const val CONTEXT = 64
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var env: OrtEnvironment? = null
    private var session: OrtSession? = null

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        selfTest(app)
        MethodChannel(engine.dartExecutor.binaryMessenger, "popcorn/speech")
            .setMethodCallHandler { call, result ->
                if (call.method != "probabilities") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val pcm = call.argument<ByteArray>("pcm")
                if (pcm == null) {
                    result.error("args", "no sound", null)
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        val out = run(app, pcm)
                        main.post { result.success(out) }
                    } catch (e: Throwable) {
                        main.post { result.error("speech", e.toString(), null) }
                    }
                }
            }
    }

    /**
     * Trial check that a runtime gives the same answers as another: if
     * vad_test.pcm (16 kHz mono 16-bit) is in the app's files folder
     * (adb push to /sdcard/Android/data/<package>/files/), its speech
     * probabilities go to vad_test.out, one a line, to compare.
     */
    private fun selfTest(context: Context) {
        val dir = context.getExternalFilesDir(null) ?: return
        val pcm = java.io.File(dir, "vad_test.pcm")
        if (!pcm.exists()) return
        worker.execute {
            val out = java.io.File(dir, "vad_test.out")
            try {
                @Suppress("UNCHECKED_CAST")
                val r = run(context, pcm.readBytes())
                val p = r["probabilities"] as FloatArray
                out.writeText(p.joinToString("\n") + "\n")
                android.util.Log.i("SpeechDetector",
                    "self-test: ${p.size} chunks, ${r["cpuMs"]} ms")
            } catch (e: Throwable) {
                out.writeText("error: $e\n")
            }
        }
    }

    private fun sessionFor(context: Context): OrtSession {
        session?.let { return it }
        val e = OrtEnvironment.getEnvironment()
        val model = context.assets.open("silero_vad.ort").use { it.readBytes() }
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(1)
            setInterOpNumThreads(1)
            setExecutionMode(OrtSession.SessionOptions.ExecutionMode.SEQUENTIAL)
        }
        env = e
        return e.createSession(model, options).also { session = it }
    }

    private fun run(context: Context, bytes: ByteArray): Map<String, Any> {
        val startCpu = Debug.threadCpuTimeNanos()
        val startWall = SystemClock.elapsedRealtime()
        val s = sessionFor(context)
        val e = env!!
        val shorts = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        val n = shorts.remaining() / CHUNK
        val probabilities = FloatArray(n)
        var state = FloatArray(2 * 1 * 128)
        val input = FloatArray(CONTEXT + CHUNK)
        val sr = OnnxTensor.createTensor(e, LongBuffer.wrap(longArrayOf(16000)), longArrayOf())
        try {
            for (i in 0 until n) {
                // The last 64 samples of the chunk before, then this chunk.
                System.arraycopy(input, CHUNK, input, 0, CONTEXT)
                for (k in 0 until CHUNK) {
                    input[CONTEXT + k] = shorts.get(i * CHUNK + k) / 32768f
                }
                OnnxTensor.createTensor(e, FloatBuffer.wrap(input),
                    longArrayOf(1, (CONTEXT + CHUNK).toLong())).use { x ->
                    OnnxTensor.createTensor(e, FloatBuffer.wrap(state),
                        longArrayOf(2, 1, 128)).use { st ->
                        s.run(mapOf("input" to x, "state" to st, "sr" to sr)).use { out ->
                            @Suppress("UNCHECKED_CAST")
                            val p = out.get(0).value as Array<FloatArray>
                            probabilities[i] = p[0][0]
                            @Suppress("UNCHECKED_CAST")
                            val next = out.get(1).value as Array<Array<FloatArray>>
                            var j = 0
                            for (a in next) for (b in a) for (v in b) state[j++] = v
                        }
                    }
                }
            }
        } finally {
            sr.close()
        }
        return mapOf(
            "probabilities" to probabilities,
            "cpuMs" to (Debug.threadCpuTimeNanos() - startCpu) / 1_000_000,
            "wallMs" to SystemClock.elapsedRealtime() - startWall,
        )
    }
}
