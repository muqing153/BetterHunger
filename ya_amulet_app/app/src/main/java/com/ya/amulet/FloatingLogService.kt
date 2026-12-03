package com.ya.amulet

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.app.NotificationCompat
import kotlin.math.abs

/**
 * 悬浮日志球：一个可拖动的圆形悬浮球，点击可开关“模块日志”面板。
 * 日志来源：root 读取 logcat(tag Unity) 中含 [YA 的模块日志行。
 */
class FloatingLogService : Service() {
    private lateinit var wm: WindowManager
    private val handler = Handler(Looper.getMainLooper())
    private var ball: View? = null
    private var ballParams: WindowManager.LayoutParams? = null
    private var panel: View? = null
    private var panelParams: WindowManager.LayoutParams? = null
    private var logText: TextView? = null
    private var logScroll: ScrollView? = null
    private var pollRunning = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        startFG()
        addBall()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        pollRunning = false
        removePanel()
        ball?.let { runCatching { wm.removeView(it) } }
        ball = null
        super.onDestroy()
    }

    private fun startFG() {
        val chId = "bh_float"
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(chId, "悬浮日志球", NotificationManager.IMPORTANCE_LOW))
        }
        val n: Notification = NotificationCompat.Builder(this, chId)
            .setContentTitle("BetterHunger")
            .setContentText("悬浮日志球运行中")
            .setSmallIcon(android.R.drawable.ic_menu_info_details)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1001, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1001, n)
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun addBall() {
        val tv = TextView(this).apply {
            text = "日志"
            setTextColor(Color.WHITE)
            textSize = 13f
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#CC3F51B5"))
                setStroke(dp(2), Color.parseColor("#88FFFFFF"))
            }
        }
        val p = WindowManager.LayoutParams(
            dp(58), dp(58),
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            android.graphics.PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(120); y = dp(300)
        }
        var initX = 0; var initY = 0; var downX = 0f; var downY = 0f; var moved = false
        tv.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    initX = p.x; initY = p.y; downX = e.rawX; downY = e.rawY; moved = false; true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (e.rawX - downX).toInt(); val dy = (e.rawY - downY).toInt()
                    if (abs(dx) > dp(12) || abs(dy) > dp(12)) moved = true
                    p.x = initX + dx; p.y = initY + dy
                    runCatching { wm.updateViewLayout(tv, p) }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) togglePanel()
                    true
                }
                else -> false
            }
        }
        runCatching { wm.addView(tv, p) }
        ball = tv; ballParams = p
    }

    private fun togglePanel() {
        if (panel != null) removePanel() else addPanel()
    }

    private fun addPanel() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat(); setColor(Color.parseColor("#E6000000"))
                setStroke(dp(1), Color.parseColor("#55FFFFFF"))
            }
            setPadding(dp(10), dp(8), dp(10), dp(8))
        }
        val title = TextView(this).apply {
            text = "模块日志"
            setTextColor(Color.WHITE); textSize = 15f
            setPadding(dp(4), dp(4), 0, dp(6))
        }
        val close = TextView(this).apply {
            text = " ✕ "; setTextColor(Color.parseColor("#FF8A80")); textSize = 16f
            setOnClickListener { removePanel() }
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(title, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(close, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        val tv = TextView(this).apply {
            setTextColor(Color.parseColor("#CCE8E8E8")); textSize = 11f
            typeface = android.graphics.Typeface.MONOSPACE
            text = "加载中…"
        }
        val sv = ScrollView(this).apply { addView(tv) }
        root.addView(header, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        root.addView(sv, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        val p = WindowManager.LayoutParams(
            dp(340), dp(430),
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            android.graphics.PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(20); y = dp(120)
        }
        runCatching { wm.addView(root, p) }
        panel = root; panelParams = p; logText = tv; logScroll = sv
        startPoll()
    }

    private fun removePanel() {
        pollRunning = false
        panel?.let { runCatching { wm.removeView(it) } }
        panel = null; logText = null; logScroll = null
    }

    private fun startPoll() {
        if (pollRunning) return
        pollRunning = true
        Thread {
            while (pollRunning) {
                val txt = runLog()
                handler.post { setLog(txt) }
                try { Thread.sleep(1500) } catch (e: InterruptedException) { break }
            }
        }.start()
    }

    private fun setLog(txt: String) {
        if (panel == null) return
        logText?.text = txt
        logScroll?.post { logScroll?.fullScroll(View.FOCUS_DOWN) }
    }

    private fun printLogsOn(): Boolean {
        val p = getSharedPreferences("betterhunger", MODE_PRIVATE)
        return p.getBoolean("print_logs", true)
    }

    private fun runLog(): String {
        if (!printLogsOn()) return "（日志打印已关闭，可在 BetterHunger 中开启）"
        return try {
            val p = ProcessBuilder("/system/bin/su", "-c", "logcat -d -v brief -t 800 -s Unity:V")
                .redirectErrorStream(true).start()
            val done = p.waitFor(4, java.util.concurrent.TimeUnit.SECONDS)
            val out = try { p.inputStream.bufferedReader().use { it.readText() } } catch (e: Exception) { "" }
            if (!done) p.destroyForcibly()
            val lines = out.lines().filter { it.contains("[YA") }
            if (lines.isEmpty()) "（暂无模块日志）" else lines.takeLast(120).joinToString("\n")
        } catch (e: Exception) {
            "读取日志失败: ${e.message}"
        }
    }
}
