package com.example.app

import android.Manifest
import android.accounts.AccountManager
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val REQ_PICK_GOOGLE_ACCOUNT = 9401
        private const val REQ_RECORD_AUDIO = 9402
    }

    private var overlayChannel: MethodChannel? = null
    private var notifChannel: MethodChannel? = null
    private var nativeAuthChannel: MethodChannel? = null
    private var voiceCallChannel: MethodChannel? = null
    private var pendingGoogleAccountResult: MethodChannel.Result? = null
    private var pendingMicPermissionResult: MethodChannel.Result? = null
    private var pendingLaunchBookingId: String? = null
    private var activeRingtone: Ringtone? = null
    private var activeToneGenerator: ToneGenerator? = null
    private val ringHandler = Handler(Looper.getMainLooper())
    private var ringRunnable: Runnable? = null

    override fun onDestroy() {
        stopRingtoneInternal()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureBookingIntent(intent)
        ensureDeviceNotificationChannels()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureBookingIntent(intent)
        val bookingId = pendingLaunchBookingId
        if (!bookingId.isNullOrEmpty()) {
            overlayChannel?.invokeMethod("onOverlayBookingTapped", mapOf("bookingId" to bookingId))
        }
    }

    private fun captureBookingIntent(intent: Intent?) {
        val bid = intent?.getStringExtra(WorkerActiveOrderOverlayService.EXTRA_BOOKING_ID)
        if (!bid.isNullOrEmpty()) {
            pendingLaunchBookingId = bid
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        overlayChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shramsetu/worker_overlay"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "canDrawOverlays" -> {
                        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            Settings.canDrawOverlays(this)
                        } else {
                            true
                        }
                        result.success(granted)
                    }
                    "requestOverlayPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    "showOverlay" -> {
                        val bookingId = call.argument<String>("bookingId") ?: ""
                        val serviceName = call.argument<String>("serviceName") ?: "Active Service"
                        val customerName = call.argument<String>("customerName") ?: "Customer"
                        val location = call.argument<String>("location") ?: "Service Location"
                        val statusLabel = call.argument<String>("statusLabel") ?: "ACTIVE ORDER"
                        val amountText = call.argument<String>("amountText") ?: ""
                        val showFloating = call.argument<Boolean>("showFloating") ?: true

                        val serviceIntent = Intent(this, WorkerActiveOrderOverlayService::class.java).apply {
                            action = if (showFloating) {
                                WorkerActiveOrderOverlayService.ACTION_SHOW_BUBBLE
                            } else {
                                WorkerActiveOrderOverlayService.ACTION_UPDATE
                            }
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_BOOKING_ID, bookingId)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_SERVICE_NAME, serviceName)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_CUSTOMER_NAME, customerName)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_LOCATION, location)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_STATUS_LABEL, statusLabel)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_AMOUNT_TEXT, amountText)
                            putExtra(WorkerActiveOrderOverlayService.EXTRA_SHOW_FLOATING, showFloating)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    }
                    "hideFloatingWindow" -> {
                        val serviceIntent = Intent(this, WorkerActiveOrderOverlayService::class.java).apply {
                            action = WorkerActiveOrderOverlayService.ACTION_HIDE_BUBBLE
                        }
                        startService(serviceIntent)
                        result.success(true)
                    }
                    "stopOverlay" -> {
                        val serviceIntent = Intent(this, WorkerActiveOrderOverlayService::class.java).apply {
                            action = WorkerActiveOrderOverlayService.ACTION_STOP
                        }
                        startService(serviceIntent)
                        result.success(true)
                    }
                    "getLaunchBookingId" -> {
                        val id = pendingLaunchBookingId
                        pendingLaunchBookingId = null
                        result.success(id)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        notifChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shramsetu/device_notifications"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "showPhoneNotification" -> {
                        val title = call.argument<String>("title") ?: "ShramSetu Update"
                        val body = call.argument<String>("body") ?: ""
                        val bookingId = call.argument<String>("bookingId") ?: ""
                        val channelId = call.argument<String>("channelId") ?: "shramsetu_booking_updates"
                        postPhoneSystemNotification(title, body, bookingId, channelId)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        nativeAuthChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shramsetu/native_auth"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickGoogleAccount" -> {
                        if (pendingGoogleAccountResult != null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        try {
                            @Suppress("DEPRECATION")
                            val chooserIntent = AccountManager.newChooseAccountIntent(
                                null,
                                null,
                                arrayOf("com.google"),
                                false,
                                "Select your Google account to continue to ShramSetu",
                                null,
                                null,
                                null
                            )
                            pendingGoogleAccountResult = result
                            startActivityForResult(chooserIntent, REQ_PICK_GOOGLE_ACCOUNT)
                        } catch (_: ActivityNotFoundException) {
                            pendingGoogleAccountResult = null
                            result.success(null)
                        } catch (_: Exception) {
                            pendingGoogleAccountResult = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }

        voiceCallChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shramsetu/voice_call"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasMicrophonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.RECORD_AUDIO
                        ) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                    "ensureMicrophonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.RECORD_AUDIO
                        ) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else if (pendingMicPermissionResult != null) {
                            result.success(false)
                        } else {
                            pendingMicPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_RECORD_AUDIO
                            )
                        }
                    }
                    "setSpeakerphone" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        try {
                            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                            @Suppress("DEPRECATION")
                            audioManager.isSpeakerphoneOn = enabled
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "startOutgoingRingback" -> {
                        startOutgoingRingbackInternal()
                        result.success(true)
                    }
                    "startIncomingRingtone" -> {
                        startIncomingRingtoneInternal()
                        result.success(true)
                    }
                    "stopRingtone" -> {
                        stopRingtoneInternal()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_RECORD_AUDIO) {
            val callback = pendingMicPermissionResult
            pendingMicPermissionResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            callback?.success(granted)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_GOOGLE_ACCOUNT) {
            val callback = pendingGoogleAccountResult
            pendingGoogleAccountResult = null
            if (resultCode == Activity.RESULT_OK) {
                val accountName = data?.getStringExtra(AccountManager.KEY_ACCOUNT_NAME)?.trim()
                callback?.success(if (accountName.isNullOrEmpty()) null else accountName)
            } else {
                callback?.success("__CANCELLED__")
            }
        }
    }

    private fun ensureDeviceNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel("shramsetu_booking_updates") == null) {
                val updatesChannel = NotificationChannel(
                    "shramsetu_booking_updates",
                    "Order, Approval & Dispatch Alerts",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Real-time phone alerts for account approval, bookings, worker dispatch, and payments"
                    enableVibration(true)
                }
                nm.createNotificationChannel(updatesChannel)
            }
        }
    }

    private fun postPhoneSystemNotification(
        title: String,
        body: String,
        bookingId: String,
        channelId: String
    ) {
        ensureDeviceNotificationChannels()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (bookingId.isNotEmpty()) {
                putExtra(WorkerActiveOrderOverlayService.EXTRA_BOOKING_ID, bookingId)
            }
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pending = PendingIntent.getActivity(this, (System.currentTimeMillis() % 100000).toInt(), launchIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }

        val notif = builder
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .build()

        nm.notify((System.currentTimeMillis() and 0x7FFFFFFF).toInt(), notif)
    }

    private fun startOutgoingRingbackInternal() {
        stopRingtoneInternal()
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            val tg = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 72)
            activeToneGenerator = tg
            val runnable = object : Runnable {
                override fun run() {
                    try {
                        activeToneGenerator?.startTone(ToneGenerator.TONE_SUP_RINGTONE, 1100)
                        ringHandler.postDelayed(this, 2800)
                    } catch (_: Exception) {}
                }
            }
            ringRunnable = runnable
            ringHandler.post(runnable)
        } catch (_: Exception) {}
    }

    private fun startIncomingRingtoneInternal() {
        stopRingtoneInternal()
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val rt = if (uri != null) RingtoneManager.getRingtone(applicationContext, uri) else null
            if (rt != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    rt.isLooping = true
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    rt.audioAttributes = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                }
                rt.play()
                activeRingtone = rt
            } else {
                // Fallback audible ring via ToneGenerator
                val tg = ToneGenerator(AudioManager.STREAM_RING, 85)
                activeToneGenerator = tg
                val runnable = object : Runnable {
                    override fun run() {
                        try {
                            activeToneGenerator?.startTone(ToneGenerator.TONE_SUP_RINGTONE, 1200)
                            ringHandler.postDelayed(this, 2500)
                        } catch (_: Exception) {}
                    }
                }
                ringRunnable = runnable
                ringHandler.post(runnable)
            }
            startRingVibration()
        } catch (_: Exception) {}
    }

    @Suppress("DEPRECATION")
    private fun startRingVibration() {
        try {
            val pattern = longArrayOf(0, 500, 700)
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator
            } else {
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                vibrator.vibrate(pattern, 0)
            }
        } catch (_: Exception) {}
    }

    @Suppress("DEPRECATION")
    private fun stopRingtoneInternal() {
        try {
            ringRunnable?.let { ringHandler.removeCallbacks(it) }
            ringRunnable = null
        } catch (_: Exception) {}
        try {
            activeRingtone?.stop()
            activeRingtone = null
        } catch (_: Exception) {}
        try {
            activeToneGenerator?.stopTone()
            activeToneGenerator?.release()
            activeToneGenerator = null
        } catch (_: Exception) {}
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator
            } else {
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            vibrator.cancel()
        } catch (_: Exception) {}
    }
}
