package com.hash.prism

import android.app.UiModeManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.activity.enableEdgeToEdge
import androidx.core.content.FileProvider
import com.google.android.gms.ads.identifier.AdvertisingIdClient
import com.hash.prism.pigeon.PrismAppIconHostApi
import com.hash.prism.pigeon.PrismShareHostApi
import com.hash.prism.pigeon.PrismWidgetHostApi
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal fun copyWallpaperCropFile(source: File, folder: File): File {
    folder.mkdirs()
    val destination = File.createTempFile("wallpaper_crop_", ".${source.extension.ifBlank { "jpg" }}", folder)
    return try {
        source.copyTo(destination, overwrite = true)
    } catch (error: Exception) {
        destination.delete()
        throw error
    }
}

internal fun launchNightMode(themeMode: Any?): Int? = when (themeMode) {
    "light" -> UiModeManager.MODE_NIGHT_NO
    "dark" -> UiModeManager.MODE_NIGHT_YES
    "system" -> UiModeManager.MODE_NIGHT_AUTO
    else -> null
}

internal fun updateLaunchNightMode(mode: Int, cache: File, legacyMode: Int?, applyMode: (Int) -> Unit) {
    val cachedMode = runCatching { cache.readText().toIntOrNull() }.getOrNull()
    if (cachedMode == mode) return
    val previousMode = cachedMode ?: legacyMode
    if (mode != UiModeManager.MODE_NIGHT_AUTO ||
        previousMode == UiModeManager.MODE_NIGHT_NO || previousMode == UiModeManager.MODE_NIGHT_YES
    ) {
        applyMode(mode)
    }
    runCatching { cache.writeText(mode.toString()) }
}

private const val ZERO_AD_ID = "00000000-0000-0000-0000-000000000000"

