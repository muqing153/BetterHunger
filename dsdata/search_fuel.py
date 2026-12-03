# -*- coding: utf-8 -*-
import re
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []

def grep(regex, before=1, after=10, maxhits=8, label=None):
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

grep(r"nightmarefuel|nightmare_fuel|NightmareFuel", after=8, maxhits=10, label="噩梦燃料 prefab")
grep(r"Recharge|ReFuel|Refuel|AddFuel|FuelValue|ChargeUp|充能|加燃料", after=10, maxhits=10, label="充能/加燃料")
grep(r"UsePercent|GetUsePercent|MaxUseLeft|\.UseLeft|UsePercent|耐久|percent", after=6, maxhits=10, label="耐久百分比字段")
grep(r"function\s+\w+[:.]UseItem|OnUseItem|UseItemTo|UseTo|ClientUse", after=10, maxhits=8, label="使用物品接口")
grep(r"yellowamulet|YellowAmulet|amuletsp", after=6, maxhits=6, label="魔光护符引用")

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\fuel_report.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
