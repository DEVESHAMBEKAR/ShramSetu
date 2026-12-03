package com.example.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/**
 * Delivery-partner style Android foreground service & SYSTEM_ALERT_WINDOW overlay
 * shown when a ShramSetu worker has an active order while the app is backgrounded.
 */
class WorkerActiveOrderOverlayService : Service() {

    companion object {
        const val CHANNEL_ID = "shramsetu_active_order_channel"
        const val NOTIFICATION_ID = 4401

        const val ACTION_UPDATE = "com.shramsetu.action.UPDATE_OVERLAY"
        const val ACTION_SHOW_BUBBLE = "com.shramsetu.action.SHOW_BUBBLE"
        const val ACTION_HIDE_BUBBLE = "com.shramsetu.action.HIDE_BUBBLE"
        const val ACTION_STOP = "com.shramsetu.action.STOP_OVERLAY"

        const val EXTRA_BOOKING_ID = "bookingId"
        const val EXTRA_SERVICE_NAME = "serviceName"
        const val EXTRA_CUSTOMER_NAME = "customerName"
        const val EXTRA_LOCATION = "location"
        const val EXTRA_STATUS_LABEL = "statusLabel"
        const val EXTRA_AMOUNT_TEXT = "amountText"
        const val EXTRA_SHOW_FLOATING = "showFloating"
    }

    private var windowManager: WindowManager? = null
    private var overlayView: View? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var isExpanded = false

    private var currentBookingId: String = ""
    private var currentServiceName: String = "Active Service"
    private var currentCustomerName: String = "Customer"
    private var currentLocation: String = "Service Location"
    private var currentStatusLabel: String = "ACTIVE ORDER"
    private var currentAmountText: String = ""
    private var shouldDrawFloating: Boolean = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                removeOverlayView()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_HIDE_BUBBLE -> {
                shouldDrawFloating = false
                removeOverlayView()
                return START_STICKY
            }
            ACTION_SHOW_BUBBLE -> {
                updatePayloadFromIntent(intent)
                shouldDrawFloating = true
                promoteForeground()
                renderOrUpdateOverlayWindow()
                return START_STICKY
            }
            else -> {
                updatePayloadFromIntent(intent)
                if (intent?.hasExtra(EXTRA_SHOW_FLOATING) == true) {
                    shouldDrawFloating = intent.getBooleanExtra(EXTRA_SHOW_FLOATING, false)
                }
                promoteForeground()
                if (shouldDrawFloating) {
                    renderOrUpdateOverlayWindow()
                } else {
                    removeOverlayView()
                }
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        removeOverlayView()
        super.onDestroy()
    }

    private fun updatePayloadFromIntent(intent: Intent?) {
        if (intent == null) return
        intent.getStringExtra(EXTRA_BOOKING_ID)?.let { if (it.isNotEmpty()) currentBookingId = it }
        intent.getStringExtra(EXTRA_SERVICE_NAME)?.let { if (it.isNotEmpty()) currentServiceName = it }
        intent.getStringExtra(EXTRA_CUSTOMER_NAME)?.let { if (it.isNotEmpty()) currentCustomerName = it }
        intent.getStringExtra(EXTRA_LOCATION)?.let { if (it.isNotEmpty()) currentLocation = it }
        intent.getStringExtra(EXTRA_STATUS_LABEL)?.let { if (it.isNotEmpty()) currentStatusLabel = it }
        intent.getStringExtra(EXTRA_AMOUNT_TEXT)?.let { currentAmountText = it }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Active Partner Orders",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Ongoing order controls while travelling or completing a job"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun promoteForeground() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_BOOKING_ID, currentBookingId)
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = PendingIntent.getActivity(this, 1001, launchIntent, pendingFlags)

