# BetterHunger · 饥困荒野 辅助 — 分析笔记与源码归档

> 归档位置：`D:\jihuang`　最后更新：2026-12-03
> 用途：保存逆向分析结论、注入片段、构建脚本与 App 源码，便于后续重写/维护。

## 1. 基本信息
- 游戏：《饥困荒野》 `com.tencent.dontstarve`（Unity + FairyGUI UI + il2cpp + xLua/Lua 5.3）
- 辅助 App：**BetterHunger** 包名 `com.ya.amulet`（Kotlin + Jetpack Compose + Material3，root 注入器）
- 注入原理：root 把改好的 `lua.ab`（游戏 Lua 主脚本 `Main` TextAsset）复制到
  `/sdcard/Android/data/com.tencent.dontstarve/files/luadata/lua.ab`，再 `am force-stop` + `monkey` 重启游戏。
- 存档不受注入影响；`luadata/lua.ab.bak_1.30.1` 为原版备份（11,778,950 B，md5 `f287ce39`）。

## 2. 构建链（dsdata）
- `v5_snippet.lua`：当前维护的完整注入片段（v2 头部 + v5 优化尾部）。
- `transform_v5.py`：复制 `v5_snippet.lua` → `v5_full_snippet.lua`（保留旧构建入口）。
- `build_ab.py`：路径自动取脚本所在目录；`lua_dec.lua` + snippet → `lua53\luac53.exe` 编译 → UnityPy 写回 `lua.ab` 的 `Main` TextAsset → lz4 打包 `out_v5\lua.ab`。
- 构建命令：`python dsdata\transform_v5.py && python dsdata\build_ab.py dsdata\v5_full_snippet.lua v5`，产物复制到 `ya_amulet_app\app\src\main\assets\lua_inject.ab`。
- 工具：`lua53/luac53.exe`、`unluac.jar`、UnityPy 1.25.4、Python3。

## 3. 注入/挂钩机制（关键）
- 自定义模块系统：`__DISTILLER.FACTORIES/define/require`。
- 窗口/组件主模块 `require` 返回 nil，真正的类在全局变量（由 `*Auto` 工厂 return）→ 必须包装 `*Auto` 工厂 + 补丁全局类。
- 可靠生命周期：`contentInit` 在窗口 `ctor` 必被调用（lua_dec.lua ~9422/9428）；`OnInit` 不可靠。
- 窗口：
  - `UI/MainWnd/LeftTopMapWnd/LeftTopMapWndAuto`（全局 `LeftTopMapWnd`）
  - `UI/MiniMap/MiniMapWnd/MiniMapWndAuto`（全局 `MiniMapWnd`，**大地图界面**）
- 触摸事件：用 `context.inputEvent.position`（`Stage.inst.touchPosition` 在 onTouchEnd 已失效）。

## 4. 寻路（自动寻路模块）
- 寻路 API：`GameApp.Instance.LevelManager.WorldMap.WorldMapManager.PathFinding:FindPathToArea(start, targetWP, radius)` → 返回 Vector3 路径点列表（`.Count`，0 基）。
- 移动：`Host.State:OnHeroPathfinding(CS.HeroPathfindingInfo{ArriveRd=1.5, EndPos=wp})`；`Host = GameApp.Instance.GameData.Self.PlayerSelf`。
- 坐标：`MiniMap:WorldPos2MiniInt100(world)` / `MiniMap:Mini2WorldPos(local)`；`layer0:GlobalToLocal(fguiPos)`。
- 路线绘制：线贴图 `ui://SandBox/AdventureShopUnLockLineItem`，挂 `panel.ui_layer0`；用 `SetSize/SetXY/rotation`，`UIObjPool` 复用；角色移动“到哪删哪”。
- 【v5 双击优化】**快速双击/双触地图位置才移动**（不再检测鼠标）：
  - 通过 FairyGUI `onTouchBegin/onTouchMove/onTouchEnd` 挂到 `ui_minimap_com`，触屏双击与鼠标左键双击都可用。
  - 两次抬起间隔 ≤0.45 秒、位移 ≤36px，且都落在 `mapload` 区域内才算有效双击；拖动 >20px 被忽略。
  - UI→local：`layer0:GlobalToLocal(ip)`；local→world：`MiniMap:Mini2WorldPos`。
  - 寻路延迟 0.02 秒到定时器执行，避免卡住输入帧；日志：`PATHTAP_DBL ok=... wp=(x,z)`、首次点击 `dbl_first`、区外 `dbl_out`。
- 【v5 防卡顿】
  - `logcfg.ini` / `yacharge.ini` / `autopath.ini` / `yabiome.ini` 统一 1 秒 TTL 缓存，不再在热定时器里反复读文件。
  - 删除了 50ms 的鼠标右键轮询；双击事件驱动，无轮询开销。
  - 寻路防抖：0.15 秒内重复、1.2 秒内同一目标忽略；路径点最多 256 个；不可达时清理旧路线。
  - **修复打开大地图瞬间卡死**：沙盒地图的反射探测/文件写入从 `MiniMapWnd` 打开路径移除，改为进入世界后延迟 3 秒且地图不可见时才启动；每批默认 4 行、间隔 0.8 秒（由 `yamap.ini` 调整）。
- 限制：需要**双击**同一位置；单击/拖动不会移动。
- 注意：`v2_snippet.lua` 里的 `addPathListener`（单击 onTouchEnd 版）及 v5 旧右键轮询代码均已删除。

