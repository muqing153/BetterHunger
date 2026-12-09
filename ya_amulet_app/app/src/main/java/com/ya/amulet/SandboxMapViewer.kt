package com.ya.amulet

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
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

/* ============================================================
 * 沙盒地图：复刻游戏地图
 * 游戏把 C# 渲染的 MinimapTex(2048x2048) 贴到 mapload，再叠 MinimapFogTex 迷雾与图标。
 * 注入端把这几类数据降采样导出为像素/坐标文件，本页解析后合成渲染。
 * 文件：
 *   ya_minimap.txt  地形像素（H|YAMAP3|texW|texH|sw|sh|terrain|done|world ; R|y|hex... ; D|1）
 *   ya_fog.txt      迷雾（同上，kind=fog，每像素 2 位灰度）
 *   ya_player.txt   玩家（PX|wx|wz|mx|my|texW|texH|sw|sh|imgScale）
 *   ya_icons.txt    地标（I|type|name|mx|my）
 *   ya_miniprobe.txt 能力探测报告（反射+像素读取+坐标标定）
 * 旧 ya_tiles.txt 仍兼容（无纹理时回退，仅地形色块）。
 * ============================================================ */

object SandboxMapLoader {
    private const val BASE = "/sdcard/Android/data/com.tencent.dontstarve/files"
    private const val F_MINI = "ya_minimap.txt"
    private const val F_FOG = "ya_fog.txt"
    private const val F_PLAYER = "ya_player.txt"
    private const val F_ICONS = "ya_icons.txt"
    private const val F_PROBE = "ya_miniprobe.txt"
    private const val F_TILES = "ya_tiles.txt"
    private const val F_PROBE_OLD = "ya_mapprobe.txt"

    data class Marker(val worldX: Float, val worldZ: Float, val mx: Float, val my: Float)
    data class MapIcon(val type: String, val name: String, val mx: Float, val my: Float)

    data class MapData(
        val texW: Int,
        val texH: Int,
        val sampleW: Int,
        val sampleH: Int,
        val world: String,
        val done: Boolean,
        val legacy: Boolean,
        val terrain: IntArray?,          // ARGB，大小 sampleW*sampleH
        val fog: IntArray?,             // 0..255 灰度，大小 sampleW*sampleH
        val player: Marker?,
        val icons: List<MapIcon>,
        val rowsSeen: Int
    )

    private fun dir(ctx: android.content.Context): File = ctx.getExternalFilesDir(null) ?: ctx.filesDir

    /** 一次性把远端文件拉到 App 私有目录，返回本地目录。 */
    private fun pull(ctx: android.content.Context) {
        val d = dir(ctx)
        val names = listOf(F_MINI, F_FOG, F_PLAYER, F_ICONS, F_PROBE, F_TILES, F_PROBE_OLD)
        val sb = StringBuilder()
        for (n in names) {
            val dst = File(d, n)
            sb.append("cp -f '$BASE/$n' '${dst.absolutePath}' 2>/dev/null; ")
            sb.append("chmod 644 '${dst.absolutePath}' 2>/dev/null; ")
        }
        sb.append("echo OK")
        runCatching { Shell.exec(sb.toString()) }
    }

    fun loadProbe(ctx: android.content.Context): String {
        val d = dir(ctx)
        val f = File(d, F_PROBE).takeIf { it.exists() && it.length() > 0 }
            ?: File(d, F_PROBE_OLD).takeIf { it.exists() && it.length() > 0 }
            ?: return ""
        return runCatching { f.readText() }.getOrDefault("")
    }

    fun load(ctx: android.content.Context): MapData? {
        pull(ctx)
        val d = dir(ctx)
        parsePixelFile(File(d, F_MINI), "terrain")?.let { t ->
            val fog = parsePixelFile(File(d, F_FOG), "fog")?.pixels
            val player = parsePlayer(File(d, F_PLAYER))
            val icons = parseIcons(File(d, F_ICONS))
            // 若地形头里 texW 为 0，则用玩家文件补齐
            if (t.texW <= 0 && player != null) { /* texW 缺省由 toBitmap 兜底 */ }
            return MapData(
                texW = t.texW, texH = t.texH,
                sampleW = t.sampleW, sampleH = t.sampleH,
                world = t.world, done = t.done, legacy = false,
                terrain = t.pixels, fog = fog,
                player = player, icons = icons, rowsSeen = t.rowsSeen
            )
        }
        // 回退到旧瓦片数据
        return parseLegacyTiles(File(d, F_TILES))
    }

