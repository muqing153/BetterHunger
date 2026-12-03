# -*- coding: utf-8 -*-
import re
from collections import Counter
src = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua", encoding="utf-8", errors="replace").read()
lines = src.split("\n")
rep = []

# 1) 所有 GetInventory(Bag_Type.XXX) 的参数统计
cnt = Counter(re.findall(r"GetInventory\(\s*Bag_Type\.(\w+)", src))
rep.append("=== GetInventory(Bag_Type.X) 调用统计 ===")
for k,v in cnt.most_common():
    rep.append("  %-16s %d" % (k, v))

# 2) FindItemEquip / FindItem / FindItemNum 调用
for fn in ["FindItemEquip", "FindItem", "FindItemNum", "FindItemInWarehouse", "GetAllInventoryItem"]:
    hits = re.findall(r"\w+:" + fn + r"\([^)]*\)", src)
    rep.append("\n=== %s 调用（去重前5） ===" % fn)
    seen=set()
    for h in hits:
        if h in seen: continue
        seen.add(h)
        rep.append("  " + h)
        if len(seen)>=6: break

# 3) 物品字段访问模式：找 inventoryData 元素字段
rep.append("\n=== inventoryData / ItemLst 元素字段访问样本 ===")
# 找形如 for ... in pairs(inventoryData) 的块，看 data.XXX
pat = re.compile(r"(inv[A-Za-z]*Data|itemLst|ItemLst|inventoryData)")
# 统计常见字段
fields = Counter(re.findall(r"\b(?:data|item|v|it)\.(GlobalItemID|Prefab|Count|Index|Pos|BagIndex|Slot|ItemType|Id|ID|Uid|UUID)\b", src))
for k,v in fields.most_common():
    rep.append("  .%s : %d" % (k,v))

# 4) Equipbag 使用上下文
rep.append("\n=== Equipbag 使用上下文 ===")
hits=0
for i,ln in enumerate(lines):
    if "Equipbag" in ln:
        hits+=1
        if hits>6: break
        rep.append("--- 行 %d ---" % (i+1))
        for j in range(max(0,i-2), min(len(lines),i+8)):
            rep.append("%6d| %s" % (j+1, lines[j]))

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\func_report3.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
