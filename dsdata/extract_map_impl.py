# -*- coding: utf-8 -*-
import re
path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua"
lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
s = "\n".join(lines)
rep = []

def dump_func(sig_sub, maxlines=50, before=0):
    """找到包含 sig_sub 的 function 定义行，打印其后若干行"""
    for i, ln in enumerate(lines):
        if 'function' in ln and sig_sub in ln:
            rep.append("\n===== %s  (行%d) =====" % (ln.strip(), i + 1))
            cnt = 0
            j = i
            while j < len(lines) and cnt < maxlines:
                rep.append("%6d| %s" % (j + 1, lines[j]))
                # 粗略：遇到下一个顶层 function 且已过至少3行则停
                if j > i + 3 and re.match(r'\s{0,4}function\s', lines[j]) and sig_sub not in lines[j]:
                    break
                j += 1; cnt += 1
            return
    rep.append("  (未找到 %s)" % sig_sub)

# 坐标/渲染核心
for sig in ["MiniMapComPanel:GetPlayerSelfPos", "MiniMapComPanel:GetGlobalPosByWorld",
            "MiniMapComPanel:UpdateMiniMapPos", "MiniMapComPanel:SetMinimapScale",
            "MiniMapComPanel:Init(", "MiniMapComPanel:UpdateMiniIconPos",
            "MiniMapComPanel:StartDragMap", "MiniMapComPanel:MoveToPos"]:
    dump_func(sig, maxlines=48)

# 缩放/旋转/手势
for sig in ["MiniMapWnd:SetScale", "MiniMapWnd:InitZoom", "function Zoom",
            "MiniMapWnd:OnRotationChange", "function SetRotation"]:
    dump_func(sig, maxlines=40)

# 标记数据网络
for sig in ["On_Server_Map_Mark_Notify", "On_Server_Map_Mark_Rsp", "ChangeMarkInfoToIcon"]:
    dump_func(sig, maxlines=40)

# 世界坐标/地图尺寸相关常量与函数
rep.append("\n\n===== 世界/地图尺寸、坐标相关标识 =====")
pats = ["WorldSize", "GetWorldSize", "MapScale", "TileSize", "WorldMapScale", "MapWidth",
        "MapHeight", "MAP_SIZE", "GetWorldPos", "WorldPosTo", "GetMapPos", "TileToWorld",
        "GetTilePos", "WORLD_SIZE", "MAP_SCALE"]
for p in pats:
    c = s.count(p)
    if c:
        rep.append("\n-- %s (%d次) --" % (p, c))
        n = 0
        for i, ln in enumerate(lines):
            if p in ln:
                rep.append("   L%d| %s" % (i + 1, ln.strip()[:150]))
                n += 1
                if n >= 5: break

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\map_impl.txt", "w", encoding="utf-8", errors="replace").write("\n".join(rep))
print("done")
