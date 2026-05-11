package com.example.aelyx_ev_charging

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // Channel used to forward deep link intents to Flutter/Dart
    private val CHANNEL = "com.aelyx.app/deeplink"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Handle the intent that launched this activity (cold start with deep link)
        // The app_links plugin handles this automatically, but we surface it
        // via the method channel as well for robustness.
        handleIncomingIntent(intent)
    }

    /**
     * Called when the activity is already running and receives a new intent
     * (e.g., MetaMask fires aelyx://wc after the user approves the session).
     *
     * With android:launchMode="singleTask", Android will NOT create a new
     * Activity instance — it will call onNewIntent() on the existing one.
     * We MUST call setIntent() and then forward the URI to Flutter so that
     * the app_links plugin's uriLinkStream emits the new URI.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Replace the old intent so getInitialLink() reflects the new URI
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val data = intent?.data ?: return
        val uri = data.toString()
        android.util.Log.d("AelyxDeepLink", "Received deep link: $uri")

        // Forward to Flutter via method channel if the engine is running
        flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
            MethodChannel(messenger, CHANNEL).invokeMethod("onDeepLink", uri)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Register method channel handler — Dart can call native methods here
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> {
                        result.success(intent?.data?.toString())
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
