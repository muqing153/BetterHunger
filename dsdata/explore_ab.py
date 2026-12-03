# -*- coding: utf-8 -*-
import sys, io
import UnityPy

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese.ab"
env = UnityPy.load(path)

# 统计对象类型
from collections import Counter
cnt = Counter()
textassets = []
for obj in env.objects:
    cnt[obj.type.name] += 1
    if obj.type.name in ("TextAsset",):
        try:
            d = obj.read()
            name = getattr(d, "m_Name", "")
            textassets.append((obj, name, d))
        except Exception as e:
            pass

print("对象类型统计:", dict(cnt))
print("TextAsset 数量:", len(textassets))
for obj, name, d in textassets:
    print("  -", name)

# 搜索“磨光”
target = "磨光"
for obj, name, d in textassets:
    try:
        # 尝试多种取文本方式
        txt = None
        for attr in ("m_Script", "text", "script"):
            if hasattr(d, attr):
                v = getattr(d, attr)
                if isinstance(v, bytes):
                    try:
                        txt = v.decode("utf-8", errors="ignore")
                    except:
                        pass
                elif isinstance(v, str):
                    txt = v
                if txt:
                    break
        if txt and target in txt:
            print(f"\n=== 命中文件 {name} ===")
            idx = 0
            while True:
                i = txt.find(target, idx)
                if i < 0:
                    break
                print(f"  ...{txt[max(0,i-60):i+40]}...")
                idx = i + 1
    except Exception as e:
        print("err", name, e)
