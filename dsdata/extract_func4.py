# -*- coding: utf-8 -*-
import re
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []

def grep(regex, before=1, after=14, maxhits=8, label=None):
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

# ItemType 枚举定义
grep(r"ItemType\s*=\s*\{", after=25, label="ItemType 枚举定义")
# FindItemByIndex 用法（装备槽索引）
grep(r"FindItemByIndex\(", before=2, after=5, maxhits=12, label="FindItemByIndex 用法")
# 装备槽/项链/护符
grep(r"SetArmorState|SetWeaponState|SetEquip|EquipSlot|SlotType|项链|护符槽", after=12, maxhits=6, label="装备槽相关函数")

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\func_report4.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
