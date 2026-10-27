package com.example.civicfix_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.speech.tts.TextToSpeech
import java.util.Locale
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    companion object {
        const val CHANNEL_ID = "civicfix_custom_alerts_v1"
        const val METHOD_CHANNEL = "com.example.civicfix_app/notifications"
        const val EMERGENCY_CHANNEL = "com.example.civicfix_app/emergency_safety"
        const val VOICE_CHANNEL = "com.example.civicfix_app/voice_guidance"
    }

    private var tts: TextToSpeech? = null
    private var isTtsInitialized = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setupNotificationChannel()
        try {
            tts = TextToSpeech(this, this)
        } catch (_: Exception) {}
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            try {
                tts?.language = Locale.getDefault()
                isTtsInitialized = true
            } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        try {
            tts?.stop()
            tts?.shutdown()
            tts = null
        } catch (_: Exception) {}
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Notifications Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setupNotificationChannel" -> {
                    setupNotificationChannel()
                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "sound" to "stay_interstellar",
                            "configured" to true
                        )
                    )
                }
                "getChannelInfo" -> {
                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "sound" to "stay_interstellar",
                            "name" to "CivicFix AI Alerts"
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }

        // Emergency & Safety Platform Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, EMERGENCY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "dialPhoneNumber" -> {
                    val number = call.argument<String>("phoneNumber") ?: ""
                    if (number.isNotEmpty()) {
                        try {
                            val intent = Intent(Intent.ACTION_DIAL).apply {
                                data = Uri.parse("tel:$number")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            context.startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("DIAL_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_NUMBER", "Phone number cannot be empty", null)
                    }
                }
                "shareTripText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val subject = call.argument<String>("subject") ?: "My CivicFix Trip Progress"
                    if (text.isNotEmpty()) {
                        try {
                            val sendIntent = Intent().apply {
                                action = Intent.ACTION_SEND
                                putExtra(Intent.EXTRA_TEXT, text)
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                                type = "text/plain"
                            }
                            val shareIntent = Intent.createChooser(sendIntent, "Share Trip with Trusted Contact").apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            context.startActivity(shareIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_TEXT", "Share text cannot be empty", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Voice Guidance Platform Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    if (isTtsInitialized && tts != null && text.isNotEmpty()) {
                        val utteranceId = "civicfix_nav_${System.currentTimeMillis()}"
                        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "stop" -> {
                    try {
                        tts?.stop()
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "isAvailable" -> {
                    result.success(isTtsInitialized)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setupNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            // Clean up obsolete/default channels without custom sound to prevent fallbacks
            try {
                notificationManager.deleteNotificationChannel("civicfix_alerts_channel")
                notificationManager.deleteNotificationChannel("fcm_fallback_notification_channel")
            } catch (_: Exception) {}

            val soundResId = resources.getIdentifier("stay_interstellar", "raw", packageName)
            val soundUri: Uri = if (soundResId != 0) {
                Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://${packageName}/$soundResId")
            } else {
                android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION)
            }

            val audioAttributes = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .build()

            val channel = NotificationChannel(
                CHANNEL_ID,
                "CivicFix AI Alerts",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "CivicFix complaint updates, assignments, and alerts"
                setSound(soundUri, audioAttributes)
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 250, 150, 250)
                enableLights(true)
                setShowBadge(true)
            }

            notificationManager.createNotificationChannel(channel)
        }
    }
}
