# -*- coding: utf-8 -*-
import UnityPy, os, re

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese.ab"
outdir = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese_txt"
os.makedirs(outdir, exist_ok=True)
env = UnityPy.load(path)

texts = {}
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    tt = obj.read_typetree()
    name = tt["m_Name"]; script = tt["m_Script"]
    # 同名去重，用 path_id 区分
    key = f"{name}_{obj.path_id}"
    texts[key] = script
    fp = os.path.join(outdir, f"{name}_{obj.path_id}.txt")
    with open(fp, "w", encoding="utf-8") as f:
        f.write(script)
    print(f"saved {fp}  len={len(script)}")

# 搜索“磨光” 与 “护符”
for key, script in texts.items():
    for kw in ("磨光护符", "磨光", "护符"):
        if kw in script:
            print(f"\n### 在 [{key}] 中找到 '{kw}'")
            idx = 0; n = 0
            while n < 15:
                i = script.find(kw, idx)
                if i < 0: break
                seg = script[max(0,i-80):i+60].replace("\r","").replace("\n","\\n")
                print("   ...", seg)
                idx = i + len(kw); n += 1
