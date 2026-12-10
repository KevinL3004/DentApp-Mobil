package com.dentapp.dentapp_mobile

import android.view.WindowManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity: lo exige local_auth (biometría) para mostrar su diálogo.
class MainActivity : FlutterFragmentActivity() {
    // Android 13+: la miniatura de "recientes" no muestra la agenda (§14.1-3). No bloquea las
    // capturas normales; en Android < 13 la capa de marca de Dart es best-effort.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 33) {
            setRecentsScreenshotEnabled(false)
        }
    }

    // Bloqueo de capturas (FLAG_SECURE) solo mientras hay pantallas con secretos
    // (clave del MFA y códigos de recuperación). Lo activa y desactiva Dart.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dentapp/pantalla_segura")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "activar" -> {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    "desactivar" -> {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
