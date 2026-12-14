package com.popcorn.flutter_client

import android.app.ActivityManager
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.StatFs
import android.provider.Settings
import android.telephony.TelephonyManager
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // By default Android keeps the window clear of a camera notch /
        // punch hole in landscape, leaving a black strip down that side —
        // so fullscreen video stopped short of it. Let the app draw into the
        // cutout instead; Flutter reports the cutout as MediaQuery padding,
        // which SafeArea/padding-aware UI already keeps controls out of.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Where the phone actually is, for the streaming-service catalogue
        // (see TMDBService._countryCandidates): the language setting's
        // country is often just "US" for English. No permission needed.
        // The speech detector on trial (see SpeechDetector).
        SpeechDetector.register(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "popcorn/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "networkCountry") {
                    val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                    val country = tm?.simCountryIso?.takeIf { it.isNotBlank() }
                        ?: tm?.networkCountryIso?.takeIf { it.isNotBlank() }
                    result.success(country?.uppercase())
                } else if (call.method == "isTv") {
                    // Android TV, Google TV, Fire TV: a remote, no touch, a
                    // screen that never turns (see TvDevice).
                    val ui = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                    result.success(
                        ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                    )
                } else if (call.method == "memory") {
                    // How much memory the device has, and whether Android
                    // counts it as a low-memory one (see TvDevice): a weak
                    // TV gets lighter pictures.
                    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    val info = ActivityManager.MemoryInfo()
                    am.getMemoryInfo(info)
                    result.success(
                        mapOf(
                            "totalBytes" to info.totalMem,
                            "lowRam" to am.isLowRamDevice,
                            "memoryClassMb" to am.memoryClass
                        )
                    )
                } else if (call.method == "freeBytes") {
                    // Space left on the disk holding a path: the torrents
                    // folder (see FreeSpace).
                    try {
                        result.success(StatFs(call.argument<String>("path")).availableBytes)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                } else if (call.method == "canInstallPackages") {
                    // Installing an update (see UpdateInstaller): Android 8+
                    // wants the user to allow it once.
                    result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            packageManager.canRequestPackageInstalls()
                    )
                } else if (call.method == "openInstallPermission") {
                    try {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            )
                        )
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("unavailable", e.message, null)
                    }
                } else if (call.method == "installApk") {
                    // Android's own installer, which asks to confirm.
                    try {
                        val file = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(
                            this, "$packageName.updates", file
                        )
                        startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_ACTIVITY_NEW_TASK
                                )
                        )
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                } else if (call.method == "displayModes") {
                    // The screen's modes (size and refresh rate) and the one
                    // in use: a TV can switch to one that fits the film's
                    // frame rate (see DisplayRate).
                    try {
                        @Suppress("DEPRECATION")
                        val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                            this.display else windowManager.defaultDisplay
                        if (display == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                            result.success(null)
                        } else {
                            result.success(
                                mapOf(
                                    "current" to display.mode.modeId,
                                    "modes" to display.supportedModes.map {
                                        mapOf(
                                            "id" to it.modeId,
                                            "width" to it.physicalWidth,
                                            "height" to it.physicalHeight,
                                            "refreshRate" to it.refreshRate.toDouble()
                                        )
                                    }
                                )
                            )
                        }
                    } catch (e: Exception) {
                        result.success(null)
                    }
                } else if (call.method == "setDisplayMode") {
                    // 0: no preference (the TV's own mode again).
                    val id = call.argument<Int>("id") ?: 0
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        runOnUiThread {
                            window.attributes = window.attributes.apply {
                                preferredDisplayModeId = id
                            }
                        }
                    }
                    result.success(null)
                } else if (call.method == "passthroughFormats") {
                    result.success(passthroughFormats())
                } else {
                    result.notImplemented()
                }
            }

        // Whether battery saver is on, now and whenever it changes: the app
        // drops its frosted-glass blur meanwhile (see VisualEffectsService).
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "popcorn/power_save")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var receiver: BroadcastReceiver? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                    events.success(power.isPowerSaveMode)
                    receiver = object : BroadcastReceiver() {
                        override fun onReceive(context: Context, intent: Intent) {
                            events.success(power.isPowerSaveMode)
                        }
                    }
                    registerReceiver(
                        receiver,
                        IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
                    )
                }

                override fun onCancel(arguments: Any?) {
                    receiver?.let { unregisterReceiver(it) }
                    receiver = null
                }
            })
    }

    /// The surround formats the TV (or the soundbar or receiver on its
    /// HDMI) takes as they are, for mpv's passthrough ("ac3", "dts"): mpv
    /// sends them wrapped as IEC 61937 at 48 kHz, stereo, so that must be
    /// accepted as well as the format itself. Dolby Digital Plus isn't
    /// offered: it needs 192 kHz, which mpv's AudioTrack output caps at the
    /// device's own rate.
    private fun passthroughFormats(): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return emptyList()
        val found = mutableListOf<String>()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val attributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                    .build()
                fun direct(encoding: Int, channels: Int) = AudioTrack.isDirectPlaybackSupported(
                    AudioFormat.Builder()
                        .setEncoding(encoding)
                        .setSampleRate(48000)
                        .setChannelMask(channels)
                        .build(),
                    attributes
                )
                fun format(encoding: Int) =
                    direct(encoding, AudioFormat.CHANNEL_OUT_5POINT1) ||
                        direct(encoding, AudioFormat.CHANNEL_OUT_STEREO)
                if (!direct(AudioFormat.ENCODING_IEC61937, AudioFormat.CHANNEL_OUT_STEREO)) {
                    return emptyList()
                }
                if (format(AudioFormat.ENCODING_AC3)) found.add("ac3")
                if (format(AudioFormat.ENCODING_DTS)) found.add("dts")
            } else {
                // Before Android 10: what the HDMI output says it takes.
                val plug = registerReceiver(null, IntentFilter(AudioManager.ACTION_HDMI_AUDIO_PLUG))
                if (plug?.getIntExtra(AudioManager.EXTRA_AUDIO_PLUG_STATE, 0) != 1) {
                    return emptyList()
                }
                val encodings = plug.getIntArrayExtra(AudioManager.EXTRA_ENCODINGS) ?: return emptyList()
                if (encodings.contains(AudioFormat.ENCODING_AC3)) found.add("ac3")
                if (encodings.contains(AudioFormat.ENCODING_DTS)) found.add("dts")
            }
        } catch (e: Exception) {
            return emptyList()
        }
        return found
    }
}