## 5. 地图逻辑（沙盒地图渐进加载）
- 旧方案（已删除）：抓 `MinimapTex`（RenderTexture 2048×2048）再 `EncodeToPNG`。本引擎 xLua 没有 `Texture2D:EncodeToPNG`，`ImageConversion` 不可用；`ReadPixels/Apply` 虽能读到像素，但要整图回传很重，且只能看到已探索区域。
- 新方案：地图本质是瓦片网格。注入脚本识别到沙盒世界后，直接读瓦片数据并按行渐进导出，App 用数据渲染，**不依赖渲染纹理、不需要打开大地图**。
  - 尺寸来源：`LevelManager.WorldMap.WorldMapManager.worldGen.MapWidth / MapHeight`（兜底 256×256，上限 1024×1024）。
  - 坐标：`x0=-floor(W/2)`, `y0=-floor(H/2)`；逐行导出到 `files/ya_tiles.txt`。
  - 瓦片接口运行时探测：优先 `worldGen` / `mapBuild` 上的 `GetTileType/GetTile/GetTerrain/GetBiome/...`，
    尝试整数坐标、Vector2、Vector3、`TileSize` 缩放后的 Vector3 四种调用形式；再退到 `IsOcean/IsWater`。
  - 探测报告写入 `files/ya_mapprobe.txt`（含反射出的成员名），App 地图页会显示，便于后续精确适配。
  - 文件格式：`H|YAMAP2|W|H|X0|Y0|mode|done|world|strategy`、`T|id|name`、`R|y|x0|id:count,...`（行程编码）。
  - 节流：`yamap.ini` 的 `batch`（默认 4 行/tick）与 `interval`（默认 0.8s）；导出完成写 `done=1`。
- 坐标换算（寻路仍在用，游戏自带已验证）：
  - `ScreenPos2FuiPosNoGC(x,y)`：Unity 屏幕→FairyGUI；`InputPos2ScreenPos(inputPos)`：FairyGUI→Unity 屏幕。
  - `WorldMapManager.ScreenToWorldPos(screenPos, height)` / `FuiPos2WorldPos(fuiPos, y, height)`。
  - `MiniMap:WorldPos2MiniInt100(world)` / `MiniMap:Mini2WorldPos(local)`。
- 沙盒判定：`CurLevelData.CurPlayModel` 为 `Starve.WorldType.WorldCommon / WorldPersonal`。

## 6. 配置文件（游戏 files 目录，`Application.persistentDataPath`）
- `yacharge.ini`：`threshold / count / enabled`（魔光护符充能）
- `autopath.ini`：`enabled`
- `yamap.ini`：`enabled / batch / interval`（沙盒地图渐进导出节流参数）
- `logcfg.ini`：`log`
- `yamodules/enabled.txt`、`yamodules/*.lua`：App 导入的 Lua 模块（逗号分隔启用 id）
- 产物：`ya_tiles.txt`（瓦片地图数据）、`ya_mapprobe.txt`（瓦片接口探测报告）、`ya_dbg.txt`（调试日志）

## 7. App（BetterHunger）要点
- 文件：`MainActivity.kt`（UI/模块/Shell root 封装）、`FloatingLogService.kt`（悬浮日志球）、`SandboxMapViewer.kt`（瓦片地图数据解析/渲染/自动刷新）。
- 模块：①魔光护符自动充能 ②自动寻路（快速双击/双触地图）③沙盒地图加载 ④Lua 模块（导入/导出/启停 `.lua` 脚本）。
- 「补丁与注入」卡片只负责：安装/更新注入并重启、**恢复原版（删除所有注入）**。
- 「Lua 模块」模块：导入一个或多个 `.lua` 文件，App 内部保存；启停/删除会同步到游戏 `files/yamodules/*.lua` + `enabled.txt`；重启游戏后由注入器 `load()` 加载。导出为 `.lua` 文本（单模块或全部合并）。
- 自动寻路页面不再检测鼠标；提示“快速双击/双触地图位置”即可寻路，触屏设备可直接使用。
- 注入资源：`assets/lua_inject.ab`（v5 注入版）、`assets/lua_original.ab`（原版，md5 `f287ce39`，用于恢复）。
- Shell：`/system/bin/su -c` 执行；`LUA=/sdcard/Android/data/com.tencent.dontstarve/files/luadata/lua.ab`。

## 8. 已知限制 / 下一步
- 沙盒地图：瓦片接口名由运行时探测；若首测 `ya_mapprobe.txt` 里 `chosen=NONE`，把该文件带回，按实际反射成员补精确调用。
- `IsOcean` 兜底只能区分海/陆；群系细分依赖游戏暴露的瓦片类型接口。
- 寻路需快速双击同一位置；单击/拖动不会移动（不加长按）。
- 世界数据程序化生成，静态配置无坐标；瓦片数据由游戏运行时生成后导出。

## 9. 目录索引
- `D:\jihuang\dsdata\`　分析工作区
  - `lua_dec.lua` 游戏反编译主脚本（核心，用于改注入）
  - `lua.ab` 原版游戏 lua.ab；`out_v4\lua.ab` 当前注入产物
  - `v2_snippet.lua`（历史）、`v4_snippet.lua`（历史产物）、`v5_snippet.lua` / `v5_full_snippet.lua`（当前）；`transform_v5.py`、`build_ab.py` 构建
  - `lua53\` luac 编译器；`unluac.jar` 反编译
  - `*.py` 分析脚本；`*report*.txt` 分析报告；`*.ini` 配置
- `D:\jihuang\ya_amulet_app\`　BetterHunger 完整源码（不含 build/.gradle）
- `D:\jihuang\tools\`　`clean.sh`、`clean_all_inject.ps1`（一键恢复原版/删注入）
