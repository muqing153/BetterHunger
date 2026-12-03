# -*- coding: utf-8 -*-
import re
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []
rep.append("总行数: %d" % len(lines))

def grep(regex, before=0, after=35, maxhits=6, label=None):
    rep.append("\n\n########## %s ##########" % (label or regex))
    pat = re.compile(regex)
    hits = 0
    for i, ln in enumerate(lines):
        if pat.search(ln):
            hits += 1
            if hits > maxhits:
                rep.append("  ...(more)")
                break
            rep.append("--- 行 %d ---" % (i+1))
            for j in range(max(0, i-before), min(len(lines), i+after)):
                rep.append("%6d| %s" % (j+1, lines[j]))

grep(r"function\s+\w+[.:]FindItemEquip", after=40, label="FindItemEquip 定义")
grep(r"function\s+\w+[.:]FindItem\b", after=45, label="FindItem 定义")
grep(r"FindItemEquip\s*=", after=30, label="FindItemEquip 赋值(匿名)")
grep(r"function\s+\w+[.:]GetInventory", after=50, label="GetInventory 定义")
grep(r"local\s+bagData\s*=|bagData\s*=\s*require|bagData\s*=\s*BagData|BagData\.Instance|bagData\s*=", after=6, label="bagData 来源")

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\func_report2.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
