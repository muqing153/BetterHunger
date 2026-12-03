# -*- coding: utf-8 -*-
import re
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []

def grep(regex, before=0, after=10, maxhits=6, label=None):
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

grep(r"AddEventListener|EventListener\(", after=6, maxhits=5, label="事件监听 AddEventListener")
grep(r"GameApp\.Instance:Add|AddUpdate|AddTimer|RegisterUpdate", after=6, maxhits=6, label="添加Update/Timer")
grep(r"BagData.{0,40}Update|UpdateBag|OnBag|OnInventory|BagDataChange|BagUpdate", after=8, maxhits=8, label="背包更新相关")
grep(r"function\s+\w+[:.]OnEnter|EnterHome|OnLevelLoaded|PlayerReady|OnEnterWorld|InitPlayer", after=8, maxhits=6, label="进入世界/家园")

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\inject_report.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
