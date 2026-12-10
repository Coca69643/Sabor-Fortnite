package com.sabor.royale

import android.media.AudioAttributes
import android.media.SoundPool
import android.os.Build
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var gpu: TimberGpuPlugin? = null
    private var pool: SoundPool? = null
    private val sounds = mutableMapOf<String, Int>()
    private val pendingFiles = mutableMapOf<Int, File>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        gpu = TimberGpuPlugin(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zerivolt/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "loadProfile" -> result.success(getPreferences(0).getString("profile", null))
                    "saveProfile" -> {
                        getPreferences(0).edit().putString("profile", call.arguments as String).apply()
                        result.success(null)
                    }
                    "prepareAudio" -> {
                        pool?.release()
                        sounds.clear()
                        pendingFiles.values.forEach { it.delete() }
                        pendingFiles.clear()
                        val entries = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        if (entries.isEmpty()) { result.success(null); return@setMethodCallHandler }
                        val soundPool = SoundPool.Builder().setMaxStreams(8)
                            .setAudioAttributes(AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_GAME)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build()
                        pool = soundPool
                        var remaining = entries.size
                        var replied = false
                        fun completed() {
                            remaining--
                            if (remaining == 0 && !replied) { replied = true; result.success(null) }
                        }
                        soundPool.setOnLoadCompleteListener { _, id, _ ->
                            pendingFiles.remove(id)?.delete()
                            completed()
                        }
                        entries.forEach { (name, data) ->
                            if (name is String && data is ByteArray) {
                                try {
                                    val file = File.createTempFile("zerivolt_", ".wav", cacheDir)
                                    file.writeBytes(data)
                                    val id = soundPool.load(file.absolutePath, 1)
                                    if (id != 0) { sounds[name] = id; pendingFiles[id] = file }
                                    else { file.delete(); completed() }
                                } catch (_: Exception) { completed() }
                            } else { completed() }
                        }
                    }
                    "playSound" -> {
                        val name = call.argument<String>("name")
                        val volume = (call.argument<Double>("volume") ?: .6).toFloat().coerceIn(0f, 1f)
                        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(.5f, 2f)
                        sounds[name]?.let { pool?.play(it, volume, volume, 1, 0, rate) }
                        result.success(null)
                    }
                    "pauseAudio" -> { pool?.autoPause(); result.success(null) }
                    "releaseAudio" -> { releaseSounds(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun immersive() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let {
                it.hide(WindowInsets.Type.statusBars() or WindowInsets.Type.navigationBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) immersive()
    }

    override fun onPause() { gpu?.pause(true); pool?.autoPause(); super.onPause() }
    override fun onResume() { super.onResume(); gpu?.pause(false) }
    private fun releaseSounds() {
        pool?.release(); pool = null; sounds.clear()
        pendingFiles.values.forEach { it.delete() }; pendingFiles.clear()
    }
    override fun onDestroy() { gpu?.dispose(); gpu = null; releaseSounds(); super.onDestroy() }
}
