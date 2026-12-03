package com.ya.amulet

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.InputDevice
import androidx.activity.ComponentActivity
import java.io.File
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import org.json.JSONObject

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppCtx.ctx = applicationContext
        setContent {
            MaterialTheme(colorScheme = lightColorScheme()) {
                AppRoot()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        FloatBall.maybeStartOnResume(this)
    }
}

/* ===================== 模块注册表 ===================== */
data class ModuleInfo(val id: String, val title: String, val desc: String)

object Modules {
    val list: List<ModuleInfo> = listOf(
        ModuleInfo("amulet_charge", "魔光护符自动充能", "耐久低于设定百分比时，自动消耗噩梦燃料为其充能"),
        ModuleInfo("autopath", "自动寻路", "在大地图上鼠标右键点击某点，角色自动寻路移动并绘制路线；仅检测鼠标右键，触屏不移动"),
        ModuleInfo("sandbox_map", "沙盒地图加载", "进入沙盒世界后按瓦片渐进导出地图（含未探索区域），App 内实时查看"),
        ModuleInfo("lua_modules", "Lua 模块", "导入/导出 .lua 模块脚本，启用后随注入加载（非配置清单）")
    )
}

/* ===================== 设置状态（集中存储） ===================== */
class SettingsStore(private val prefs: android.content.SharedPreferences) {
    var chargeEnabled by mutableStateOf(prefs.getBoolean("charge_enabled", true))
    var threshold by mutableIntStateOf(prefs.getInt("threshold", 50))
    var count by mutableIntStateOf(prefs.getInt("count", 1))
    var pathEnabled by mutableStateOf(prefs.getBoolean("path_enabled", true))
    var printLogs by mutableStateOf(prefs.getBoolean("print_logs", true))
    var floatBall by mutableStateOf(prefs.getBoolean("float_ball", false))
    var rootOk by mutableStateOf<Boolean?>(null)
    var injectFresh by mutableStateOf<Boolean?>(null)
    var mapEnabled by mutableStateOf(prefs.getBoolean("map_enabled", true))

    fun save() {
        prefs.edit()
            .putBoolean("charge_enabled", chargeEnabled)
            .putInt("threshold", threshold)
            .putInt("count", count)
            .putBoolean("path_enabled", pathEnabled)
            .putBoolean("print_logs", printLogs)
            .putBoolean("float_ball", floatBall)
            .putBoolean("map_enabled", mapEnabled)
            .apply()
    }

    fun moduleEnabled(id: String): Boolean = when (id) {
        "amulet_charge" -> chargeEnabled
        "autopath" -> pathEnabled
        "sandbox_map" -> mapEnabled
        "lua_modules" -> true
        else -> true
    }
}

/* ===================== Lua 模块导入/导出（模块脚本，不是配置清单） ===================== */
data class LuaModule(
    val id: String,
    val name: String,
    val enabled: Boolean,
    val size: Long,
    val modified: Long
)

object ModuleIO {
    private const val PREF = "lua_modules"
    private const val DIR = "lua_modules"

    private fun dir(ctx: android.content.Context): File {
        val d = File(ctx.filesDir, DIR)
        if (!d.exists()) d.mkdirs()
        return d
    }

    private fun prefs(ctx: android.content.Context) =
        ctx.getSharedPreferences(PREF, android.content.Context.MODE_PRIVATE)

    fun sanitizeModuleId(name: String): String {
        var id = name.trim()
        if (id.lowercase().endsWith(".lua")) id = id.dropLast(4)
        id = id.replace(Regex("[^A-Za-z0-9_.-]"), "_").trim('_', '.', '-')
        if (id.isBlank()) id = "module"
        if (id[0].isDigit()) id = "m_$id"
        return id.take(48)
    }

