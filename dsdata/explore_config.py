# -*- coding: utf-8 -*-
import UnityPy
from collections import Counter

for fn in ["config.ab", "lua.ab"]:
    path = rf"C:\Users\19669\AppData\Local\Temp\dsdata\{fn}"
    env = UnityPy.load(path)
    cnt = Counter()
    named = []
    for obj in env.objects:
        cnt[obj.type.name] += 1
        if obj.type.name in ("TextAsset", "MonoBehaviour"):
            try:
                tt = obj.read_typetree()
                nm = tt.get("m_Name", "")
                if nm:
                    named.append((obj.type.name, nm, len(str(tt.get("m_Script","")))))
            except Exception as e:
                pass
    print(f"\n===== {fn} =====")
    print("类型统计:", dict(cnt))
    print("命名对象(前40):")
    for t, nm, ln in named[:40]:
        print(f"   {t}  name={nm}  scriptlen={ln}")
    if len(named) > 40:
        print(f"   ... 共 {len(named)} 个命名对象")
