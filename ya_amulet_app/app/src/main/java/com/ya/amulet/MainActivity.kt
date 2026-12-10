package com.ya.amulet

import android.content.Intent

import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.activity.ComponentActivity
import java.io.File
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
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
data class ModuleInfo(
    val id: String,
    val title: String,
    val desc: String,
    val external: Boolean = false
)

object Modules {
    val builtIn: List<ModuleInfo> = listOf(
        ModuleInfo("amulet_charge", "自动添加", "仅对装备栏中的可充能装备自动添加燃料；支持骨头盔甲、魔光护符，燃料从背包读取"),
        ModuleInfo("autopath", "自动寻路", "在大地图上点击某点即可自动寻路并绘制路线与目的地标记；拖动地图不触发"),
        ModuleInfo("sandbox_map", "沙盒地图加载", "进入沙盒世界后把游戏地图纹理/迷雾/玩家/地标导出，App 内实时合成查看")
    )

    fun all(luaModules: List<LuaModule>): List<ModuleInfo> =
        builtIn + luaModules.map {
            ModuleInfo(
                id = "lua:${it.id}",
                title = it.name,
                desc = "外部 Lua 模块 · ${it.id}",
                external = true
            )
        }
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
    val allModules = Modules.all(luaModules)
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

    fun onModulesChanged() {
        reloadModules()
        syncModules()
        val sid = selectedId
        if (sid != null && sid.startsWith("lua:") && ModuleIO.list(ctx).none { "lua:${it.id}" == sid }) {
            selectedId = null
        }
    }

    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        var ok = 0
        val failed = mutableListOf<String>()
        uris.forEach { uri ->
            val m = ModuleIO.import(ctx.applicationContext, uri)
            if (m != null) ok++ else failed.add(ModuleIO.readName(ctx, uri) ?: uri.lastPathSegment ?: "未知文件")
        }
        if (ok > 0) {
            onModulesChanged()
            message = "已添加 $ok 个自定义模块，重启游戏后加载"
        }
        if (failed.isNotEmpty()) message = "添加失败：${failed.joinToString("、")}"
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
                if (c != null) {
                    store.threshold = c[0]; store.count = c[1]; store.chargeEnabled = c[2] == 1

                }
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
            Shell.writeAddConfig(store.threshold, store.count, store.chargeEnabled)
            Shell.writeAutoPath(store.pathEnabled)
            Shell.writeMapFlag(store.mapEnabled)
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
                        modules = allModules,
                        luaModules = luaModules,
                        selectedId = selectedId ?: allModules.first().id,
                        applying = applying,
                        onMessage = onMsg,
                        onForceInject = { doForceInject() },
                        onRestore = { doRestore() },
                        onAddModule = { importLauncher.launch(arrayOf("application/x-lua", "text/x-lua", "text/plain", "*/*")) },
                        modifier = Modifier.width(340.dp).fillMaxHeight(),
                        onSelect = { selectedId = it }
                    )
                    Box(Modifier.width(1.dp).fillMaxHeight().background(MaterialTheme.colorScheme.outlineVariant))
                    ModuleDetailHost(
                        store = store,
                        id = selectedId ?: allModules.first().id,
                        onMessage = onMsg,
                        modifier = Modifier.weight(1f).fillMaxHeight(),
                        showBack = false,
                        onBack = {},
                        luaModules = luaModules,
                        onModulesChanged = { onModulesChanged() }
                    )
                }
            } else {
                val cur = selectedId
                if (cur == null) {
                    ModuleListPane(
                        store = store,
                        modules = allModules,
                        luaModules = luaModules,
                        selectedId = null,
                        applying = applying,
                        onMessage = onMsg,
                        onForceInject = { doForceInject() },
                        onRestore = { doRestore() },
                        onAddModule = { importLauncher.launch(arrayOf("application/x-lua", "text/x-lua", "text/plain", "*/*")) },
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
                        onModulesChanged = { onModulesChanged() }
                    )
                }
            }
        }
    }
}