        val title = "$currentStatusLabel • $currentServiceName"
        val subtitle = "$currentCustomerName • $currentLocation${if (currentAmountText.isNotEmpty()) " • $currentAmountText" else ""}"

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setContentTitle(title)
            .setContentText(subtitle)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setContentIntent(contentIntent)
            .setStyle(Notification.BigTextStyle().bigText(subtitle))
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()
    }

    private fun canDrawSystemOverlay(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }

    private fun renderOrUpdateOverlayWindow() {
        if (!canDrawSystemOverlay() || windowManager == null) return

        val prevX = layoutParams?.x ?: dp(12)
        val prevY = layoutParams?.y ?: dp(160)
        removeOverlayView()

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.END
            x = prevX
            y = prevY
        }
        layoutParams = params

        val view = if (isExpanded) buildExpandedCard(params) else buildCollapsedPill(params)
        overlayView = view
        try {
            windowManager?.addView(view, params)
        } catch (_: Exception) {
            overlayView = null
        }
    }

    private fun buildCollapsedPill(params: WindowManager.LayoutParams): View {
        val pill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(9), dp(12), dp(9))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#0D3557"))
                cornerRadius = dp(26).toFloat()
                setStroke(dp(2), Color.parseColor("#F58220"))
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                elevation = dp(8).toFloat()
            }
        }

        val pulseDot = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#22C55E"))
            }
        }
        pill.addView(pulseDot, LinearLayout.LayoutParams(dp(10), dp(10)).apply {
            marginEnd = dp(8)
        })

        val labelCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val titleView = TextView(this).apply {
            text = currentStatusLabel
            setTextColor(Color.parseColor("#FDBA74"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
        }
        val subView = TextView(this).apply {
            text = currentServiceName + if (currentAmountText.isNotEmpty()) " • $currentAmountText" else ""
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            maxWidth = dp(170)
        }
        labelCol.addView(titleView)
        labelCol.addView(subView)
        pill.addView(labelCol)

        attachDragAndClick(pill, params) {
            isExpanded = true
            renderOrUpdateOverlayWindow()
        }
        return pill
    }

    private fun buildExpandedCard(params: WindowManager.LayoutParams): View {
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(12), dp(14), dp(12))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#FFFFFF"))
                cornerRadius = dp(16).toFloat()
                setStroke(dp(2), Color.parseColor("#0D3557"))
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                elevation = dp(12).toFloat()
            }
        }
        val cardLp = LinearLayout.LayoutParams(dp(270), LinearLayout.LayoutParams.WRAP_CONTENT)
        card.layoutParams = cardLp

        // Header row
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#0D3557"))
                cornerRadius = dp(10).toFloat()
            }
        }
        val headerTitle = TextView(this).apply {
            text = "ShramSetu • $currentStatusLabel"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val collapseBtn = TextView(this).apply {
            text = "Collapse"
            setTextColor(Color.parseColor("#FDBA74"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(8), dp(2), dp(4), dp(2))
            setOnClickListener {
                isExpanded = false
                renderOrUpdateOverlayWindow()
            }
        }
        header.addView(headerTitle)
        header.addView(collapseBtn)
        card.addView(header, LinearLayout.LayoutParams(dp(242), LinearLayout.LayoutParams.WRAP_CONTENT))

        // Job Info
        val serviceTv = TextView(this).apply {
            text = currentServiceName
            setTextColor(Color.parseColor("#0D3557"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, dp(10), 0, dp(2))
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val customerTv = TextView(this).apply {
            text = "Customer: $currentCustomerName${if (currentAmountText.isNotEmpty()) "  •  $currentAmountText" else ""}"
            setTextColor(Color.parseColor("#334155"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val locTv = TextView(this).apply {
            text = currentLocation
            setTextColor(Color.parseColor("#64748B"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setPadding(0, dp(2), 0, dp(10))
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        }
        card.addView(serviceTv)
        card.addView(customerTv)
        card.addView(locTv)

        // Buttons row
        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val openAppBtn = TextView(this).apply {
            text = "Open Job"
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F58220"))
                cornerRadius = dp(8).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(8)
            }
            setOnClickListener { openAppAtBooking() }
        }
        val minimizeBtn = TextView(this).apply {
            text = "Bubble"
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#0D3557"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F1F5F9"))
                cornerRadius = dp(8).toFloat()
            }
            setOnClickListener {
                isExpanded = false
                renderOrUpdateOverlayWindow()
            }
        }
        btnRow.addView(openAppBtn)
        btnRow.addView(minimizeBtn)
        card.addView(btnRow, LinearLayout.LayoutParams(dp(242), LinearLayout.LayoutParams.WRAP_CONTENT))

        attachDragAndClick(header, params) {
            isExpanded = false
            renderOrUpdateOverlayWindow()
        }
        return card
    }

    private fun attachDragAndClick(
        target: View,
        params: WindowManager.LayoutParams,
        onTap: () -> Unit
    ) {
        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        var moved = false

        target.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (initialTouchX - event.rawX).toInt()
                    val dy = (event.rawY - initialTouchY).toInt()
                    if (abs(dx) > dp(4) || abs(dy) > dp(4)) {
                        moved = true
                    }
                    params.x = initialX + dx
                    params.y = initialY + dy
                    try {
                        windowManager?.updateViewLayout(overlayView, params)
                    } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        onTap()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun openAppAtBooking() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_BOOKING_ID, currentBookingId)
        }
        startActivity(launchIntent)
        shouldDrawFloating = false
        removeOverlayView()
    }

    private fun removeOverlayView() {
        val current = overlayView
        if (current != null) {
            try {
                windowManager?.removeView(current)
            } catch (_: Exception) {}
            overlayView = null
        }
    }
}