class MainActivity : FlutterFragmentActivity() {
    private var hapticsChannel: MethodChannel? = null
    private var quickSettingsChannel: MethodChannel? = null
    private var systemColorsChannel: MethodChannel? = null
    private var powerChannel: MethodChannel? = null
    private var trackingChannel: MethodChannel? = null
    private var launchThemeChannel: MethodChannel? = null
    private var wallpaperCropChannel: MethodChannel? = null
    private var sharedInboxChannel: MethodChannel? = null
    private var installReferrerChannel: MethodChannel? = null
    private var tiltChannel: EventChannel? = null
    private var tiltStream: PrismTiltStream? = null
    private var engine: FlutterEngine? = null
    private var retainedBackState: Boolean? = null
    private val flutterFragment get() = supportFragmentManager.fragments.firstNotNullOfOrNull { it as? FlutterFragment }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        // The restored FlutterFragment turned Back handling off. Dart does not send it again for a kept engine.
        retainedBackState?.let { flutterFragment?.setFrameworkHandlesBack(it) }
    }

    // The default fragment destroys even a provided engine when it detaches. onDestroy owns the engine instead.
    override fun createFlutterFragment(): FlutterFragment =
        super.createFlutterFragment().apply { requireArguments().putBoolean("destroy_engine_with_fragment", false) }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        engine?.let { return it }
        val retained = engineHandoff.take()
        retainedBackState = retained?.frameworkHandlesBack
        val shellArgs = FlutterShellArgs.fromIntent(intent).toArray()
        val provided = retained?.engine ?: FlutterEngine(context.applicationContext, shellArgs).apply {
            plugins.add(PrismMediaPlugin())
        }
        return provided.also { engine = it }
    }

    override fun onDestroy() {
        val frameworkHandlesBack = flutterFragment?.backCallbackState ?: false
        super.onDestroy()
        val engine = engine ?: return
        this.engine = null
        // A new wallpaper changes the system colours and Android relaunches this Activity. Give the
        // engine to the new Activity so Dart keeps running. Any other destroy (Back) ends it.
        engineHandoff.release(engine, keep = isChangingConfigurations && !isFinishing, frameworkHandlesBack)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val haptics = PrismHaptics(applicationContext)
        hapticsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/haptics").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    val type = PrismHapticType.fromWire(call.arguments)
                    if (type == null) result.error("INVALID_HAPTIC_TYPE", "Unknown haptic type", null)
                    else {
                        haptics.play(type)
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        }
        PrismAppIconHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, PrismAppIconHostApiImpl(applicationContext))
        PrismShareHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, PrismShareHostApiImpl(this))
        PrismWidgetHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, PrismWidgetHostApiImpl(applicationContext))
        val quickSettings = PrismQuickSettings(this)
        quickSettingsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/quick_settings").apply {
            setMethodCallHandler(quickSettings::handle)
        }
        val systemColors = PrismSystemColors(this)
        systemColorsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/system_colors").apply {
            setMethodCallHandler(systemColors::handle)
        }
        powerChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/power").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "lowPowerMode") {
                    result.success(getSystemService(PowerManager::class.java)?.isPowerSaveMode ?: false)
                } else {
                    result.notImplemented()
                }
            }
        }
        trackingChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/tracking").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "adIdAllowed") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // Play services reads the ad ID with blocking IPC, so read it off the main thread.
                Thread {
                    val allowed = runCatching {
                        val info = AdvertisingIdClient.getAdvertisingIdInfo(applicationContext)
                        !info.isLimitAdTrackingEnabled && !info.id.isNullOrBlank() && info.id != ZERO_AD_ID
                    }.getOrDefault(false)
                    runOnUiThread { result.success(allowed) }
                }.start()
            }
        }
        launchThemeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/launch_theme").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "setNightMode") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val mode = launchNightMode(call.arguments)
                if (mode == null) {
                    result.error("INVALID_THEME_MODE", "Expected system, light, or dark", null)
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val uiModeManager = getSystemService(UiModeManager::class.java)
                    if (uiModeManager == null) {
                        result.error("UNAVAILABLE", "UiModeManager is unavailable", null)
                        return@setMethodCallHandler
                    }
                    val legacyMode = getSharedPreferences("prism_launch_theme", MODE_PRIVATE).getInt("night_mode", -1)
                    updateLaunchNightMode(mode, File(noBackupFilesDir, "launch_night_mode"), legacyMode) {
                        uiModeManager.setApplicationNightMode(it)
                    }
                }
                result.success(null)
            }
            invokeMethod("ready", null)
        }
        tiltStream = PrismTiltStream(applicationContext).also { stream ->
            tiltChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/tilt").apply { setStreamHandler(stream) }
        }
        sharedInboxChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/shared_inbox").also {
            SharedInbox.register(this, it)
        }
        val installReferrer = PrismInstallReferrer(applicationContext)
        installReferrerChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/install_referrer").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "read") installReferrer.read(result) else result.notImplemented()
            }
        }
        wallpaperCropChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prism/wallpaper_crop").apply {
            setMethodCallHandler { call, result ->
                val path = call.arguments as? String
                if (call.method != "contentUri") {
                    result.notImplemented()
                } else if (path.isNullOrBlank()) {
                    result.error("INVALID_PATH", "A file path is required", null)
                } else {
                    Thread {
                        try {
                            val uri = cropContentUri(path)
                            runOnUiThread { result.success(uri) }
                        } catch (error: Exception) {
                            runOnUiThread { result.error("CROP_SOURCE_FAILED", error.message, null) }
                        }
                    }.start()
                }
            }
        }
    }

    /** The system cropper reads only content URIs. Copies [path] into the shared cache folder and returns its URI. */
    private fun cropContentUri(path: String): String {
        val source = File(path)
        val copy = copyWallpaperCropFile(source, File(cacheDir, "wallpaper_crop"))
        return FileProvider.getUriForFile(this, "$packageName.wallpaper_crop", copy).toString()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        PrismAppIconHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
        PrismShareHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
        PrismWidgetHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, null)
        hapticsChannel?.setMethodCallHandler(null)
        hapticsChannel = null
        quickSettingsChannel?.setMethodCallHandler(null)
        quickSettingsChannel = null
        systemColorsChannel?.setMethodCallHandler(null)
        systemColorsChannel = null
        powerChannel?.setMethodCallHandler(null)
        powerChannel = null
        trackingChannel?.setMethodCallHandler(null)
        trackingChannel = null
        launchThemeChannel?.setMethodCallHandler(null)
        launchThemeChannel = null
        tiltStream?.onCancel(null)
        tiltStream = null
        tiltChannel?.setStreamHandler(null)
        tiltChannel = null
        wallpaperCropChannel?.setMethodCallHandler(null)
        wallpaperCropChannel = null
        sharedInboxChannel?.setMethodCallHandler(null)
        sharedInboxChannel = null
        installReferrerChannel?.setMethodCallHandler(null)
        installReferrerChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        val engineHandoff = ConfigurationEngineHandoff<FlutterEngine>(
            destroy = { it.destroy() },
            post = { task -> Handler(Looper.getMainLooper()).post { task() } },
        )
    }
}
