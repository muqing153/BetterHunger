package com.ya.amulet

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/* ============ 沙盒地图：读取游戏按瓦片渐进导出的 ya_tiles.txt，数据渲染、自动刷新 ============ */

object SandboxMapLoader {
    private const val BASE = "/sdcard/Android/data/com.tencent.dontstarve/files"
    private const val SRC = "$BASE/ya_tiles.txt"
    private const val PROBE = "$BASE/ya_mapprobe.txt"

    data class MapData(
        val w: Int,
        val h: Int,
        val x0: Int,
        val y0: Int,
        val mode: String,
        val done: Boolean,
        val world: String,
        val strategy: String,
        val types: Map<Int, String>,
        val rows: Map<Int, IntArray>
    )

    fun load(ctx: android.content.Context): MapData? {
        val dir = ctx.getExternalFilesDir(null) ?: ctx.filesDir
        val dst = File(dir, "ya_tiles.txt")
        Shell.exec("cp -f '$SRC' '${dst.absolutePath}' 2>/dev/null; chmod 644 '${dst.absolutePath}' 2>/dev/null; echo OK")
        if (!dst.exists() || dst.length() <= 0L) return null
        return runCatching { parse(dst.readText()) }.getOrNull()
    }

    /** 接口探测报告：导出失败时可直接看到游戏里能用的瓦片 API。 */
    fun loadProbe(ctx: android.content.Context): String {
        val dir = ctx.getExternalFilesDir(null) ?: ctx.filesDir
        val dst = File(dir, "ya_mapprobe.txt")
        Shell.exec("cp -f '$PROBE' '${dst.absolutePath}' 2>/dev/null; chmod 644 '${dst.absolutePath}' 2>/dev/null; echo OK")
        return if (dst.exists()) runCatching { dst.readText() }.getOrDefault("") else ""
    }

    private fun parse(text: String): MapData? {
        var w = 0
        var h = 0
        var x0 = 0
        var y0 = 0
        var mode = "none"
        var done = false
        var world = ""
        var strategy = ""
        val types = HashMap<Int, String>()
        val rows = HashMap<Int, IntArray>()

        for (line in text.lineSequence()) {
            val p = line.split('|')
            when (p.firstOrNull()) {
                "H" -> if (p.size >= 10) {
                    w = p[2].toIntOrNull() ?: 0
                    h = p[3].toIntOrNull() ?: 0
                    x0 = p[4].toIntOrNull() ?: 0
                    y0 = p[5].toIntOrNull() ?: 0
                    mode = p[6]
                    done = p[7] == "1"
                    world = p[8]
                    strategy = p[9]
                }

                "T" -> if (p.size >= 3) {
                    val id = p[1].toIntOrNull()
                    if (id != null) types[id] = p[2]
                }

                "R" -> if (p.size >= 4 && w > 0) {
                    val y = p[1].toIntOrNull() ?: continue
                    val values = IntArray(w)
                    var idx = 0
                    for (pair in p[3].split(',')) {
                        val q = pair.split(':')
                        if (q.size != 2) continue
                        val id = q[0].toIntOrNull() ?: continue
                        val n = q[1].toIntOrNull() ?: continue
                        val take = minOf(n, (w - idx).coerceAtLeast(0))
                        repeat(take) { values[idx++] = id }
                        if (idx >= w) break
                    }
                    rows[y] = values
                }
            }
        }
        if (w <= 0 || h <= 0) return null
        return MapData(w, h, x0, y0, mode, done, world, strategy, types, rows)
    }

    private fun colorOf(id: Int, types: Map<Int, String>): Int {
        if (id == 0) return 0xFF151B20.toInt()
        val name = types[id]?.lowercase().orEmpty()
        return when {
            "ocean" in name || "water" in name || "sea" in name -> 0xFF2F5F8F.toInt()
            "sand" in name || "desert" in name || "beach" in name -> 0xFFC9A961.toInt()
            "swamp" in name || "marsh" in name || "mud" in name -> 0xFF60784A.toInt()
            "rock" in name || "stone" in name || "ruin" in name -> 0xFF777C85.toInt()
            "forest" in name || "grass" in name || "land" in name -> 0xFF4C8652.toInt()
            else -> {
                val hue = ((id * 67) % 360).toFloat()
                android.graphics.Color.HSVToColor(floatArrayOf(hue, 0.45f, 0.58f))
            }
        }
    }

