package com.sabor.royale

import android.media.AudioAttributes
import android.media.SoundPool
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var gpu: TimberGpuPlugin? = null
    private var soundPool: SoundPool? = null
    private var audioChannel: MethodChannel? = null
    private val soundIds = HashMap<String, Int>()
    private val loadedIds = HashSet<Int>()
    private var lobbyStreamId: Int = 0
    private var lobbyDesired: Boolean = false
    private var lobbyVolume: Float = 0.24f

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyEdgeToEdgeImmersive()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyEdgeToEdgeImmersive()
    }

    private fun applyEdgeToEdgeImmersive() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        gpu = TimberGpuPlugin(this, flutterEngine)
        initNativeAudio(flutterEngine)
    }

    private fun syncLobbyStream() {
        val pool = soundPool ?: return
        if (!lobbyDesired || lobbyVolume <= 0.001f) {
            if (lobbyStreamId != 0) {
                pool.stop(lobbyStreamId)
                lobbyStreamId = 0
            }
            return
        }
        val id = soundIds["lobbyMusic"] ?: return
        val ready = synchronized(loadedIds) { loadedIds.contains(id) }
        if (!ready) return
        if (lobbyStreamId == 0) {
            lobbyStreamId = pool.play(id, lobbyVolume, lobbyVolume, 0, -1, 1.0f)
        } else {
            pool.setVolume(lobbyStreamId, lobbyVolume, lobbyVolume)
        }
    }

    private fun initNativeAudio(flutterEngine: FlutterEngine) {
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_GAME)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val pool = SoundPool.Builder()
            .setMaxStreams(16)
            .setAudioAttributes(attrs)
            .build()
        pool.setOnLoadCompleteListener { _, sampleId, status ->
            if (status == 0) {
                synchronized(loadedIds) { loadedIds.add(sampleId) }
                if (sampleId == soundIds["lobbyMusic"]) {
                    runOnUiThread { syncLobbyStream() }
                }
            }
        }
        soundPool = pool
        val loader = FlutterInjector.instance().flutterLoader()
        val cues = listOf(
            "rifle", "shotgun", "pickaxe", "hitmarker", "headshot", "kill",
            "damage", "shieldBreak", "chest", "build", "heal", "jump", "step",
            "storm", "lobbyMusic"
        )
        for (cue in cues) {
            try {
                val key = loader.getLookupKeyForAsset("assets/audio/$cue.wav")
                assets.openFd(key).use { afd ->
                    soundIds[cue] = pool.load(afd, 1)
                }
            } catch (_: Exception) {
                // Fallback handled on Dart side if asset is unavailable.
            }
        }
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "timberfall/audio")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val cue = call.argument<String>("cue") ?: ""
                    val left = (call.argument<Number>("left")?.toFloat() ?: 0.8f).coerceIn(0f, 1f)
                    val right = (call.argument<Number>("right")?.toFloat() ?: 0.8f).coerceIn(0f, 1f)
                    val rate = (call.argument<Number>("rate")?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.0f)
                    val priority = call.argument<Number>("priority")?.toInt() ?: 1
                    val id = soundIds[cue]
                    val ready = id != null && synchronized(loadedIds) { loadedIds.contains(id) }
                    if (ready && id != null) {
                        val stream = pool.play(id, left, right, priority, 0, rate)
                        result.success(stream > 0)
                    } else {
                        result.success(false)
                    }
                }
                "setLobbyMusic" -> {
                    lobbyDesired = call.argument<Boolean>("active") ?: false
                    lobbyVolume = (call.argument<Number>("volume")?.toFloat() ?: 0.24f).coerceIn(0f, 1f)
                    syncLobbyStream()
                    result.success(lobbyStreamId != 0)
                }
                "status" -> {
                    result.success(
                        mapOf(
                            "loadedCount" to synchronized(loadedIds) { loadedIds.size },
                            "registeredCount" to soundIds.size,
                            "lobbyPlaying" to (lobbyStreamId != 0),
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }
        audioChannel = ch
    }

    override fun onPause() {
        gpu?.pause(true)
        soundPool?.autoPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        applyEdgeToEdgeImmersive()
        soundPool?.autoResume()
        gpu?.pause(false)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        audioChannel?.setMethodCallHandler(null)
        audioChannel = null
        lobbyStreamId = 0
        lobbyDesired = false
        soundPool?.release()
        soundPool = null
        soundIds.clear()
        synchronized(loadedIds) { loadedIds.clear() }
        gpu?.dispose()
        gpu = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
