# -*- coding: utf-8 -*-
import UnityPy, os
base = r"C:\Users\19669\AppData\Local\Temp\dsdata"
new = open(base + r"\lua_inj.luac", "rb").read()
newstr = new.decode("utf-8", "surrogateescape")

env = UnityPy.load(base + r"\lua.ab")
n = 0
for o in env.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            tt["m_Script"] = newstr
            o.save_typetree(tt)
            n += 1
print("patched:", n)

os.makedirs(base + r"\outab", exist_ok=True)
env.save(pack="lz4", out_path=base + r"\outab")
print("outab files:", os.listdir(base + r"\outab"))
p = base + r"\outab\lua.ab"
print("new bundle size:", os.path.getsize(p))

env2 = UnityPy.load(p)
for o in env2.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            b = tt["m_Script"].encode("utf-8", "surrogateescape")
            print("reload Main: len=%d match=%s head=%s" % (len(b), b == new, b[:13].hex()))
