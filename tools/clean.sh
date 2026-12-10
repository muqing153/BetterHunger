#!/system/bin/sh
# 恢复饥困荒野原版 lua.ab，并删除所有 BetterHunger 注入产物
FILES=/sdcard/Android/data/com.tencent.dontstarve/files
LUA=$FILES/luadata/lua.ab
cp -f /data/local/tmp/lua_original.ab "$LUA"
chmod 640 "$LUA" 2>/dev/null
rm -f "$FILES/yaadd.ini" "$FILES/yacharge.ini" "$FILES/autopath.ini" "$FILES/logcfg.ini" "$FILES/yamap.ini" \
      "$FILES/yaarchives.ini" "$FILES/yabiome.ini" "$FILES/yafind.ini" "$FILES/yamarks.ini" \
      "$FILES/ya_dbg.txt" "$FILES/ya_slotprobe.txt" \
      "$FILES/ya_mapdata.txt" "$FILES/ya_mapexport.txt" "$FILES/ya_map.png" "$FILES/ya_map.raw" "$FILES/ya_map.raw.meta" \
      "$FILES/ya_archives.json" "$FILES/ya_archives.txt"
rm -rf "$FILES/yamodules"
am force-stop com.tencent.dontstarve
echo CLEAN_DONE
