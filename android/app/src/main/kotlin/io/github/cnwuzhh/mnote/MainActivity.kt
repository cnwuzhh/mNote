package io.github.cnwuzhh.mnote

import android.os.Bundle
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.ProxySelector
import java.net.URI

class MainActivity: FlutterActivity() {
    // mNote: the system (Wi-Fi) proxy for a URL, including PAC, as a Dart
    // proxy string ("DIRECT" or "PROXY host:port; ...").
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mnote/net").setMethodCallHandler { call, result ->
            if (call.method != "proxyFor") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val url = call.arguments as? String
            Thread {
                try {
                    val proxies = ProxySelector.getDefault()?.select(URI(url)) ?: emptyList()
                    val parts = proxies.mapNotNull { p ->
                        if (p.type() != Proxy.Type.HTTP) null
                        else (p.address() as? InetSocketAddress)?.let { "PROXY ${it.hostString}:${it.port}" }
                    }
                    val answer = if (parts.isEmpty()) "DIRECT" else parts.joinToString("; ")
                    runOnUiThread { result.success(answer) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("proxy", e.message, null) }
                }
            }.start()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == this.taskId) {
            this.finish()
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        }
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true
    }
}
