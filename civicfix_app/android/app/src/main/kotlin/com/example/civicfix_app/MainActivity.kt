package com.example.civicfix_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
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
        const val CHANNEL_ID = "civicfix_custom_alerts_v2"
        const val CHANNEL_NAME = "CivicFix AI Alerts"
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
                    val soundResId = resources.getIdentifier("stay_interstellar", "raw", packageName)
                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "sound" to "stay_interstellar",
                            "configured" to true,
                            "resourceId" to soundResId
                        )
                    )
                }
                "getChannelInfo" -> {
                    val soundResId = resources.getIdentifier("stay_interstellar", "raw", packageName)
                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "sound" to "stay_interstellar",
                            "name" to CHANNEL_NAME,
                            "resourceId" to soundResId
                        )
                    )
                }
                "canPlaySound" -> {
                    val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager

                    if (notificationManager != null && !notificationManager.areNotificationsEnabled()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && notificationManager != null) {
                        val channel = notificationManager.getNotificationChannel(CHANNEL_ID)
                        if (channel != null && channel.importance < NotificationManager.IMPORTANCE_DEFAULT) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                    }

                    if (audioManager != null) {
                        val ringerMode = audioManager.ringerMode
                        if (ringerMode == AudioManager.RINGER_MODE_SILENT || ringerMode == AudioManager.RINGER_MODE_VIBRATE) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val notifVolume = audioManager.getStreamVolume(AudioManager.STREAM_NOTIFICATION)
                        if (notifVolume == 0) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                    }

                    result.success(true)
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
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            val shareIntent = Intent.createChooser(sendIntent, "Share Trip Progress").apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            context.startActivity(shareIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.message, null)
                        }
                    } else {
                        result.error("EMPTY_TEXT", "Share text cannot be empty", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Voice Guidance Platform Channel (TTS)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    if (text.isNotEmpty() && isTtsInitialized && tts != null) {
                        try {
                            tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "civicfix_nav_${System.currentTimeMillis()}")
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("TTS_ERROR", e.message, null)
                        }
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

            // Clean up obsolete/silent channels to ensure smooth migration
            try {
                notificationManager.deleteNotificationChannel("civicfix_custom_alerts_v1")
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
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "CivicFix AI complaint updates, assignments, and critical hazard alerts"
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
