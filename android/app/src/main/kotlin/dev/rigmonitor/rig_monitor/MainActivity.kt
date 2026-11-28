package dev.rigmonitor.rig_monitor

import android.os.Build
import android.os.Bundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import java.util.WeakHashMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            // Use the full panel, including beside the punch-hole camera.
            val attributes = window.attributes
            attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = attributes
        }
        preferHighestRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        preferHighestRefreshRate()
        window.decorView.post { boostFlutterSurfaces() }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) window.decorView.post { boostFlutterSurfaces() }
    }

    private var topRate = 0f
    private val boosted = WeakHashMap<SurfaceView, Boolean>()

    /**
     * Asks for the display's fastest mode at the current resolution (120 Hz on
     * phones that have it). Some vendors keep apps at 60 Hz unless the window
     * requests more.
     */
    private fun preferHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("DEPRECATION")
            val screen = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay)
                ?: return
            val current = screen.mode
            val best = screen.supportedModes
                .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            topRate = best.refreshRate
            if (Build.VERSION.SDK_INT >= 35) {
                // Adaptive refresh otherwise drops an untouched window to
                // 60 Hz to save power; the live graph moves every frame.
                try {
                    window.setFrameRatePowerSavingsBalanced(false)
                } catch (_: Throwable) {
                }
            }
            val attributes = window.attributes
            if (attributes.preferredDisplayModeId != best.modeId) {
                attributes.preferredDisplayModeId = best.modeId
                attributes.preferredRefreshRate = best.refreshRate
                window.attributes = attributes
            }
        } catch (_: Exception) {
            // Refresh rate is a preference only; never block startup on it.
        }
    }

    /**
     * With adaptive refresh (Android 15+, ColorOS/OxygenOS), the panel can sit
     * at 120 Hz while Flutter's SurfaceView is voted down to 60 fps as
     * "normal" content. Vote for the top rate on Flutter's own surface too.
     */
    private fun boostFlutterSurfaces() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || topRate <= 0f) return
        fun walk(view: View) {
            // The window's own vote paces the app's frame clock: an explicit
            // rate beats the "normal" category, which this phone maps to 60.
            if (Build.VERSION.SDK_INT >= 35) {
                try {
                    view.requestedFrameRate = topRate
                } catch (_: Throwable) {
                }
            }
            if (view is SurfaceView) boost(view)
            if (view is ViewGroup) for (i in 0 until view.childCount) walk(view.getChildAt(i))
        }
        try {
            walk(window.decorView)
        } catch (_: Exception) {
        }
    }

    private fun boost(view: SurfaceView) {
        voteFrameRate(view.holder.surface)
        if (boosted.put(view, true) == null) {
            view.holder.addCallback(object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) = voteFrameRate(holder.surface)
                override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) =
                    voteFrameRate(holder.surface)
                override fun surfaceDestroyed(holder: SurfaceHolder) {}
            })
        }
    }

    private fun voteFrameRate(surface: Surface?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || surface == null || !surface.isValid) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                surface.setFrameRate(
                    topRate,
                    Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
                    Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS,
                )
            } else {
                surface.setFrameRate(topRate, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)
            }
        } catch (_: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "rigmon/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "privateDirectory" -> result.success(noBackupFilesDir.absolutePath)
                "deviceName" -> {
                    val maker = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                    val model = Build.MODEL
                    result.success(if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model")
                }
                else -> result.notImplemented()
            }
        }

        // The phone sits beside the monitor: keep the screen on while monitoring.
        MethodChannel(messenger, "rigmon/screen").setMethodCallHandler { call, result ->
            if (call.method != "keepOn") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (call.arguments == true) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            result.success(null)
        }

        MethodChannel(messenger, "rigmon/protection").setMethodCallHandler { call, result ->
            if (call.method != "protect" && call.method != "unprotect") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val source = requireNotNull(call.arguments as? ByteArray)
                require(source.isNotEmpty() && source.size <= 1024 * 1024)
                val system = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                val alias = "rigmon-host-credentials"
                val key = system.getKey(alias, null) as? SecretKey ?: KeyGenerator
                    .getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                        init(KeyGenParameterSpec.Builder(alias,
                            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
                    }.generateKey()
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                if (call.method == "protect") {
                    cipher.init(Cipher.ENCRYPT_MODE, key)
                    val encrypted = cipher.doFinal(source)
                    result.success(cipher.iv + encrypted)
                } else {
                    require(source.size >= 28)
                    cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, source.copyOfRange(0, 12)))
                    result.success(cipher.doFinal(source, 12, source.size - 12))
                }
            } catch (_: Exception) {
                result.error("protection", "Android could not access the protected credential.", null)
            }
        }
    }
}