    fun toBitmap(d: MapData): Bitmap {
        val pixels = IntArray(d.w * d.h) { 0xFF151B20.toInt() }
        for ((y, values) in d.rows) {
            val base = (y - d.y0) * d.w
            if (base < 0 || base + d.w > pixels.size) continue
            for (x in values.indices) pixels[base + x] = colorOf(values[x], d.types)
        }
        val bmp = Bitmap.createBitmap(d.w, d.h, Bitmap.Config.ARGB_8888)
        bmp.setPixels(pixels, 0, d.w, 0, 0, d.w, d.h)
        return bmp
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SandboxMapScreen(onBack: () -> Unit) {
    val ctx = LocalContext.current
    var data by remember { mutableStateOf<SandboxMapLoader.MapData?>(null) }
    var bitmap by remember { mutableStateOf<Bitmap?>(null) }
    var probe by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("正在读取沙盒地图…") }
    var scale by remember { mutableStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var flipV by remember { mutableStateOf(false) }

    DisposableEffect(Unit) {
        val handler = android.os.Handler(android.os.Looper.getMainLooper())
        val stopped = AtomicBoolean(false)
        val thread = Thread {
            while (!stopped.get()) {
                val d = runCatching { SandboxMapLoader.load(ctx) }.getOrNull()
                val p = runCatching { SandboxMapLoader.loadProbe(ctx) }.getOrDefault("")
                handler.post {
                    if (stopped.get()) return@post
                    if (d != null) {
                        data = d
                        bitmap = SandboxMapLoader.toBitmap(d)
                        message = ""
                    } else {
                        probe = p
                        message = if (p.isBlank()) {
                            "还没有地图数据：请先进入沙盒世界，等待游戏逐行导出瓦片。"
                        } else {
                            "已找到接口探测报告，但还没有瓦片数据："
                        }
                    }
                }
                Thread.sleep(1500)
            }
        }
        thread.isDaemon = true
        thread.start()
        onDispose { stopped.set(true) }
    }

    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = onBack) { Text("← 返回") }
            Text("沙盒地图（渐进加载）", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        }
        Text(
            "游戏进入沙盒世界后自动按瓦片逐行导出（含未探索区域），本页每 1.5 秒自动刷新，不需要打开大地图。",
            style = MaterialTheme.typography.bodySmall
        )
        data?.let { d ->
            Text(
                "${d.w}×${d.h} 瓦片 · 已导出 ${d.rows.size}/${d.h} 行 · " +
                    (if (d.done) "已完成" else "仍在加载") +
                    " · 世界 ${d.world} · 接口 ${d.strategy}",
                style = MaterialTheme.typography.bodySmall
            )
            val legend = d.types.entries.sortedBy { it.key }.take(24)
                .joinToString("  ") { "${it.key}=${it.value}" }
            if (legend.isNotBlank()) Text("图例：$legend", style = MaterialTheme.typography.bodySmall)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(
                onClick = { scale = 1f; offset = Offset.Zero },
                enabled = bitmap != null
            ) { Text("复位") }
            OutlinedButton(
                onClick = { flipV = !flipV },
                enabled = bitmap != null
            ) { Text(if (flipV) "上下已翻转" else "上下翻转") }
        }
        if (message.isNotBlank()) Text(message, style = MaterialTheme.typography.bodySmall)
        if (data == null && probe.isNotBlank()) {
            Text(probe.take(4000), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace)
        }
        bitmap?.let { b ->
            Box(
                Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
                    .background(Color(0xFF0F1418), RoundedCornerShape(12.dp))
                    .clipToBounds()
                    .pointerInput(Unit) {
                        detectTransformGestures { _, pan, zoom, _ ->
                            scale = (scale * zoom).coerceIn(1f, 12f)
                            offset += pan
                        }
                    }
            ) {
                Image(
                    bitmap = b.asImageBitmap(),
                    contentDescription = "sandbox world map",
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer(
                            scaleX = scale,
                            scaleY = if (flipV) -scale else scale,
                            translationX = offset.x,
                            translationY = offset.y
                        )
                )
            }
            Text(
                "1× 为整图适配；双指缩放、拖动查看。暗色块表示尚未导出/未知瓦片。",
                style = MaterialTheme.typography.bodySmall
            )
        }
    }
}