@Composable
fun ModuleListPane(
    store: SettingsStore,
    modules: List<ModuleInfo>,
    luaModules: List<LuaModule>,
    selectedId: String?,
    applying: Boolean,
    onMessage: (String) -> Unit,
    onForceInject: () -> Unit,
    onRestore: () -> Unit,
    onAddModule: () -> Unit,
    modifier: Modifier = Modifier,
    onSelect: (String) -> Unit
) {
    LazyColumn(
        modifier = modifier.padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item { InjectionCard(store, applying, onForceInject, onRestore) }
        item { Text("功能模块", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 6.dp, bottom = 2.dp)) }
        items(modules) { m ->
            val enabled = if (m.external) {
                luaModules.firstOrNull { "lua:${it.id}" == m.id }?.enabled == true
            } else {
                store.moduleEnabled(m.id)
            }
            ModuleCard(m = m, enabled = enabled, active = m.id == selectedId) { onSelect(m.id) }
        }
        item {
            OutlinedButton(onClick = onAddModule, modifier = Modifier.fillMaxWidth()) {
                Text("添加自定义模块")
            }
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
        when {
            id == "amulet_charge" -> AutoAddModule(store, onMessage, Modifier.weight(1f))
            id == "autopath" -> AutoPathModule(store, onMessage, Modifier.weight(1f))
            id == "sandbox_map" -> SandboxMapModule(store, onMessage, Modifier.weight(1f))

            id.startsWith("lua:") -> ExternalLuaModuleDetail(
                module = luaModules.firstOrNull { "lua:${it.id}" == id },
                onMessage = onMessage,
                onChanged = onModulesChanged,
                modifier = Modifier.weight(1f)
            )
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

/* ===================== 模块一：自动添加（沙盒优先 / 仅装备栏） ===================== */
data class SupportEntry(val name: String, val prefab: String, val fuels: List<String>)

val AutoAddSupports = listOf(
    SupportEntry("骨头盔甲（骨甲）", "armor_bone", listOf("噩梦燃料")),
    SupportEntry("魔光护符", "yellowamulet", listOf("噩梦燃料")),
    SupportEntry("熔火鞭笞者", "purgatorystaff_magma", listOf("噩梦燃料", "红宝石", "触手皮")),
    SupportEntry("流火", "purgatorystaff_meteorite", listOf("木炭", "红宝石")),
    SupportEntry("蜂刺环刃", "sting_chakram", listOf("针刺")),
    SupportEntry("企鸥火箭筒", "peguin_rocket", listOf("鸟蛋", "蓝宝石", "冰")),
    SupportEntry("凝息", "cupstaff", listOf("采摘的绿蘑菇", "活木", "采摘的红蘑菇")),
    SupportEntry("追魂", "nightspikes", listOf("噩梦燃料")),
    SupportEntry("改造雪球机", "snowballblunderbuss", listOf("冰")),
    SupportEntry("轰雷", "thunderspear_2", listOf("风暴粉尘", "齿轮", "闪电羊角")),
    SupportEntry("深渊触手", "tentacleswhip", listOf("噩梦燃料", "紫宝石", "触手皮")),
    SupportEntry("耀斑", "staff_judge", listOf("萤火虫", "荧光果", "红色孢子", "绿色孢子", "蓝色孢子", "黄宝石")),
    SupportEntry("回响盾", "duelingshield", listOf("齿轮", "大理石", "铥矿石", "电子元件")),
    SupportEntry("冰点", "gelidspear_phantom", listOf("蓝宝石", "冰", "海象牙")),
    SupportEntry("光镰", "sickle_light", listOf("萤火虫", "荧光果", "蜗牛黏液", "黄宝石"))
)

val FuelPrefabByName = mapOf(
    "噩梦燃料" to "nightmarefuel",
    "红宝石" to "redgem",
    "触手皮" to "tentaclespots",
    "木炭" to "charcoal",
    "针刺" to "stinger",
    "鸟蛋" to "bird_egg",
    "蓝宝石" to "bluegem",
    "冰" to "ice",
    "采摘的绿蘑菇" to "green_cap",
    "活木" to "livinglog",
    "采摘的红蘑菇" to "red_cap",
    "风暴粉尘" to "butterbird_powder",
    "齿轮" to "gears",
    "闪电羊角" to "lightninggoathorn",
    "紫宝石" to "purplegem",
    "萤火虫" to "fireflies",
    "荧光果" to "lightbulb",
    "红色孢子" to "spore_medium",
    "绿色孢子" to "spore_small",
    "蓝色孢子" to "spore_tall",
    "黄宝石" to "yellowgem",
    "大理石" to "marble",
    "铥矿石" to "thulecite",
    "电子元件" to "transistor",
    "海象牙" to "walrus_tusk",
    "蜗牛黏液" to "slurtleslime"
)

@Composable
fun EquipmentImage(entry: SupportEntry, modifier: Modifier = Modifier) {
    val ctx = LocalContext.current
    val id = remember(entry.prefab) {
        ctx.resources.getIdentifier("eq_${entry.prefab}", "drawable", ctx.packageName)
    }
    if (id != 0) {
        Image(
            painter = painterResource(id),
            contentDescription = entry.name,
            modifier = modifier.clip(RoundedCornerShape(14.dp)),
            contentScale = ContentScale.Fit
        )
    } else {
        Box(
            modifier.background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(14.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text(entry.name.take(1), style = MaterialTheme.typography.headlineMedium)
        }
    }
}

@Composable
fun FuelImage(name: String, size: Int = 36) {
    val ctx = LocalContext.current
    val prefab = FuelPrefabByName[name] ?: name
    val id = remember(prefab) {
        ctx.resources.getIdentifier("fuel_$prefab", "drawable", ctx.packageName)
    }
    if (id != 0) {
        Image(
            painter = painterResource(id),
            contentDescription = name,
            modifier = Modifier.size(size.dp).clip(RoundedCornerShape(8.dp)),
            contentScale = ContentScale.Fit
        )
    } else {
        Box(
            Modifier.size(size.dp).background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(8.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text(name.take(1), style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
fun EquipmentTile(entry: SupportEntry, onClick: () -> Unit) {
    Card(
        Modifier.fillMaxWidth().clickable(onClick = onClick),
        shape = RoundedCornerShape(18.dp)
    ) {
        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            EquipmentImage(entry, Modifier.fillMaxWidth().aspectRatio(1f))
            Text(entry.name, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
            Text("${entry.fuels.size} 种充能物资", style = MaterialTheme.typography.bodySmall)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AutoAddModule(store: SettingsStore, onMessage: (String) -> Unit, modifier: Modifier = Modifier) {
    var selectedEntry by remember { mutableStateOf<SupportEntry?>(null) }

    fun push() {
        Thread {
            if (!Shell.writeAddConfig(store.threshold, store.count, store.chargeEnabled))
                onMessage("写入失败（需 ROOT）")
        }.start()
    }

    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyVerticalGrid(
            columns = GridCells.Adaptive(minSize = 150.dp),
            modifier = Modifier.widthIn(max = 640.dp).fillMaxWidth().fillMaxHeight(),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) { RootStatusCard(store) }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Card {
                    Row(
                        Modifier.fillMaxWidth().padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text("启用自动添加", style = MaterialTheme.typography.titleMedium)
                            Text("识别装备栏中的充能装备，耐久低于阈值时自动添加对应燃料", style = MaterialTheme.typography.bodySmall)
                        }
                        StatusPill(if (store.chargeEnabled) "已启用" else "未启用", store.chargeEnabled)
                        Spacer(Modifier.width(8.dp))
                        Switch(checked = store.chargeEnabled, onCheckedChange = { store.chargeEnabled = it; store.save(); push() })
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Card {

                    Column(Modifier.fillMaxWidth().padding(16.dp)) {
                        Text("耐久低于 ${store.threshold}% 时自动添加", style = MaterialTheme.typography.titleMedium)
                        Slider(
                            value = store.threshold.toFloat(),
                            onValueChange = { store.threshold = it.toInt() },
                            onValueChangeFinished = { store.save(); push() },
                            valueRange = 1f..100f
                        )
                        Text("可调 1% - 100%（默认 50%）", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Card {
                    Column(Modifier.fillMaxWidth().padding(16.dp)) {
                        Text("每次添加燃料上限：${store.count} 个", style = MaterialTheme.typography.titleMedium)
                        Slider(
                            value = store.count.toFloat(),
                            onValueChange = { store.count = it.toInt() },
                            onValueChangeFinished = { store.save(); push() },
                            valueRange = 1f..20f, steps = 18
                        )
                        Text("低于阈值会持续补加：每次最多该数量，耐久未达标则继续添加，直到达标或燃料不足", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Card {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("重要说明", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                        Text(
                            "仅处理装备栏武器槽与身体护甲槽；燃料从背包读取；装备更换时即时检测，另有 5 秒兜底轮询；耐久低于阈值自动填充，若补加后仍低于阈值会持续补加直到达标或燃料不足；启停或更新注入后需重启游戏。",
                            style = MaterialTheme.typography.bodySmall
                        )
                        Text("点击装备查看可添加的充能物资", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Text(
                    "全部可用装备与充能物资",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(top = 4.dp)
                )
            }
            items(AutoAddSupports) { entry ->
                EquipmentTile(entry) { selectedEntry = entry }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Text(
                    "数据来源：游戏 charge_sort 表；骨头盔甲、魔光护符为固定支持项。",
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.padding(bottom = 8.dp)
                )
            }
        }
    }

    selectedEntry?.let { entry ->
        val sheetState = rememberModalBottomSheetState()
        ModalBottomSheet(
            onDismissRequest = { selectedEntry = null },
            sheetState = sheetState
        ) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 28.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    EquipmentImage(entry, Modifier.size(72.dp))
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(entry.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        Text(entry.prefab, style = MaterialTheme.typography.bodySmall)
                        Text("${entry.fuels.size} 种充能物资", style = MaterialTheme.typography.bodySmall)
                    }
                }
                HorizontalDivider()
                Text("可添加的充能物资", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                entry.fuels.forEach { fuel ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        FuelImage(fuel, 40)
                        Spacer(Modifier.width(14.dp))
                        Text(fuel, style = MaterialTheme.typography.bodyLarge)
                    }
                }
            }
        }
    }
}

@Composable
fun ExternalLuaModuleDetail(
    module: LuaModule?,
    onMessage: (String) -> Unit,
    onChanged: () -> Unit,
    modifier: Modifier = Modifier
) {
    val ctx = LocalContext.current
    var pendingDelete by remember { mutableStateOf(false) }

    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (module == null) {
                Card {
                    Text(
                        "该外部 Lua 模块已删除或不可用。",
                        style = MaterialTheme.typography.bodyLarge,
                        modifier = Modifier.padding(16.dp)
                    )
                }
            } else {
                Card {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(module.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                                Text("外部 Lua 模块 · ${module.id}", style = MaterialTheme.typography.bodySmall)
                                Text("${module.size / 1024} KB", style = MaterialTheme.typography.bodySmall)
                            }
                            StatusPill(if (module.enabled) "已启用" else "未启用", module.enabled)
                            Spacer(Modifier.width(8.dp))
                            Switch(
                                checked = module.enabled,
                                onCheckedChange = { v ->
                                    ModuleIO.setEnabled(ctx.applicationContext, module.id, v)
                                    onChanged()
                                    onMessage(if (v) "模块已启用，重启游戏生效" else "模块已停用，重启游戏生效")
                                }
                            )
                        }
                        Text(
                            "该模块由外部导入，显示与启停方式与“自动添加”“自动寻路”一致；脚本保存于 App 内部并同步到游戏 files/yamodules/，重启游戏后由注入器按 enabled.txt 加载。",
                            style = MaterialTheme.typography.bodySmall
                        )
                        OutlinedButton(onClick = { pendingDelete = true }, modifier = Modifier.fillMaxWidth()) {
                            Text("删除模块")
                        }
                    }
                }
            }
        }
    }

    if (pendingDelete && module != null) {
        AlertDialog(
            onDismissRequest = { pendingDelete = false },
            title = { Text("删除模块？") },
            text = { Text("将删除「${module.name}」及其脚本文件。") },
            confirmButton = {
                TextButton(onClick = {
                    ModuleIO.remove(ctx.applicationContext, module.id)
                    pendingDelete = false
                    onChanged()
                    onMessage("模块已删除，重启游戏生效")
                }) { Text("删除") }
            },
            dismissButton = { TextButton(onClick = { pendingDelete = false }) { Text("取消") } }
        )
    }
}

/* ===================== 模块二：自动寻路（即时生效） ===================== */
@Composable
fun AutoPathModule(store: SettingsStore, onMessage: (String) -> Unit, modifier: Modifier = Modifier) {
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
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("启用大地图点击寻路", style = MaterialTheme.typography.titleMedium)
                            Spacer(Modifier.width(8.dp))
                            StatusPill(if (store.pathEnabled) "已启用" else "未启用", store.pathEnabled)
                        }
                        Text(
                            "打开游戏大地图(MiniMapWnd)，点击地图上任意可走位置即自动寻路；拖动地图不会触发，不可走区域无效。",
                            style = MaterialTheme.typography.bodySmall
                        )
                        Text(
                            "目的地会显示标记，到达或手动移动/停下时自动清除路线与标记；不可达会提示。",
                            style = MaterialTheme.typography.bodySmall
                        )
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
                        Text("启用沙盒地图（复刻游戏）", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "进入沙盒世界后，注入端导出游戏地图纹理、迷雾、玩家与地标，App 内实时合成查看，无需打开大地图。",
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
                    Text("2. 读取游戏地图纹理 MinimapTex / 迷雾 MinimapFogTex，降采样导出真实配色。", style = MaterialTheme.typography.bodySmall)
                    Text("3. 同步导出玩家坐标与地标图标，App 地图页每 1.5 秒刷新合成。", style = MaterialTheme.typography.bodySmall)
                    Text("4. 若像素读取失败，会回退瓦片方案并写出 ya_miniprobe.txt，可在地图页查看。", style = MaterialTheme.typography.bodySmall)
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
    const val CFG = "$BASE/yaadd.ini"
    const val LEGACY_CFG = "$BASE/yacharge.ini"

    const val AUTOPATH = "$BASE/autopath.ini"
    const val LOGCFG = "$BASE/logcfg.ini"
    const val MAPCFG = "$BASE/yamap.ini"
    const val MODDIR = "$BASE/yamodules"
    const val LUA = "$BASE/luadata/lua.ab"
    const val LUA_ORIG = "$BASE/luadata/lua_original_runtime.ab"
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

    fun writeAddConfig(t: Int, c: Int, e: Boolean): Boolean {
        val ok = b64Write(
            CFG,
            "threshold=$t\ncount=$c\nenabled=${if (e) 1 else 0}\n"
        )
        // 兼容旧注入版本，同步写一份旧文件名
        b64Write(LEGACY_CFG, "threshold=$t\ncount=$c\nenabled=${if (e) 1 else 0}\n")
        return ok
    }

    fun readConfig(): IntArray? {
        val r = exec("cat '$CFG' 2>/dev/null")
        val text = if (r.first == 0 && r.second.isNotBlank()) r.second else {
            val legacy = exec("cat '$LEGACY_CFG' 2>/dev/null")
            if (legacy.first == 0 && legacy.second.isNotBlank()) legacy.second else return null
        }
        var t = 50; var c = 1; var e = 1
        for (line in text.lines()) {
            val p = line.split("=", limit = 2)
            if (p.size == 2) {
                val v = p[1].trim().toIntOrNull() ?: continue
                when (p[0].trim()) {
                    "threshold" -> t = v
                    "count" -> c = v
                    "enabled" -> e = v
                }
            }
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

    private fun isDeviceLuaInjected(): Boolean {
        val r = exec(
            "grep -q 'inject v5 loaded' '$LUA' 2>/dev/null || " +
            "grep -q 'autoadd_started' '$LUA' 2>/dev/null || " +
            "grep -q 'yacharge.ini' '$LUA' 2>/dev/null || " +
            "grep -q 'charge_started' '$LUA' 2>/dev/null"
        )
        return r.first == 0
    }

    private fun backupOriginalLua(): Boolean {
        if (isDeviceLuaInjected()) return false
        val r = exec("cp -f '$LUA' '$LUA_ORIG' 2>/dev/null && chmod 640 '$LUA_ORIG' 2>/dev/null && echo OK")
        return r.second.contains("OK")
    }

    fun installInject(ctx: android.content.Context): Boolean {
        return try {
            val f = java.io.File(ctx.cacheDir, "lua_inject.ab")
            ctx.assets.open("lua_inject.ab").use { ins -> f.outputStream().use { ins.copyTo(it) } }
            backupOriginalLua()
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
            val cmd = "if [ -f '$LUA_ORIG' ]; then cp -f '$LUA_ORIG' '$LUA'; else cp -f '${f.absolutePath}' '$LUA'; fi; chmod 640 '$LUA' 2>/dev/null; " +
                    "rm -f '$CFG' '$LEGACY_CFG' '$BASE/ya_icon_req.ini' '$BASE/ya_charge_items.txt' '$BASE/ya_icons_status.txt' " +
                    "'$BASE/autopath.ini' '$BASE/logcfg.ini' '$BASE/yamap.ini' " +
                    "'$BASE/yabiome.ini' '$BASE/yafind.ini' '$BASE/yamarks.ini' '$BASE/ya_dbg.txt' " +
                    "'$BASE/ya_mapdata.txt' '$BASE/ya_mapexport.txt' '$BASE/ya_map.png' " +
                    "'$BASE/ya_map.raw' '$BASE/ya_map.raw.meta' '$BASE/ya_tiles.txt' " +
                    "'$BASE/ya_mapprobe.txt' 2>/dev/null; " +
                    "rm -rf '$MODDIR' '$BASE/ya_icons' 2>/dev/null; " +
                    "am force-stop $PKG; monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; echo OK"
            exec(cmd).second.contains("OK")
        } catch (e: Exception) { false }
    }
}
