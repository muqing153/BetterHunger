# -*- coding: utf-8 -*-
import UnityPy
env = UnityPy.load(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua.ab")
mscript = None
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    tt = obj.read_typetree()
    if tt["m_Name"] == "Main":
        mscript = tt["m_Script"]
        break
raw = mscript.encode("utf-8", errors="surrogateescape")
open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_Main_fixed.luac", "wb").write(raw)
print("saved", len(raw), "head", raw[:13].hex())