    fun readName(ctx: android.content.Context, uri: Uri): String? = try {
        ctx.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (c.moveToFirst() && i >= 0) c.getString(i) else null
        }
    } catch (_: Exception) { null }

    fun list(ctx: android.content.Context): List<LuaModule> {
        val p = prefs(ctx)
        return p.all.mapNotNull { (id, raw) ->
            val f = File(dir(ctx), "$id.lua")
            if (!f.exists()) return@mapNotNull null
            runCatching {
                val o = JSONObject(raw.toString())
                LuaModule(
                    id = id,
                    name = o.optString("name", id),
                    enabled = o.optBoolean("enabled", true),
                    size = f.length(),
                    modified = f.lastModified()
                )
            }.getOrNull()
        }.sortedBy { it.name.lowercase() }
    }

    private fun saveMeta(ctx: android.content.Context, m: LuaModule) {
        val o = JSONObject()
            .put("name", m.name)
            .put("enabled", m.enabled)
        prefs(ctx).edit().putString(m.id, o.toString()).apply()
    }

    fun import(ctx: android.content.Context, uri: Uri): LuaModule? {
        val text = try {
            ctx.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
        } catch (_: Exception) { null } ?: return null
        val display = readName(ctx, uri) ?: uri.lastPathSegment ?: "module"
        val base = sanitizeModuleId(display)
        var id = base
        var n = 2
        while (File(dir(ctx), "$id.lua").exists()) {
            id = "${base}_$n"
            n++
        }
        val f = File(dir(ctx), "$id.lua")
        f.writeText(text)
        val m = LuaModule(id, display, true, f.length(), f.lastModified())
        saveMeta(ctx, m)
        return m
    }

    fun source(ctx: android.content.Context, id: String): String? = try {
        File(dir(ctx), "$id.lua").readText()
    } catch (_: Exception) { null }

    fun setEnabled(ctx: android.content.Context, id: String, enabled: Boolean) {
        val old = list(ctx).firstOrNull { it.id == id } ?: return
        saveMeta(ctx, old.copy(enabled = enabled))
    }

    fun remove(ctx: android.content.Context, id: String) {
        prefs(ctx).edit().remove(id).apply()
        runCatching { File(dir(ctx), "$id.lua").delete() }
        runCatching { File(ctx.cacheDir, "yamod_$id.lua").delete() }
    }

    fun exportText(ctx: android.content.Context, modules: List<LuaModule>): String =
        modules.joinToString("\n\n") { m ->
            "-- module: ${m.name} (id=${m.id})\n${source(ctx, m.id).orEmpty()}"
        }
}


/* ===================== 根界面 ===================== */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppRoot() {
    val ctx = LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("betterhunger", android.content.Context.MODE_PRIVATE) }
    val store = remember { SettingsStore(prefs) }
    var selectedId by remember { mutableStateOf<String?>(null) }
    var applying by remember { mutableStateOf(false) }
    var luaModules by remember { mutableStateOf(ModuleIO.list(ctx)) }
    val snackbarHostState = remember { SnackbarHostState() }
    var message by remember { mutableStateOf<String?>(null) }

    fun reloadModules() { luaModules = ModuleIO.list(ctx) }

    fun syncModules() {
        val c = ctx.applicationContext
        Thread {
            if (!Shell.writeModules(c, ModuleIO.list(c))) {
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    message = "模块同步失败（需 ROOT）"
                }
            }
        }.start()
    }

    LaunchedEffect(Unit) {
        Thread {
            val root = Shell.isRoot()
            val c = Shell.readConfig()
            val p = Shell.readAutoPath()
            val l = Shell.readLogFlag()
            val fresh = Shell.isInjectFresh(ctx)
            val mp = Shell.readMapFlag()
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                store.rootOk = root
                if (c != null) { store.threshold = c[0]; store.count = c[1]; store.chargeEnabled = c[2] == 1 }
                if (p != null) store.pathEnabled = p
                if (l != null) store.printLogs = l
                if (mp != null) store.mapEnabled = mp
                store.injectFresh = fresh
                store.save()
            }
        }.start()
    }

    LaunchedEffect(message) {
        message?.let {
            snackbarHostState.showSnackbar(it)
            message = null
        }
    }

    fun doForceInject() {
        if (applying) return
        applying = true
        val c = ctx.applicationContext
        Thread {
            val synced = Shell.writeModules(c, ModuleIO.list(c))
            val ok = Shell.installInject(c)
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                applying = false
                if (ok) {
                    store.injectFresh = true
                    if (!synced) message = "注入成功，但模块同步失败"
                } else message = "注入失败（需 ROOT）"
            }
        }.start()
    }

    fun doRestore() {
        if (applying) return
        applying = true
        val c = ctx.applicationContext
        Thread {
            val ok = Shell.restoreOriginal(c)
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                applying = false
                if (ok) { store.injectFresh = false; message = "已恢复原版并删除注入，游戏已重启" }
                else message = "恢复失败（需 ROOT）"
            }
        }.start()
    }

    Scaffold(
        topBar = { TopAppBar(title = { Text("BetterHunger", fontWeight = FontWeight.Bold) }) },
        snackbarHost = { SnackbarHost(snackbarHostState) }
    ) { pad ->
        BoxWithConstraints(Modifier.padding(pad).fillMaxSize()) {
            val expanded = maxWidth >= 700.dp
            val onMsg: (String) -> Unit = { message = it }
            if (expanded) {
                Row(Modifier.fillMaxSize()) {
                    ModuleListPane(
                        store = store,
                        selectedId = selectedId ?: Modules.list.first().id,
                        applying = applying,
                        onMessage = onMsg,
                        onForceInject = { doForceInject() },
                        onRestore = { doRestore() },
                        modifier = Modifier.width(340.dp).fillMaxHeight(),
                        onSelect = { selectedId = it }
                    )
                    Box(Modifier.width(1.dp).fillMaxHeight().background(MaterialTheme.colorScheme.outlineVariant))
                    ModuleDetailHost(
                        store = store,
                        id = selectedId ?: Modules.list.first().id,
                        onMessage = onMsg,
                        modifier = Modifier.weight(1f).fillMaxHeight(),
                        showBack = false,
                        onBack = {},
                        luaModules = luaModules,
                        onModulesChanged = { reloadModules(); syncModules() }
                    )
                }
            } else {
                val cur = selectedId
                if (cur == null) {
                    ModuleListPane(
                        store = store,
                        selectedId = null,
                        applying = applying,
                        onMessage = onMsg,
                        onForceInject = { doForceInject() },
                        onRestore = { doRestore() },
                        modifier = Modifier.fillMaxSize(),
                        onSelect = { selectedId = it }
                    )
                } else {
                    ModuleDetailHost(
                        store = store,
                        id = cur,
                        onMessage = onMsg,
                        modifier = Modifier.fillMaxSize(),
                        showBack = true,
                        onBack = { selectedId = null },
                        luaModules = luaModules,
                        onModulesChanged = { reloadModules(); syncModules() }
                    )
                }
            }
        }
    }
}

