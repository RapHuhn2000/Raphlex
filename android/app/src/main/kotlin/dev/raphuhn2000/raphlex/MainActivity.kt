package dev.raphuhn2000.raphlex

import android.app.PictureInPictureParams
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.provider.Settings
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Bildschirm teilen: Übertragen-Dialog und kleines Fenster (Bild-in-Bild). */
class MainActivity : FlutterActivity() {
    private var screen: MethodChannel? = null
    private var inPip = false
    private var stopped = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "raphlex/screen").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "cast" -> result.success(openCastSettings())
                    "pip" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
    }

    // Samsung u. a. haben statt der Android-Seite einen eigenen Auswahldialog.
    private fun openCastSettings(): Boolean =
        listOf(Settings.ACTION_CAST_SETTINGS, "com.samsung.wfd.LAUNCH_WFD_PICKER_DLG").any { action ->
            try {
                startActivity(Intent(action))
                true
            } catch (_: ActivityNotFoundException) {
                false
            } catch (_: SecurityException) {
                false
            }
        }

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) return false
        return try {
            enterPictureInPictureMode(
                PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()
            )
        } catch (_: IllegalStateException) {
            false
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        inPip = isInPictureInPictureMode
        screen?.invokeMethod("pipChanged", isInPictureInPictureMode)
        // Fenster weggewischt: je nach Gerät kommt onStop schon vorher.
        if (!isInPictureInPictureMode && stopped) screen?.invokeMethod("pipClosed", null)
    }

    override fun onStart() {
        super.onStart()
        stopped = false
    }

    override fun onStop() {
        super.onStop()
        stopped = true
        if (inPip) screen?.invokeMethod("pipClosed", null)
    }
}
