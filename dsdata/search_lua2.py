# -*- coding: utf-8 -*-
import re

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_main.txt"
s = open(path, encoding="utf-8", errors="replace").read()

kws = ["inventory","Inventory","equipslots","equip","Equip","GetItems","FindItem",
       "IsItemEquipped","GetEquippedItem","ESLOT","GetItemBySlot","ItemContainer",
       "components.inventory","prefabname","GetPrefab","amulet","Amulet","neckslot",
       "GetPlayer","ThePlayer","player","GetComponent","GetEquipSlot","equipslot"]
rep = []
rep.append("lua Main 长度: %d" % len(s))
for kw in kws:
    c = s.count(kw)
    rep.append("\n### [%s] 次数=%d" % (kw, c))
    idx = 0; n = 0
    while n < 4:
        i = s.find(kw, idx)
        if i < 0: break
        seg = s[max(0,i-40):i+45].replace("\n","\\n").replace("\r","")
        rep.append("    ..." + seg)
        idx = i + len(kw); n += 1

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_api_report.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
