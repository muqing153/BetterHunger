# -*- coding: utf-8 -*-
import re
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []

def grep(regex, before=2, after=18, maxhits=5, label=None):
    rep.append("\n\n########## %s ##########" % (label or regex))
    pat = re.compile(regex)
    hits=0
    for i,ln in enumerate(lines):
        if pat.search(ln):
            hits+=1
            if hits>maxhits: rep.append("  ...(more)"); break
            rep.append("--- 行 %d ---"%(i+1))
            for j in range(max(0,i-before),min(len(lines),i+after)):
                rep.append("%6d| %s"%(j+1,lines[j]))

grep(r"function self\.ActionUseItem|self\.ActionUseItem\s*=", before=1, after=25, maxhits=3, label="ActionUseItem 定义")
grep(r"MaxUseLeft|\.MaxUse\b|GetMaxUseLeft|MaxUsePercent|UseMax", after=6, maxhits=10, label="耐久上限字段")
grep(r"GameActionAddFuel|Addnightmarefuel|AddNightmare|ActionAddFuel|AddFuel\(", after=10, maxhits=8, label="加燃料动作调用")
grep(r"ClientUseItemReq", before=4, after=6, maxhits=6, label="ClientUseItemReq 发送")
grep(r"AddNightmareFuel|AddFuelTo|RefuelEquip|useon|UseOn|UseToTarget|UseTarget", after=8, maxhits=6, label="对目标加燃料")

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\fuel_report2.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
