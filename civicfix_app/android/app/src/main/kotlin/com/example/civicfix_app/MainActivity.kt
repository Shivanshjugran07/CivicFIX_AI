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
import android.util.Log
import java.util.Locale
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    companion object {
        const val TAG = "CivicFixAlerts"
        const val CHANNEL_ID = "civicfix_custom_alerts_v3"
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
                    val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        notificationManager?.getNotificationChannel(CHANNEL_ID)
                    } else null

                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "sound" to "stay_interstellar",
                            "configured" to true,
                            "resourceId" to soundResId,
                            "existsOnDevice" to (channel != null),
                            "soundUri" to (channel?.sound?.toString() ?: "none")
                        )
                    )
                }
                "getChannelInfo" -> {
                    val soundResId = resources.getIdentifier("stay_interstellar", "raw", packageName)
                    val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        notificationManager?.getNotificationChannel(CHANNEL_ID)
                    } else null
                    val notifsEnabled = notificationManager?.areNotificationsEnabled() ?: true

                    result.success(
                        mapOf(
                            "channelId" to CHANNEL_ID,
                            "channelName" to CHANNEL_NAME,
                            "sound" to "stay_interstellar",
                            "resourceId" to soundResId,
                            "existsOnDevice" to (channel != null),
                            "channelSoundUri" to (channel?.sound?.toString() ?: "none"),
                            "channelImportance" to (channel?.importance ?: -1),
                            "notificationsEnabled" to notifsEnabled,
                            "packageName" to packageName
                        )
                    )
                }
                "canPlaySound" -> {
                    val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager

                    val notifsEnabled = notificationManager?.areNotificationsEnabled() ?: true
                    val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && notificationManager != null) {
                        notificationManager.getNotificationChannel(CHANNEL_ID)
                    } else null
                    val channelImportance = channel?.importance ?: NotificationManager.IMPORTANCE_HIGH
                    val ringerMode = audioManager?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
                    val notifVolume = audioManager?.getStreamVolume(AudioManager.STREAM_NOTIFICATION) ?: 1
                    val ringVolume = audioManager?.getStreamVolume(AudioManager.STREAM_RING) ?: 1

                    var canPlay = true
                    var reason = "OK"

                    if (!notifsEnabled) {
                        canPlay = false
                        reason = "NOTIFICATIONS_DISABLED_FOR_APP"
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && channel != null && channelImportance < NotificationManager.IMPORTANCE_DEFAULT) {
                        canPlay = false
                        reason = "CHANNEL_IMPORTANCE_TOO_LOW_${channelImportance}"
                    } else if (ringerMode == AudioManager.RINGER_MODE_SILENT) {
                        canPlay = false
                        reason = "RINGER_MODE_SILENT"
                    } else if (ringerMode == AudioManager.RINGER_MODE_VIBRATE) {
                        canPlay = false
                        reason = "RINGER_MODE_VIBRATE"
                    } else if (notifVolume == 0 && ringVolume == 0) {
                        canPlay = false
                        reason = "STREAM_VOLUME_ZERO"
                    }

                    Log.d(TAG, "canPlaySound: canPlay=$canPlay, reason=$reason, ringerMode=$ringerMode, notifVol=$notifVolume, ringVol=$ringVolume")

                    result.success(
                        mapOf(
                            "canPlay" to canPlay,
                            "reason" to reason,
                            "notificationsEnabled" to notifsEnabled,
                            "channelImportance" to channelImportance,
                            "ringerMode" to ringerMode,
                            "notifVolume" to notifVolume,
                            "ringVolume" to ringVolume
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

            // Clean up obsolete/silent channels only if they exist on the device
            try {
                if (notificationManager.getNotificationChannel("civicfix_custom_alerts_v1") != null) {
                    notificationManager.deleteNotificationChannel("civicfix_custom_alerts_v1")
                }
                if (notificationManager.getNotificationChannel("civicfix_custom_alerts_v2") != null) {
                    notificationManager.deleteNotificationChannel("civicfix_custom_alerts_v2")
                }
                if (notificationManager.getNotificationChannel("civicfix_alerts_channel") != null) {
                    notificationManager.deleteNotificationChannel("civicfix_alerts_channel")
                }
                if (notificationManager.getNotificationChannel("fcm_fallback_notification_channel") != null) {
                    notificationManager.deleteNotificationChannel("fcm_fallback_notification_channel")
                }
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
            Log.i(TAG, "NotificationChannel $CHANNEL_ID initialized. soundResId=$soundResId, soundUri=$soundUri")
        }
    }
}
