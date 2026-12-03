# -*- coding: utf-8 -*-
import UnityPy, os, inspect

base = r"C:\Users\19669\AppData\Local\Temp\dsdata"
src_ab = os.path.join(base, "lua.ab")
new_luac = open(os.path.join(base, "lua_inj.luac"), "rb").read()
new_str = new_luac.decode("utf-8", "surrogateescape")

env = UnityPy.load(src_ab)

# 统计 & 打补丁
patched = 0
names = []
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    tt = obj.read_typetree()
    nm = tt.get("m_Name", "")
    names.append(nm)
    if nm == "Main":
        tt["m_Script"] = new_str
        obj.save_typetree(tt)
        patched += 1
print("TextAssets:", names)
print("patched Main count:", patched)

# 保存方式探测
out_ab = os.path.join(base, "lua_new.ab")
saved = False
try:
    env.save(out_ab)
    saved = True
    print("env.save() ok")
except Exception as e:
    print("env.save() failed:", e)

if not saved:
    for packer in ("none", "lz4", "lzma"):
        try:
            env.save(packer=packer, out_path=out_ab)
            saved = True
            print("env.save(packer=%s) ok" % packer)
            break
        except Exception as e:
            print("packer", packer, "failed:", e)

if saved and os.path.exists(out_ab):
    print("new ab size:", os.path.getsize(out_ab))
    # 回读校验
    env2 = UnityPy.load(out_ab)
    ok = 0
    for obj in env2.objects:
        if obj.type.name != "TextAsset":
            continue
        tt = obj.read_typetree()
        if tt.get("m_Name") == "Main":
            back = tt["m_Script"].encode("utf-8", "surrogateescape")
            match = (back == new_luac)
            print("reload Main: len=%d match_luac=%s head=%s" % (len(back), match, back[:13].hex()))
            ok += 1
    print("reloaded Main count:", ok)
else:
    print("SAVE FAILED")
