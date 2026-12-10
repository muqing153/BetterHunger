# 一键删除饥困荒野(BetterHunger)所有注入，恢复原版 lua.ab
# 依赖：adb 在 PATH 中（或通过环境变量 $env:ADB 指定 adb 路径）
# 路径均相对本仓库解析，可直接在任意机器使用
$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$adb  = if ($env:ADB) { $env:ADB } else { "adb" }
$orig = Join-Path $repoRoot "dsdata\lua.ab"
$sh   = Join-Path $PSScriptRoot "clean.sh"

Write-Host "设备列表："
& $adb devices

& $adb push $orig /data/local/tmp/lua_original.ab
& $adb push $sh   /data/local/tmp/clean.sh
& $adb shell su -c "sh /data/local/tmp/clean.sh"

Write-Host "完成（看到 CLEAN_DONE 即成功）。"