@Composable
fun ModuleListPane(
    store: SettingsStore,
    selectedId: String?,
    applying: Boolean,
    onMessage: (String) -> Unit,
    onForceInject: () -> Unit,
    onRestore: () -> Unit,
    modifier: Modifier = Modifier,
    onSelect: (String) -> Unit
) {
    LazyColumn(
        modifier = modifier.padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item { InjectionCard(store, applying, onForceInject, onRestore) }
        item { Text("功能模块", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 6.dp, bottom = 2.dp)) }
        items(Modules.list) { m ->
            ModuleCard(m = m, enabled = store.moduleEnabled(m.id), active = m.id == selectedId) { onSelect(m.id) }
        }
        item { Spacer(Modifier.height(6.dp)); GlobalSettings(store, onMessage) }
    }
}

/* ===================== 顶部：补丁与注入卡片（Material3） ===================== */
@Composable
fun InjectionCard(
    store: SettingsStore,
    applying: Boolean,
    onForceInject: () -> Unit,
    onRestore: () -> Unit
) {
    var showRestoreConfirm by remember { mutableStateOf(false) }

    ElevatedCard(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("补丁与注入", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Text("在下方模块自由开关补丁，改动即时生效。", style = MaterialTheme.typography.bodySmall)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ValChip(when (store.rootOk) { true -> "已 ROOT"; false -> "未 ROOT"; null -> "ROOT 检测中" }, store.rootOk)
                ValChip(when (store.injectFresh) { true -> "注入包最新"; false -> "注入包需更新"; null -> "检测中" }, store.injectFresh)
            }
            Button(
                onClick = onForceInject,
                enabled = !applying,
                modifier = Modifier.fillMaxWidth().height(52.dp)
            ) {
                if (applying) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Spacer(Modifier.width(10.dp))
                    Text("处理中…")
                } else {
                    Icon(painterResource(R.drawable.ic_sync), contentDescription = null, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(10.dp))
                    Text("安装 / 更新注入并重启游戏")
                }
            }
            OutlinedButton(
                onClick = { showRestoreConfirm = true },
                enabled = !applying,
                modifier = Modifier.fillMaxWidth()
            ) {
                Icon(painterResource(R.drawable.ic_sync), contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text("恢复原版（删除所有注入）")
            }
            if (showRestoreConfirm) {
                AlertDialog(
                    onDismissRequest = { showRestoreConfirm = false },
                    title = { Text("恢复原版？") },
                    text = { Text("将用原版 lua.ab 覆盖游戏，并删除所有注入文件，然后重启游戏。存档不受影响。") },
                    confirmButton = {
                        TextButton(onClick = { showRestoreConfirm = false; onRestore() }) { Text("确认恢复") }
                    },
                    dismissButton = {
                        TextButton(onClick = { showRestoreConfirm = false }) { Text("取消") }
                    }
                )
            }
        }
    }
}

@Composable
fun ValChip(text: String, positive: Boolean?) {
    val icon = when (positive) { true -> R.drawable.ic_check; false -> R.drawable.ic_error; null -> R.drawable.ic_sync }
    AssistChip(
        onClick = {},
        label = { Text(text) },
        leadingIcon = { Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(18.dp)) }
    )
}

