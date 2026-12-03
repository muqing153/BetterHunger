# BetterHunger / YaAmulet 打包说明

本项目包含两部分：

- `ya_amulet_app/`：Android App（Compose / Kotlin），最终打包成 APK。
- `dsdata/`：游戏 Lua 注入包构建脚本，生成 `lua_inject.ab` 并复制到 App assets。

功能与逆向分析细节见 [`README_分析笔记.md`](./README_分析笔记.md)。

---

## 1. 环境要求

| 项目 | 要求 |
|---|---|
| JDK | 17 或更高（本机 Java 25 可用） |
| Android SDK | 需要 Platform 37 / Build Tools 37 |
| Gradle | 已生成 Wrapper，版本 9.6.1；首次构建可联网下载 |
| Python | 3.x（用于重建 Lua 注入包） |
| Python 依赖 | `UnityPy==1.25.4` |
| Lua 编译器 | `dsdata/lua53/luac53.exe`（已自带） |

SDK 路径配置在：

```properties
# ya_amulet_app/local.properties
sdk.dir=D:\AndroidSDK
```

换电脑时把 `sdk.dir` 改成当前机器的 Android SDK 路径。

---

## 2. 快速打包 Debug APK（可直接安装）

在本机已缓存 Gradle 9.6.1 的情况下：

```powershell
cd D:\jihuang\ya_amulet_app
.\gradlew.bat assembleDebug --offline
```

输出：

```text
D:\jihuang\ya_amulet_app\app\build\outputs\apk\debug\app-debug.apk
```

Debug 包使用默认调试签名，可直接安装。

安装到设备：

```powershell
D:\AndroidSDK\platform-tools\adb.exe install -r .\app\build\outputs\apk\debug\app-debug.apk
```

---

## 3. 打包 Release APK（未签名）

```powershell
cd D:\jihuang\ya_amulet_app
.\gradlew.bat assembleRelease --offline
```

输出：

```text
D:\jihuang\ya_amulet_app\app\build\outputs\apk\release\app-release-unsigned.apk
```

当前 `app/build.gradle.kts` 没有配置签名，所以 Release 产物是 **unsigned**，不能直接安装。

如需正式签名包，任选其一：

1. Android Studio：`Build > Generate Signed Bundle / APK`
2. 在 `app/build.gradle.kts` 增加 `signingConfigs` 后重新执行 `assembleRelease`
3. 用 `apksigner` 对 `app-release-unsigned.apk` 手动签名

---

## 4. 修改了 Lua 注入逻辑时：先重建 lua_inject.ab

如果只是改 Kotlin/UI，不需要执行这一步。  
如果改了 `dsdata/v5_snippet.lua`，必须先重建注入资源，再打 APK。

### 4.1 安装 Python 依赖

```powershell
python -m pip install UnityPy==1.25.4
```

### 4.2 生成 snippet

`v5_snippet.lua` 是当前维护版本；`transform_v5.py` 会把它复制为构建脚本使用的 `v5_full_snippet.lua`：

```powershell
cd D:\jihuang
python dsdata\transform_v5.py
```

### 4.3 编译并打包 lua.ab

```powershell
python dsdata\build_ab.py dsdata\v5_full_snippet.lua v5
```

产物：

```text
D:\jihuang\dsdata\out_v5\lua.ab
```

构建脚本会做：

1. `lua_dec.lua` + snippet 合并
2. `lua53/luac53.exe` 编译
3. UnityPy 将字节码写回原始 `lua.ab` 中的 `Main` TextAsset
4. LZ4 打包输出 `out_v5/lua.ab`

### 4.4 复制到 App assets

```powershell
Copy-Item -LiteralPath .\dsdata\out_v5\lua.ab `
  -Destination .\ya_amulet_app\app\src\main\assets\lua_inject.ab -Force
```

然后再执行第 2 节的 APK 打包命令。

建议改动 Lua 后用 `clean` 确保资源重新合并：

```powershell
cd D:\jihuang\ya_amulet_app
.\gradlew.bat clean assembleDebug --offline
```

---

## 5. 常用命令汇总

```powershell
# 打 Debug APK
cd D:\jihuang\ya_amulet_app
.\gradlew.bat assembleDebug --offline

# 打 Release 未签名 APK
.\gradlew.bat assembleRelease --offline

# 安装 Debug APK
D:\AndroidSDK\platform-tools\adb.exe install -r .\app\build\outputs\apk\debug\app-debug.apk

# 重建 Lua 注入包
cd D:\jihuang
python dsdata\transform_v5.py
python dsdata\build_ab.py dsdata\v5_full_snippet.lua v5
Copy-Item -LiteralPath .\dsdata\out_v5\lua.ab `
  -Destination .\ya_amulet_app\app\src\main\assets\lua_inject.ab -Force
```

---

## 6. 常见问题

### 6.1 `SDK location not found`

检查 `ya_amulet_app/local.properties`：

```properties
sdk.dir=D:\AndroidSDK
```

改成实际 SDK 路径，路径分隔符用 `/` 或 `\\`。

### 6.2 `--offline` 下依赖下载失败

首次在新机器构建时去掉 `--offline`：

```powershell
.\gradlew.bat assembleDebug
```

联网下载依赖后，以后可继续用 `--offline`。

### 6.3 `compileSdk 37` 找不到

用 SDK Manager 安装：

- Android Platform 37
- Android Build Tools 37.0.0

### 6.4 APK 里注入资源没更新

确认已执行：

```powershell
Copy-Item -LiteralPath .\dsdata\out_v5\lua.ab `
  -Destination .\ya_amulet_app\app\src\main\assets\lua_inject.ab -Force
```

然后执行：

```powershell
.\gradlew.bat clean assembleDebug --offline
```

### 6.5 安装提示签名冲突

Debug/Release 或旧包签名不同会导致：

```text
INSTALL_FAILED_UPDATE_INCOMPATIBLE
```

先卸载旧包再安装：

```powershell
D:\AndroidSDK\platform-tools\adb.exe uninstall com.ya.amulet
D:\AndroidSDK\platform-tools\adb.exe install -r .\app\build\outputs\apk\debug\app-debug.apk
```

---

## 7. 产物位置

| 文件 | 说明 |
|---|---|
| `ya_amulet_app\app\build\outputs\apk\debug\app-debug.apk` | Debug APK，可直接安装 |
| `ya_amulet_app\app\build\outputs\apk\release\app-release-unsigned.apk` | Release 未签名 APK |
| `dsdata\out_v5\lua.ab` | 重建的 Lua 注入包 |
| `ya_amulet_app\app\src\main\assets\lua_inject.ab` | App 内最终注入资源 |

---

## 8. 运行前注意

- App 需要 ROOT 权限，用于替换游戏 `luadata/lua.ab`。
- 游戏包名：`com.tencent.dontstarve`
- 自动寻路改为快速双击/双触地图位置；不再检测鼠标，纯触屏也可使用。
- Lua 模块导入/启停/删除后需重启游戏生效。
