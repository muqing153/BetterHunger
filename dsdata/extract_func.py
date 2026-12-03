# -*- coding: utf-8 -*-
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []
rep.append("总行数: %d" % len(lines))

def show(kw, before=2, after=30, maxhits=4):
    rep.append("\n========== [%s] ==========" % kw)
    hits = 0
    for i, ln in enumerate(lines):
        if kw in ln:
            hits += 1
            if hits > maxhits: break
            rep.append("--- 行 %d ---" % (i+1))
            for j in range(max(0, i-before), min(len(lines), i+after)):
                rep.append("%5d| %s" % (j+1, lines[j]))
    if hits == 0:
        rep.append("  （未找到）")

for kw in ["function.*IsEquipBuildAmulet", "IsEquipBuildAmulet", "CheckBlackAmulet", "yellowamulet", "amuletsp"]:
    import re
    rep.append("\n\n########## 关键词: %s ##########" % kw)
    try:
        pat = re.compile(kw)
    except:
        pat = None
    hits = 0
    for i, ln in enumerate(lines):
        matched = pat.search(ln) if pat else (kw in ln)
        if matched:
            hits += 1
            if hits > 5: break
            rep.append("--- 行 %d ---" % (i+1))
            for j in range(max(0, i-2), min(len(lines), i+28)):
                rep.append("%5d| %s" % (j+1, lines[j]))

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\func_report.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done, lines", len(lines))
