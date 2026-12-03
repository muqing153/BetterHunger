# -*- coding: utf-8 -*-
import re
path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua"
lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
s = "\n".join(lines)
rep = []

kws = ["Walkto", "WalkTo", "walkto", "OnMoveToPos", "MoveToPos", "MoveToWorld", "MoveTo(",
       "PathFind", "FindPath", "PathFinding", "SetDestination", "DoPathFinding", "GotoPos",
       "GoToPos", "OnClickGround", "GroundClick", "OnClickScene", "SceneClick", "DoMove",
       "MoveToPosition", "Self:Move", "SetMovePos", "MoveTarget", "NavMesh", "navigation",
       "A星", "Astarpath", "WalkToPos", "UnitWalk", "RequestMove", "PlayActionReq"]

rep.append("=== 关键词出现次数 ===")
for k in kws:
    c = s.count(k)
    if c:
        rep.append("  %-16s %d" % (k, c))

# 打印关键函数的实现样本
def show(kw, maxhits=6, span=14):
    rep.append("\n########## %s ##########" % kw)
    p = re.compile(re.escape(kw))
    n = 0
    for i, ln in enumerate(lines):
        if p.search(ln):
            n += 1
            if n > maxhits:
                rep.append("  ...(more)"); break
            rep.append("--- L%d ---" % (i + 1))
            for j in range(max(0, i - 1), min(len(lines), i + span)):
                rep.append("%6d| %s" % (j + 1, lines[j]))

for kw in ["Walkto", "OnMoveToPos", "MoveToPos", "SetDestination", "DoPathFinding",
           "GotoPos", "OnClickGround", "UnitManager.Self:Move", "MiniMapPathFindingHelper"]:
    show(kw)

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\pathfind_report.txt", "w", encoding="utf-8", errors="replace").write("\n".join(rep))
print("done")