@Composable
fun StatusPill(text: String, positive: Boolean) {
    val bg = if (positive) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceVariant
    val fg = if (positive) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant
    Box(Modifier.background(bg, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 4.dp)) {
        Text(text, color = fg, style = MaterialTheme.typography.labelMedium)
    }
}

/* ===================== 模块卡片（明显区分启用/未启用） ===================== */
@Composable
fun ModuleCard(m: ModuleInfo, enabled: Boolean, active: Boolean, onClick: () -> Unit) {
    val container = if (enabled) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surfaceVariant
    val onColor = if (enabled) MaterialTheme.colorScheme.onSecondaryContainer else MaterialTheme.colorScheme.onSurfaceVariant
    Card(
        Modifier.fillMaxWidth().clickable { onClick() },
        colors = CardDefaults.cardColors(containerColor = container),
        border = if (active) BorderStroke(2.dp, MaterialTheme.colorScheme.primary) else null
    ) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(m.title, style = MaterialTheme.typography.titleMedium, color = onColor, modifier = Modifier.weight(1f))
                StatusPill(if (enabled) "已启用" else "未启用", enabled)
            }
            Spacer(Modifier.height(4.dp))
            Text(m.desc, style = MaterialTheme.typography.bodySmall, color = onColor)
        }
    }
}

@Composable
fun ModuleDetailHost(
    store: SettingsStore,
    id: String,
    onMessage: (String) -> Unit,
    modifier: Modifier = Modifier,
    showBack: Boolean,
    onBack: () -> Unit,
    luaModules: List<LuaModule>,
    onModulesChanged: () -> Unit
) {
    Column(modifier) {
        if (showBack) {
            TextButton(onClick = onBack, modifier = Modifier.padding(start = 8.dp, top = 4.dp)) { Text("← 返回") }
        }
        when (id) {
            "amulet_charge" -> AmuletChargeModule(store, onMessage, Modifier.weight(1f))
            "autopath" -> AutoPathModule(store, onMessage, Modifier.weight(1f))
            "sandbox_map" -> SandboxMapModule(store, onMessage, Modifier.weight(1f))
            "lua_modules" -> LuaModulesModule(luaModules, onMessage, onModulesChanged, Modifier.weight(1f))
            else -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("模块开发中") }
        }
    }
}

@Composable
fun RootStatusCard(store: SettingsStore) {
    val rootText = when (store.rootOk) {
        true -> "已获取 ROOT"
        false -> "未获取 ROOT（请在 Magisk 中授予）"
        null -> "检测中…"
    }
    Card {
        Column(Modifier.fillMaxWidth().padding(16.dp)) {
            Text("ROOT 状态：$rootText", style = MaterialTheme.typography.bodyLarge)
            Text("目标游戏：com.tencent.dontstarve", style = MaterialTheme.typography.bodySmall)
        }
    }
}

/* ===================== 全局设置：日志打印 / 悬浮球 ===================== */
@Composable
fun GlobalSettings(store: SettingsStore, onMessage: (String) -> Unit) {
    val ctx = LocalContext.current
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Column(Modifier.weight(1f)) {
                    Text("日志打印", style = MaterialTheme.typography.titleMedium)
                    Text("控制模块日志是否输出/在悬浮面板显示", style = MaterialTheme.typography.bodySmall)
                }
                Switch(checked = store.printLogs, onCheckedChange = { v ->
                    store.printLogs = v
                    store.save()
                    Thread { if (!Shell.writeLogFlag(v)) onMessage("写入失败（需 ROOT）") }.start()
                })
            }
            HorizontalDivider()
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Column(Modifier.weight(1f)) {
                    Text("悬浮球", style = MaterialTheme.typography.titleMedium)
                    Text("显示可拖动的圆形悬浮球，点击它开关日志面板", style = MaterialTheme.typography.bodySmall)
                }
                Switch(checked = store.floatBall, onCheckedChange = { v ->
                    store.floatBall = v
                    store.save()
                    if (v) FloatBall.ensureAndStart(ctx) else FloatBall.stop(ctx)
                })
            }
        }
    }
}

object FloatBall {
    fun ensureAndStart(ctx: android.content.Context) {
        if (!Settings.canDrawOverlays(ctx)) {
            val i = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + ctx.packageName))
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(i)
            return
        }
        ContextCompat.startForegroundService(ctx, Intent(ctx, FloatingLogService::class.java))
    }
    fun stop(ctx: android.content.Context) { ctx.stopService(Intent(ctx, FloatingLogService::class.java)) }
    fun maybeStartOnResume(ctx: android.content.Context) {
        val on = ctx.getSharedPreferences("betterhunger", android.content.Context.MODE_PRIVATE).getBoolean("float_ball", false)
        if (on && Settings.canDrawOverlays(ctx)) {
            ContextCompat.startForegroundService(ctx, Intent(ctx, FloatingLogService::class.java))
        }
    }
}