    private class PixelFile(
        val texW: Int, val texH: Int, val sampleW: Int, val sampleH: Int,
        val world: String, val done: Boolean, val rowsSeen: Int, val pixels: IntArray
    )

    /** 解析地形/迷雾像素文件（kind=terrain 每像素 6 位 hex；kind=fog 每像素 2 位灰度）。 */
    private fun parsePixelFile(file: File, wantKind: String): PixelFile? {
        if (!file.exists() || file.length() <= 0L) return null
        val text = runCatching { file.readText() }.getOrNull() ?: return null
        var texW = 0; var texH = 0; var sw = 0; var sh = 0
        var world = ""; var done = false; var kind = ""
        val rows = HashMap<Int, IntArray>()
        var seen = 0
        for (line in text.lineSequence()) {
            if (line.isEmpty()) continue
            val p = line.split('|')
            when (p.firstOrNull()) {
                "H" -> if (p.size >= 9 && p[1] == "YAMAP3") {
                    texW = p[2].toIntOrNull() ?: 0
                    texH = p[3].toIntOrNull() ?: 0
                    sw = p[4].toIntOrNull() ?: 0
                    sh = p[5].toIntOrNull() ?: 0
                    kind = p[6]
                    done = p[7] == "1"
                    world = p.getOrElse(8) { "" }
                }
                "R" -> if (p.size >= 3 && sw > 0) {
                    val y = p[1].toIntOrNull() ?: continue
                    if (y < 0 || y >= sh) continue
                    val hex = p[2]
                    val arr = IntArray(sw) {
                        if (wantKind == "fog") 0xFF151B20.toInt() else 0xFF151B20.toInt()
                    }
                    var i = 0
                    var x = 0
                    val step = if (wantKind == "fog") 2 else 6
                    while (x < sw && i + step <= hex.length) {
                        val v = hex.substring(i, i + step).toIntOrNull(16) ?: 0
                        arr[x] = if (wantKind == "fog") {
                            // 迷雾：只存灰度到 R 通道，alpha 满
                            val g = v and 0xFF
                            0xFF000000.toInt() or (g shl 16) or (g shl 8) or g
                        } else {
                            0xFF000000.toInt() or (v and 0xFFFFFF)
                        }
                        x++; i += step
                    }
                    rows[y] = arr
                    seen++
                }
                "D" -> done = true
            }
        }
        if (kind.isNotEmpty() && kind != wantKind) return null
        if (sw <= 0 || sh <= 0) return null
        val pixels = IntArray(sw * sh) { 0xFF151B20.toInt() }
        for ((y, arr) in rows) {
            val base = y * sw
            if (base < 0 || base + sw > pixels.size) continue
            System.arraycopy(arr, 0, pixels, base, sw)
        }
        if (seen == 0) return null
        return PixelFile(texW, texH, sw, sh, world, done, seen, pixels)
    }

    private fun parsePlayer(file: File): Marker? {
        if (!file.exists() || file.length() <= 0L) return null
        val text = runCatching { file.readText() }.getOrNull() ?: return null
        for (line in text.lineSequence()) {
            val p = line.split('|')
            if (p.firstOrNull() == "PX" && p.size >= 5) {
                val wx = p[1].toFloatOrNull() ?: 0f
                val wz = p[2].toFloatOrNull() ?: 0f
                val mx = p[3].toFloatOrNull() ?: 0f
                val my = p[4].toFloatOrNull() ?: 0f
                return Marker(wx, wz, mx, my)
            }
        }
        return null
    }

