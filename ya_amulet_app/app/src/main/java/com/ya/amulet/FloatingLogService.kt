package com.ya.amulet

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.view.Display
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
 *
 * 多显示器说明：模拟器（如 MuMu）会把游戏/应用投到非默认显示器（例如 Display #3），
 * 而 Service 默认的 WindowManager 只作用于默认显示器（桌面 #0），导致悬浮窗只在桌面可见。
 * 因此这里遍历所有有效显示器，分别用该 Display 的 WindowManager 添加悬浮球/面板。
 */
class FloatingLogService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val balls = ArrayList<BallWin>()
    private val panels = ArrayList<PanelWin>()
    private val usedBallDisplay = HashSet<Int>()
    private val usedPanelDisplay = HashSet<Int>()
    private var pollRunning = false
    private var rebuildScheduled = false
    private val dm get() = getSystemService(DISPLAY_SERVICE) as DisplayManager
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) { scheduleRebuild() }
        override fun onDisplayRemoved(displayId: Int) { scheduleRebuild() }
        override fun onDisplayChanged(displayId: Int) {}
    }

    private class BallWin(val view: View, val wm: WindowManager, val lp: WindowManager.LayoutParams)
    private class PanelWin(
        val root: View,
        val wm: WindowManager,
        val lp: WindowManager.LayoutParams,
        val text: TextView,
        val scroll: ScrollView
    )

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        startFG()
        addBallAll()
        runCatching { dm.registerDisplayListener(displayListener, handler) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        pollRunning = false
        runCatching { dm.unregisterDisplayListener(displayListener) }
        removePanel()
        removeAllBalls()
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

    private fun dp(density: Float, v: Int): Int = (v * density).toInt()

    private fun overlayType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE

    private fun overlayFlags(): Int =
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN

    /** 当前所有可用显示器（含默认显示器）；失败时退回默认显示器。 */
    private fun activeDisplays(): List<Display> {
        val dm = getSystemService(DISPLAY_SERVICE) as DisplayManager
        val out = LinkedHashMap<Int, Display>()
        for (d in dm.displays) {
            runCatching { if (d.isValid) out[d.displayId] = d }
        }
        if (out.isEmpty()) {
            dm.getDisplay(Display.DEFAULT_DISPLAY)?.let { out[it.displayId] = it }
        }
        return out.values.toList()
    }

    /** 同一个实际显示器只保留一个悬浮窗；附加信息未就绪时异步再判一次。 */
    private fun claimDisplay(v: View, used: MutableSet<Int>, onDrop: () -> Unit): Boolean {
        val did = v.display?.displayId
        if (did != null) {
            if (!used.add(did)) {
                onDrop()
                return false
            }
            return true
        }
        handler.post {
            val d2 = v.display?.displayId
            if (d2 != null && !used.add(d2)) onDrop()
        }
        return true
    }

    private fun scheduleRebuild() {
        if (rebuildScheduled) return
        rebuildScheduled = true
        handler.postDelayed({
            rebuildScheduled = false
            rebuildAll()
        }, 250)
    }

    private fun rebuildAll() {
        // 显示器新增时只补加缺失的悬浮窗，不移除已有窗口，避免闪烁或丢失
        addBallAll()
        if (panels.isNotEmpty()) addPanelAll()
    }

    private fun removeAllBalls() {
        for (b in balls.toList()) runCatching { b.wm.removeView(b.view) }
        balls.clear()
        usedBallDisplay.clear()
    }

    private fun addBallAll() {
        var added = 0
        for (d in activeDisplays()) {
            val ok = runCatching { addBallOn(d) }.getOrDefault(false)
            if (ok) added++
        }
        if (added == 0) runCatching { addBallDefault() }
    }

    private fun addBallOn(display: Display): Boolean {
        val ctx = createDisplayContext(display)
        val wm = ctx.getSystemService(WINDOW_SERVICE) as WindowManager
        val dens = ctx.resources.displayMetrics.density.takeIf { it > 0f } ?: resources.displayMetrics.density
        return createBall(ctx, wm, dens)
    }

    private fun addBallDefault(): Boolean {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        return createBall(this, wm, resources.displayMetrics.density)
    }

    private fun createBall(ctx: Context, wm: WindowManager, dens: Float): Boolean {
        val tv = TextView(ctx).apply {
            text = "日志"
            setTextColor(Color.WHITE)
            textSize = 13f
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#CC3F51B5"))
                setStroke(dp(dens, 2), Color.parseColor("#88FFFFFF"))
            }
        }
        val p = WindowManager.LayoutParams(
            dp(dens, 58), dp(dens, 58),
            overlayType(), overlayFlags(),
            android.graphics.PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(dens, 120); y = dp(dens, 300)
        }
        var initX = 0; var initY = 0; var downX = 0f; var downY = 0f; var moved = false
        tv.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    initX = p.x; initY = p.y; downX = e.rawX; downY = e.rawY; moved = false; true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (e.rawX - downX).toInt(); val dy = (e.rawY - downY).toInt()
                    if (abs(dx) > dp(dens, 12) || abs(dy) > dp(dens, 12)) moved = true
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
        wm.addView(tv, p)
        val bw = BallWin(tv, wm, p)
        if (!claimDisplay(tv, usedBallDisplay) { runCatching { wm.removeView(tv) }; balls.remove(bw) }) return false
        balls.add(bw)
        return true
    }

    private fun togglePanel() {
        if (panels.isNotEmpty()) removePanel() else addPanelAll()
    }

    private fun addPanelAll() {
        var added = 0
        for (d in activeDisplays()) {
            val ok = runCatching { addPanelOn(d) }.getOrDefault(false)
            if (ok) added++
        }
        if (added == 0) runCatching { addPanelDefault() }
        if (panels.isNotEmpty()) startPoll()
    }

    private fun addPanelOn(display: Display): Boolean {
        val ctx = createDisplayContext(display)
        val wm = ctx.getSystemService(WINDOW_SERVICE) as WindowManager
        val dens = ctx.resources.displayMetrics.density.takeIf { it > 0f } ?: resources.displayMetrics.density
        return createPanel(ctx, wm, dens)
    }

    private fun addPanelDefault(): Boolean {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        return createPanel(this, wm, resources.displayMetrics.density)
    }

    private fun createPanel(ctx: Context, wm: WindowManager, dens: Float): Boolean {
        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                cornerRadius = dp(dens, 14).toFloat(); setColor(Color.parseColor("#E6000000"))
                setStroke(dp(dens, 1), Color.parseColor("#55FFFFFF"))
            }
            setPadding(dp(dens, 10), dp(dens, 8), dp(dens, 10), dp(dens, 8))
        }
        val title = TextView(ctx).apply {
            text = "模块日志"
            setTextColor(Color.WHITE); textSize = 15f
            setPadding(dp(dens, 4), dp(dens, 4), 0, dp(dens, 6))
        }
        val close = TextView(ctx).apply {
            text = " ✕ "; setTextColor(Color.parseColor("#FF8A80")); textSize = 16f
            setOnClickListener { removePanel() }
        }
        val header = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(title, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(close, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        val tv = TextView(ctx).apply {
            setTextColor(Color.parseColor("#CCE8E8E8")); textSize = 11f
            typeface = android.graphics.Typeface.MONOSPACE
            text = "加载中…"
        }
        val sv = ScrollView(ctx).apply { addView(tv) }
        root.addView(header, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        root.addView(sv, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        val p = WindowManager.LayoutParams(
            dp(dens, 340), dp(dens, 430),
            overlayType(), overlayFlags(),
            android.graphics.PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(dens, 20); y = dp(dens, 120)
        }
        wm.addView(root, p)
        val pw = PanelWin(root, wm, p, tv, sv)
        if (!claimDisplay(root, usedPanelDisplay) { runCatching { wm.removeView(root) }; panels.remove(pw) }) return false
        panels.add(pw)
        return true
    }

    private fun removePanel() {
        pollRunning = false
        for (pw in panels.toList()) runCatching { pw.wm.removeView(pw.root) }
        panels.clear()
        usedPanelDisplay.clear()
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
        for (pw in panels) {
            pw.text.text = txt
            pw.scroll.post { runCatching { pw.scroll.fullScroll(View.FOCUS_DOWN) } }
        }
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