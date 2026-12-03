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

# 尝试多种还原方式，找能产生正确 lua5.3 magic 的
candidates = {}
for err in ("surrogateescape", "surrogatepass"):
    try:
        candidates[err] = mscript.encode("utf-8", errors=err)
    except Exception as e:
        print("fail", err, e)

for k, raw in candidates.items():
    print(f"{k}: len={len(raw)} head={raw[:12].hex()} is_lua53={(raw[:5]==b'\\x1bLuaS')}")
    if raw[:5] == b"\x1bLuaS":
        open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_Main_fixed.luac", "wb").write(raw)
        print(f"  -> saved lua_Main_fixed.luac ({len(raw)} bytes)")
        # lua53 header: 1b4c7561 53 00 19 93 0d 0a 1a 0a
        print("  header bytes:", raw[:13].hex())
