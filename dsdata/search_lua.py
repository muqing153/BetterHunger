# -*- coding: utf-8 -*-
import UnityPy, os

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua.ab"
env = UnityPy.load(path)
main = ""
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    tt = obj.read_typetree()
    if tt["m_Name"] == "Main":
        main = tt["m_Script"]
        break

rep = []
rep.append("Main lua 长度: %d" % len(main))
kws = ["磨光", "魔光", "护符", "amulet", "Amulet", "yellowamulet", "magiluminescence", "Magiluminescence"]
for kw in kws:
    idx = 0; n = 0; samples = []
    while n < 8:
        i = main.find(kw, idx)
        if i < 0: break
        samples.append(main[max(0,i-50):i+50].replace("\n","\\n"))
        idx = i + len(kw); n += 1
    rep.append("\n[%s] 出现次数约 %d" % (kw, main.count(kw)))
    for s in samples:
        rep.append("    ..." + s)

with open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_report.txt","w",encoding="utf-8",errors="replace") as f:
    f.write("\n".join(rep))
with open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_main.txt","w",encoding="utf-8",errors="replace") as f:
    f.write(main)
print("done, main len", len(main))