/* ===================== 模块一：魔光护符自动充能（即时生效） ===================== */
@Composable
fun AmuletChargeModule(store: SettingsStore, onMessage: (String) -> Unit, modifier: Modifier = Modifier) {
    fun push() {
        Thread {
            if (!Shell.writeConfig(store.threshold, store.count, store.chargeEnabled)) onMessage("写入失败（需 ROOT）")
        }.start()
    }
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            RootStatusCard(store)
            Card {
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("启用自动充能", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                    StatusPill(if (store.chargeEnabled) "已启用" else "未启用", store.chargeEnabled)
                    Spacer(Modifier.width(8.dp))
                    Switch(checked = store.chargeEnabled, onCheckedChange = { store.chargeEnabled = it; store.save(); push() })
                }
            }
            Card {
                Column(Modifier.fillMaxWidth().padding(16.dp)) {
                    Text("耐久低于 ${store.threshold}% 时自动充能", style = MaterialTheme.typography.titleMedium)
                    Slider(
                        value = store.threshold.toFloat(),
                        onValueChange = { store.threshold = it.toInt() },
                        onValueChangeFinished = { store.save(); push() },
                        valueRange = 1f..100f
                    )
                    Text("可调 1% - 100%（默认 50%）", style = MaterialTheme.typography.bodySmall)
                }
            }
            Card {
                Column(Modifier.fillMaxWidth().padding(16.dp)) {
                    Text("每次添加噩梦燃料数量：${store.count} 个", style = MaterialTheme.typography.titleMedium)
                    Slider(
                        value = store.count.toFloat(),
                        onValueChange = { store.count = it.toInt() },
                        onValueChangeFinished = { store.save(); push() },
                        valueRange = 1f..20f, steps = 18
                    )
                }
            }
        }
    }
}

/* ===================== 设备能力检测 ===================== */
object DeviceCaps {
    fun hasMouse(ctx: android.content.Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR1) {
            for (id in InputDevice.getDeviceIds()) {
                val d = InputDevice.getDevice(id) ?: continue
                if (d.sources and InputDevice.SOURCE_MOUSE != 0) return true
            }
        }
        return false
    }
}

