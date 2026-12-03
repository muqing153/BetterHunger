# 一键删除饥困荒野(BetterHunger)所有注入，恢复原版 lua.ab
$adb  = "D:\platform-tools\adb.exe"
$orig = "C:\Users\19669\AppData\Local\Temp\dsdata\lua.ab"
$sh   = "C:\Users\19669\codearts\饥困荒野-辅助\clean.sh"

Write-Host "设备列表："
& $adb devices

& $adb push $orig /data/local/tmp/lua_original.ab
& $adb push $sh   /data/local/tmp/clean.sh
& $adb shell su -c "sh /data/local/tmp/clean.sh"

Write-Host "完成（看到 CLEAN_DONE 即成功）。"
