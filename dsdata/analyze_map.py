# -*- coding: utf-8 -*-
import re
from collections import Counter, OrderedDict

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua"
s = open(path, encoding="utf-8", errors="replace").read()
lines = s.split("\n")
rep = []

# 1) 列出所有模块名，筛选含 map 的
mods = []  # (idx, line_no, name)
for i, ln in enumerate(lines):
    m = re.search(r'__DISTILLER:define\("([^"]+)"', ln)
    if m:
        mods.append((i, m.group(1)))

map_mods = [(i, n) for (i, n) in mods if re.search(r'(?i)map', n)]
rep.append("=== 所有含 map 的模块 (%d 个) ===" % len(map_mods))
for i, n in map_mods:
    rep.append("  L%-7d %s" % (i + 1, n))

# 2) 关键标识符出现次数
keys = ["MiniMap", "BigMap", "WorldMap", "MapModel", "MapManager", "MapData", "MapTile",
        "MapPanel", "MapWnd", "MapWindow", "MapMark", "MapMarker", "MinimapModel", "MapIcon",
        "GetWorldPos", "WorldToTile", "TileToWorld", "GetMapData", "GetTile", "MapPos",
        "GetMiniMap", "Minimap", "MapView", "CurMap", "Explore", "fog", "Fog"]
cnt = {k: s.count(k) for k in keys}
rep.append("\n=== 关键标识符出现次数 ===")
for k in keys:
    if cnt[k]:
        rep.append("  %-16s %d" % (k, cnt[k]))

# 3) 打印地图模块内的函数定义
def module_block(start_idx):
    # from start_idx to next __DISTILLER:define
    end = len(lines)
    for j in range(start_idx + 1, len(lines)):
        if '__DISTILLER:define(' in lines[j]:
            end = j; break
    return start_idx, end

rep.append("\n=== 地图相关模块的函数清单 ===")
for i, n in map_mods:
    st, en = module_block(i)
    funcs = []
    for j in range(st, en):
        mm = re.search(r'function\s+([\w.:]+)\s*\(', lines[j])
        if mm:
            funcs.append(mm.group(1))
    if funcs:
        rep.append("\n-- %s  (行%d-%d)" % (n, st + 1, en))
        rep.append("   函数: " + ", ".join(funcs[:60]))

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\map_report.txt", "w", encoding="utf-8", errors="replace").write("\n".join(rep))
print("done; map modules:", len(map_mods))
print("counts:", {k: cnt[k] for k in keys if cnt[k]})