/* ===================== 模块四：Lua 模块导入/导出 ===================== */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LuaModulesModule(
    modules: List<LuaModule>,
    onMessage: (String) -> Unit,
    onChanged: () -> Unit,
    modifier: Modifier = Modifier
) {
    val ctx = LocalContext.current
    var pendingDelete by remember { mutableStateOf<LuaModule?>(null) }
    val pendingExportRef = remember { object { var value: Pair<String, List<LuaModule>>? = null } }

    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        var ok = 0
        val failed = mutableListOf<String>()
        uris.forEach { uri ->
            val m = ModuleIO.import(ctx.applicationContext, uri)
            if (m != null) ok++ else failed.add(ModuleIO.readName(ctx, uri) ?: uri.lastPathSegment ?: "未知文件")
        }
        if (ok > 0) {
            onChanged()
            onMessage("已导入 $ok 个 Lua 模块，重启游戏后加载")
        }
        if (failed.isNotEmpty()) onMessage("导入失败：${failed.joinToString("、")}")
    }
    val exportLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        val task = pendingExportRef.value ?: return@rememberLauncherForActivityResult
        pendingExportRef.value = null
        if (uri == null) return@rememberLauncherForActivityResult
        try {
            val text = ModuleIO.exportText(ctx.applicationContext, task.second)
            ctx.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray()) }
            onMessage("已导出 ${task.second.size} 个模块")
        } catch (_: Exception) {
            onMessage("导出失败")
        }
    }

    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Card {
                Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("Lua 模块管理", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Text(
                        "导入/导出的是 .lua 模块脚本，不是配置清单。导入后启用，重启游戏即由注入器加载。",
                        style = MaterialTheme.typography.bodySmall
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = {
                                importLauncher.launch(
                                    arrayOf("application/x-lua", "text/x-lua", "text/plain", "*/*")
                                )
                            },
                            modifier = Modifier.weight(1f)
                        ) {
                            Icon(painterResource(R.drawable.ic_import), contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("导入模块")
                        }
                        OutlinedButton(
                            onClick = {
                                if (modules.isEmpty()) onMessage("没有可导出的模块")
                                else {
                                    pendingExportRef.value = "betterhunger_modules.lua" to modules
                                    exportLauncher.launch("betterhunger_modules.lua")
                                }
                            },
                            modifier = Modifier.weight(1f)
                        ) {
                            Icon(painterResource(R.drawable.ic_export), contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("导出全部")
                        }
                    }
                }
            }
            if (modules.isEmpty()) {
                Card {
                    Text(
                        "尚未导入模块。点「导入模块」选择一个或多个 .lua 文件。",
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.padding(16.dp)
                    )
                }
            } else {
                modules.forEach { m ->
                    Card {
                        Row(
                            Modifier.fillMaxWidth().padding(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(m.name, style = MaterialTheme.typography.titleMedium)
                                Text(
                                    "${m.id} · ${m.size / 1024} KB · ${if (m.enabled) "已启用" else "未启用"}",
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                            Switch(
                                checked = m.enabled,
                                onCheckedChange = { v ->
                                    ModuleIO.setEnabled(ctx.applicationContext, m.id, v)
                                    onChanged()
                                    onMessage(if (v) "模块已启用，重启游戏生效" else "模块已停用，重启游戏生效")
                                }
                            )
                            TextButton(onClick = {
                                pendingExportRef.value = "${m.id}.lua" to listOf(m)
                                exportLauncher.launch("${m.id}.lua")
                            }) { Text("导出") }
                            IconButton(onClick = { pendingDelete = m }) {
                                Icon(painterResource(R.drawable.ic_error), contentDescription = "删除模块", modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                }
            }
            Card {
                Text(
                    "模块保存于 App 内部，同步到游戏 files/yamodules/；导入/启停/删除后请重启游戏生效。",
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.padding(16.dp)
                )
            }
        }
    }

    pendingDelete?.let { m ->
        AlertDialog(
            onDismissRequest = { pendingDelete = null },
            title = { Text("删除模块？") },
            text = { Text("将删除「${m.name}」及其脚本文件。") },
            confirmButton = {
                TextButton(onClick = {
                    ModuleIO.remove(ctx.applicationContext, m.id)
                    pendingDelete = null
                    onChanged()
                    onMessage("模块已删除，重启游戏生效")
                }) { Text("删除") }
            },
            dismissButton = { TextButton(onClick = { pendingDelete = null }) { Text("取消") } }
        )
    }
}

/* ===================== 模块二：自动寻路（即时生效） ===================== */
@Composable
fun AutoPathModule(store: SettingsStore, onMessage: (String) -> Unit, modifier: Modifier = Modifier) {
    val ctx = LocalContext.current
    val hasMouse = remember { DeviceCaps.hasMouse(ctx) }
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            RootStatusCard(store)
            Card {
                Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    ValChip(if (hasMouse) "检测到鼠标" else "未检测到鼠标", hasMouse)
                }
            }
            Card {
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("启用大地图右键寻路", style = MaterialTheme.typography.titleMedium)
                            Spacer(Modifier.width(8.dp))
                            StatusPill(if (store.pathEnabled) "已启用" else "未启用", store.pathEnabled)
                        }
                        Text(
                            "打开游戏大地图(MiniMapWnd)，仅鼠标右键点击地图才自动寻路；左键/拖动/纯触屏点击都不会移动，右键不可走区域无效。",
                            style = MaterialTheme.typography.bodySmall
                        )
                        if (!hasMouse) {
                            Text(
                                "当前设备未检测到鼠标：纯触屏不会触发寻路（防误触）。连接 OTG/蓝牙鼠标后再使用。",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.error
                            )
                        }
                    }
                    Switch(checked = store.pathEnabled, onCheckedChange = { v ->
                        store.pathEnabled = v
                        store.save()
                        Thread { if (!Shell.writeAutoPath(v)) onMessage("写入失败（需 ROOT）") }.start()
                    })
                }
            }
        }
    }
}

