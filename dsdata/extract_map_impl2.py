# -*- coding: utf-8 -*-
import re
from collections import Counter
path = r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_dec.lua"
lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
s = "\n".join(lines)
rep = []

# MiniMap C# 方法调用统计
methods = Counter(re.findall(r'(?:MiniMap|Minimap)[.:]([A-Za-z_]\w*)\s*\(', s))
rep.append("=== WorldMap.MiniMap 上用到的 C# 方法(调用频次) ===")
for k, v in methods.most_common(40):
    rep.append("  MiniMap.%s  x%d" % (k, v))

rep.append("\n=== MiniMapGenerator / WorldPos2Mini / GetMiniMapPos 相关行 ===")
for kw in ["MiniMapGenerator", "WorldPos2Mini", "GetMiniMapPos", "RefreshAllIconPos", "MinimapTex", "MinimapImgScale"]:
    n = 0
    for i, ln in enumerate(lines):
        if kw in ln:
            rep.append("  L%d| %s" % (i + 1, ln.strip()[:160])); n += 1
            if n >= 4: break

# IconType 枚举
rep.append("\n=== IconType 枚举定义 ===")
for i, ln in enumerate(lines):
    if re.search(r'IconType\s*=\s*\{', ln):
        for j in range(i, min(len(lines), i + 40)):
            rep.append("%6d| %s" % (j + 1, lines[j]))
        break
else:
    rep.append("  (未找到 IconType = { )")

def dump(sig, maxlines=40):
    for i, ln in enumerate(lines):
        if 'function' in ln and sig in ln:
            rep.append("\n===== %s (行%d) =====" % (ln.strip(), i + 1))
            for j in range(i, min(len(lines), i + maxlines)):
                rep.append("%6d| %s" % (j + 1, lines[j]))
                if j > i + 3 and re.match(r'\s{0,4}function\s', lines[j]) and sig not in lines[j]:
                    break
            return
    rep.append("  (未找到 %s)" % sig)

for sig in ["MiniMapWnd:InitGestures", "MinimapIconItem:PreProcessPosition",
            "LockItemIntoScreen(", "ShowPlayerIconOnBorder",
            "MiniMapComPanel:GetIconByData"]:
    dump(sig, maxlines=34)

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\map_impl2.txt", "w", encoding="utf-8", errors="replace").write("\n".join(rep))
print("done")