    private fun parseIcons(file: File): List<MapIcon> {
        if (!file.exists() || file.length() <= 0L) return emptyList()
        val text = runCatching { file.readText() }.getOrNull() ?: return emptyList()
        val out = ArrayList<MapIcon>()
        for (line in text.lineSequence()) {
            val p = line.split('|')
            if (p.firstOrNull() == "I" && p.size >= 5) {
                val type = p[1]
                val name = p[2]
                val mx = p[3].toFloatOrNull() ?: 0f
                val my = p[4].toFloatOrNull() ?: 0f
                out.add(MapIcon(type, name, mx, my))
            }
        }
        return out
    }

    /* ---------------- 旧瓦片回退 ---------------- */
    private fun parseLegacyTiles(file: File): MapData? {
        if (!file.exists() || file.length() <= 0L) return null
        val text = runCatching { file.readText() }.getOrNull() ?: return null
        var w = 0; var h = 0; var x0 = 0; var y0 = 0
        var done = false; var world = ""
        val types = HashMap<Int, String>()
        val rows = HashMap<Int, IntArray>()
        for (line in text.lineSequence()) {
            val p = line.split('|')
            when (p.firstOrNull()) {
                "H" -> if (p.size >= 8) {
                    w = p[2].toIntOrNull() ?: 0
                    h = p[3].toIntOrNull() ?: 0
                    x0 = p[4].toIntOrNull() ?: 0
                    y0 = p[5].toIntOrNull() ?: 0
                    done = p[7] == "1"
                    world = p.getOrElse(8) { "" }
                }
                "T" -> if (p.size >= 3) {
                    p[1].toIntOrNull()?.let { types[it] = p[2] }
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
        val pixels = IntArray(w * h) { 0xFF151B20.toInt() }
        for ((y, values) in rows) {
            val base = (y - y0) * w
            if (base < 0 || base + w > pixels.size) continue
            for (x in values.indices) pixels[base + x] = colorOf(values[x], types)
        }
        return MapData(
            texW = w, texH = h, sampleW = w, sampleH = h,
            world = world, done = done, legacy = true,
            terrain = pixels, fog = null, player = null, icons = emptyList(), rowsSeen = rows.size
        )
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

    /* ---------------- 合成渲染 ---------------- */
    fun toBitmap(d: MapData): Bitmap {
        val sw = d.sampleW
        val sh = d.sampleH
        val pixels = IntArray(sw * sh) { 0xFF151B20.toInt() }
        val src = d.terrain
        if (src != null) System.arraycopy(src, 0, pixels, 0, minOf(src.size, pixels.size))

        // 迷雾：把未探索区域压暗（假设 MinimapFogTex 白色=遮挡）
        val fog = d.fog
        if (fog != null && !d.legacy) {
            val n = minOf(fog.size, pixels.size)
            for (i in 0 until n) {
                val g = (fog[i] shr 16) and 0xFF
                val keep = 1f - (g / 255f) * 0.85f
                val p = pixels[i]
                val r = (((p shr 16) and 0xFF) * keep).toInt().coerceIn(0, 255)
                val gg = (((p shr 8) and 0xFF) * keep).toInt().coerceIn(0, 255)
                val b = ((p and 0xFF) * keep).toInt().coerceIn(0, 255)
                pixels[i] = (0xFF shl 24) or (r shl 16) or (gg shl 8) or b
            }
        }

        val bmp = Bitmap.createBitmap(sw, sh, Bitmap.Config.ARGB_8888)
        bmp.setPixels(pixels, 0, sw, 0, 0, sw, sh)

        if (!d.legacy) {
            val canvas = Canvas(bmp)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val dot = (minOf(sw, sh) / 90f).coerceAtLeast(1.5f)

            // 地标图标
            for (ic in d.icons) {
                val px = fixedToSample(ic.mx, d.texW, sw)
                val pyRaw = fixedToSample(ic.my, d.texH, sh)
                val py = sh - pyRaw
                if (px.isNaN() || py.isNaN()) continue
                if (px < 0f || py < 0f || px >= sw || py >= sh) continue
                paint.style = Paint.Style.FILL
                paint.color = iconColor(ic)
                canvas.drawCircle(px, py, dot, paint)
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 1f
                paint.color = 0xAA000000.toInt()
                canvas.drawCircle(px, py, dot, paint)
            }

            // 玩家位置（白圈 + 红心）
            d.player?.let { m ->
                val px = fixedToSample(m.mx, d.texW, sw)
                val pyRaw = fixedToSample(m.my, d.texH, sh)
                val py = sh - pyRaw
                if (!px.isNaN() && !py.isNaN() && px >= 0f && py >= 0f && px < sw && py < sh) {
                    val r = (minOf(sw, sh) / 55f).coerceAtLeast(2f)
                    paint.style = Paint.Style.FILL
                    paint.color = 0xFFFFFFFF.toInt()
                    canvas.drawCircle(px, py, r, paint)
                    paint.color = 0xFFE53935.toInt()
                    canvas.drawCircle(px, py, r * 0.6f, paint)
                }
            }
        }
        return bmp
    }

    /** WorldPos2MiniInt100 返回定点像素坐标（×100），映射到降采样像素。 */
    private fun fixedToSample(v: Float, tex: Int, sample: Int): Float {
        if (tex <= 0) return Float.NaN
        return (v / 100f) * sample.toFloat() / tex.toFloat()
    }

    private fun iconColor(ic: MapIcon): Int {
        val s = (ic.type + " " + ic.name).lowercase()
        return when {
            "portal" in s || "ark" in s || "传送" in s -> 0xFF9C5BD6.toInt()
            "boss" in s || "险" in s -> 0xFFD64545.toInt()
            "task" in s || "任务" in s || "quest" in s -> 0xFFE0A93B.toInt()
            "home" in s || "build" in s || "家" in s || "建" in s -> 0xFFE08A3B.toInt()
            "mark" in s || "flag" in s || "标记" in s -> 0xFF4FA3E0.toInt()
            else -> 0xFFF2C94C.toInt()
        }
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
                        bitmap = runCatching { SandboxMapLoader.toBitmap(d) }.getOrNull()
                        probe = p
                        message = ""
                    } else {
                        probe = p
                        message = if (p.isBlank()) {
                            "还没有地图数据：请先进入沙盒世界，等待游戏导出地图纹理。"
                        } else {
                            "已找到接口探测报告，但还没有地图数据（读取像素可能失败）："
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
            Text("沙盒地图（复刻游戏）", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        }
        Text(
            "进入沙盒世界后，注入端把游戏地图纹理、迷雾、玩家位置与地标导出，本页每 1.5 秒自动刷新并合成渲染，无需打开大地图。",
            style = MaterialTheme.typography.bodySmall
        )
        data?.let { d ->
            Text(
                (if (d.legacy) "瓦片回退 " else "游戏纹理 ") +
                    "${d.texW}×${d.texH} · 采样 ${d.sampleW}×${d.sampleH} · " +
                    (if (d.done) "已完成" else "更新中") +
                    " · 世界 " + d.world,
                style = MaterialTheme.typography.bodySmall
            )
            d.player?.let { m ->
                Text(
                    "玩家 世界(${fmt(m.worldX)}, ${fmt(m.worldZ)}) · 地图(${fmt(m.mx)}, ${fmt(m.my)})",
                    style = MaterialTheme.typography.bodySmall
                )
            }
            if (d.icons.isNotEmpty()) {
                val names = d.icons.map { it.name.ifBlank { it.type } }.distinct().take(20)
                Text("地标 ${d.icons.size} 个：" + names.joinToString("、"), style = MaterialTheme.typography.bodySmall)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(
                onClick = { scale = 1f; offset = Offset.Zero },
                enabled = bitmap != null
            ) { Text("复位") }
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
                            scaleY = scale,
                            translationX = offset.x,
                            translationY = offset.y
                        )
                )
            }
            Text(
                "1× 为整图适配；双指缩放、拖动查看。真实地形配色，暗区为未探索/迷雾。",
                style = MaterialTheme.typography.bodySmall
            )
        }
    }
}

private fun fmt(v: Float): String =
    if (v == v.toLong().toFloat()) v.toLong().toString() else String.format("%.1f", v)