/* ===================== 模块三：沙盒地图渐进加载 ===================== */
@Composable
fun SandboxMapModule(store: SettingsStore, onMessage: (String) -> Unit, modifier: Modifier = Modifier) {
    fun push() {
        Thread { if (!Shell.writeMapFlag(store.mapEnabled)) onMessage("写入失败（需 ROOT）") }.start()
    }
    var showViewer by remember { mutableStateOf(false) }
    if (showViewer) {
        SandboxMapScreen(onBack = { showViewer = false })
        return
    }
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            RootStatusCard(store)
            Card {
                Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("启用沙盒地图渐进加载", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "进入沙盒世界后，游戏自动按瓦片逐行导出整张地图（含未探索区域），无需打开大地图。",
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                    StatusPill(if (store.mapEnabled) "已启用" else "未启用", store.mapEnabled)
                    Spacer(Modifier.width(8.dp))
                    Switch(checked = store.mapEnabled, onCheckedChange = { store.mapEnabled = it; store.save(); push() })
                }
            }
            Card {
                Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("工作方式", style = MaterialTheme.typography.titleMedium)
                    Text("1. 游戏识别到沙盒世界（WorldCommon / WorldPersonal）后开始导出。", style = MaterialTheme.typography.bodySmall)
                    Text("2. 每次只导出几行瓦片，避免卡顿；完成后写入完成标记。", style = MaterialTheme.typography.bodySmall)
                    Text("3. App 地图页每 1.5 秒刷新，边导边看，可缩放拖动。", style = MaterialTheme.typography.bodySmall)
                    Text("4. 若游戏里探测不到瓦片接口，会写出 ya_mapprobe.txt，可在地图页查看。", style = MaterialTheme.typography.bodySmall)
                }
            }
            Button(onClick = { showViewer = true }, modifier = Modifier.fillMaxWidth()) { Text("打开沙盒地图") }
        }
    }
}

/* 全局 Context 持有 */
object AppCtx {
    lateinit var ctx: android.content.Context
}

/* ===================== ROOT 执行封装 ===================== */
object Shell {
    const val PKG = "com.tencent.dontstarve"
    private const val BASE = "/sdcard/Android/data/com.tencent.dontstarve/files"
    const val CFG = "$BASE/yacharge.ini"
    const val AUTOPATH = "$BASE/autopath.ini"
    const val LOGCFG = "$BASE/logcfg.ini"
    const val MAPCFG = "$BASE/yamap.ini"
    const val MODDIR = "$BASE/yamodules"
    const val LUA = "$BASE/luadata/lua.ab"
    private const val PATH = "/sbin:/system/sbin:/system/bin:/system/xbin:/odm/bin:/vendor/bin:/product/bin:/debug_ramdisk"

    fun exec(cmd: String): Pair<Int, String> {
        fun run(suPath: String): Pair<Int, String> {
            val p = ProcessBuilder(suPath, "-c", cmd)
            p.environment()["PATH"] = PATH
            p.redirectErrorStream(true)
            val proc = p.start()
            val finished = proc.waitFor(6, java.util.concurrent.TimeUnit.SECONDS)
            val out = try { proc.inputStream.bufferedReader().use { it.readText() } } catch (e: Exception) { "" }
            if (!finished) { proc.destroyForcibly(); return -2 to ("TIMEOUT|" + out.trim()) }
            return proc.exitValue() to out
        }
        return try { run("/system/bin/su") } catch (e: Exception) {
            try { run("su") } catch (e2: Exception) { -1 to ("EXECFAIL:" + (e2.message ?: "")) }
        }
    }

    fun isRoot(): Boolean { val r = exec("id"); return r.first == 0 && r.second.contains("uid=0") }

    private fun b64Write(path: String, content: String): Boolean {
        val b64 = android.util.Base64.encodeToString(content.toByteArray(), android.util.Base64.NO_WRAP)
        val cmd = "mkdir -p '$BASE' && echo $b64 | base64 -d > '$path' && chmod 644 '$path' && echo OK"
        return exec(cmd).second.contains("OK")
    }

    fun writeConfig(t: Int, c: Int, e: Boolean): Boolean =
        b64Write(CFG, "threshold=$t\ncount=$c\nenabled=${if (e) 1 else 0}\n")

    fun readConfig(): IntArray? {
        val r = exec("cat '$CFG' 2>/dev/null")
        if (r.first != 0 || r.second.isBlank()) return null
        var t = 50; var c = 1; var e = 1
        for (line in r.second.lines()) {
            val p = line.split("=", limit = 2)
            if (p.size == 2) { val v = p[1].trim().toIntOrNull() ?: continue; when (p[0].trim()) { "threshold" -> t = v; "count" -> c = v; "enabled" -> e = v } }
        }
        return intArrayOf(t, c, e)
    }

    fun writeAutoPath(enabled: Boolean): Boolean = b64Write(AUTOPATH, "enabled=${if (enabled) 1 else 0}\n")

    fun readAutoPath(): Boolean? {
        val r = exec("cat '$AUTOPATH' 2>/dev/null")
        if (r.first != 0 || r.second.isBlank()) return null
        return !r.second.contains("enabled=0")
    }

    fun writeLogFlag(enabled: Boolean): Boolean = b64Write(LOGCFG, "log=${if (enabled) 1 else 0}\n")

