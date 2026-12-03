# -*- coding: utf-8 -*-
import UnityPy, os, io

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\config.ab"
outdir = r"C:\Users\19669\AppData\Local\Temp\dsdata\config_txt"
os.makedirs(outdir, exist_ok=True)
env = UnityPy.load(path)

texts = {}
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    tt = obj.read_typetree()
    texts[tt["m_Name"]] = tt["m_Script"]

item = texts.get("resitem_globallistimp", "")

rep = []
rep.append("=== resitem_globallistimp 前 2000 字符 ===")
rep.append(item[:2000])
rep.append("\n总长度: %d  行数: %d" % (len(item), item.count("\n")+1))

kws = ["磨光", "护符", "Amulet", "AMULET", "amulet", "AMULET_", "Polished", "polished"]
rep.append("\n=== 关键词命中表 ===")
for kw in kws:
    hits = [nm for nm, s in texts.items() if kw in s]
    rep.append("关键词 '%s' 命中 %d 个表 -> %s" % (kw, len(hits), hits[:25]))

with open(os.path.join(outdir, "resitem_globallistimp.txt"), "w", encoding="utf-8", errors="replace") as f:
    f.write(item)

with open(r"C:\Users\19669\AppData\Local\Temp\dsdata\config_report.txt", "w", encoding="utf-8", errors="replace") as f:
    f.write("\n".join(rep))
print("done")