    fun readLogFlag(): Boolean? {
        val r = exec("cat '$LOGCFG' 2>/dev/null")
        if (r.first != 0 || r.second.isBlank()) return null
        return !r.second.contains("log=0")
    }

    fun writeMapFlag(enabled: Boolean): Boolean =
        b64Write(MAPCFG, "enabled=${if (enabled) 1 else 0}\nbatch=4\ninterval=0.8\n")

    fun readMapFlag(): Boolean? {
        val r = exec("cat '$MAPCFG' 2>/dev/null")
        if (r.first != 0 || r.second.isBlank()) return null
        return !r.second.contains("enabled=0")
    }

    /** 同步导入的 Lua 模块到游戏目录，注入脚本在游戏启动时加载。 */
    fun writeModules(ctx: android.content.Context, modules: List<LuaModule>): Boolean {
        if (exec("mkdir -p '$MODDIR' && echo OK").second.contains("OK").not()) return false
        val enabled = modules.filter { it.enabled }.joinToString(",") { it.id }
        if (!b64Write("$MODDIR/enabled.txt", enabled + "\n")) return false
        val cmd = StringBuilder("rm -f '$MODDIR'/*.lua 2>/dev/null; ")
        modules.forEach { m ->
            val src = ModuleIO.source(ctx, m.id) ?: return@forEach
            val f = File(ctx.cacheDir, "yamod_${m.id}.lua")
            f.writeText(src)
            cmd.append("cp -f '${f.absolutePath}' '$MODDIR/${m.id}.lua' 2>/dev/null; ")
        }
        cmd.append("echo OK")
        return exec(cmd.toString()).second.contains("OK")
    }

    private fun md5Hex(bytes: ByteArray): String {
        val d = java.security.MessageDigest.getInstance("MD5").digest(bytes)
        val sb = StringBuilder()
        for (b in d) sb.append(String.format("%02x", b.toInt() and 0xFF))
        return sb.toString()
    }

    private fun assetLuaMd5(ctx: android.content.Context): String? = try {
        val bytes = ctx.assets.open("lua_inject.ab").use { it.readBytes() }
        md5Hex(bytes)
    } catch (e: Exception) { null }

    private fun deviceLuaMd5(): String? {
        val r = exec("md5sum '$LUA' 2>/dev/null")
        if (r.first == 0 && r.second.isNotBlank()) {
            val tok = r.second.trim().split(Regex("\\s+")).firstOrNull()
            if (tok != null && tok.length >= 32) return tok.lowercase()
        }
        return null
    }

    fun isInjectFresh(ctx: android.content.Context): Boolean? {
        val a = assetLuaMd5(ctx)
        val d = deviceLuaMd5()
        if (a == null) return null
        if (d == null) return false
        return a == d
    }

    fun installInject(ctx: android.content.Context): Boolean {
        return try {
            val f = java.io.File(ctx.cacheDir, "lua_inject.ab")
            ctx.assets.open("lua_inject.ab").use { ins -> f.outputStream().use { ins.copyTo(it) } }
            val cmd = "am force-stop $PKG; sleep 1; " +
                    "cp -f '${f.absolutePath}' '$LUA'; chmod 640 '$LUA' 2>/dev/null; " +
                    "monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; echo OK"
            exec(cmd).second.contains("OK")
        } catch (e: Exception) { false }
    }

    /** 恢复原版：用内置 lua_original.ab 覆盖，删除所有注入文件，重启游戏。 */
    fun restoreOriginal(ctx: android.content.Context): Boolean {
        return try {
            val f = java.io.File(ctx.cacheDir, "lua_original.ab")
            ctx.assets.open("lua_original.ab").use { ins -> f.outputStream().use { ins.copyTo(it) } }
            val cmd = "cp -f '${f.absolutePath}' '$LUA'; chmod 640 '$LUA' 2>/dev/null; " +
                    "rm -f '$BASE/yacharge.ini' '$BASE/autopath.ini' '$BASE/logcfg.ini' '$BASE/yamap.ini' " +
                    "'$BASE/yabiome.ini' '$BASE/yafind.ini' '$BASE/yamarks.ini' '$BASE/ya_dbg.txt' " +
                    "'$BASE/ya_mapdata.txt' '$BASE/ya_mapexport.txt' '$BASE/ya_map.png' " +
                    "'$BASE/ya_map.raw' '$BASE/ya_map.raw.meta' '$BASE/ya_tiles.txt' " +
                    "'$BASE/ya_mapprobe.txt' 2>/dev/null; " +
                    "rm -rf '$MODDIR' 2>/dev/null; " +
                    "am force-stop $PKG; monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; echo OK"
            exec(cmd).second.contains("OK")
        } catch (e: Exception) { false }
    }
}