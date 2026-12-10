# -*- coding: utf-8 -*-
"""Build an injected lua.ab from lua_dec.lua + a Lua snippet.

Usage: python build_ab.py [snippet.lua] [tag]
Defaults: v5_full_snippet.lua / v5
Paths are resolved relative to this script (with the old temp dir as fallback).
"""
import os
import subprocess
import sys
import UnityPy

HERE = os.path.dirname(os.path.abspath(__file__))
base = HERE
if not os.path.exists(os.path.join(base, "lua_dec.lua")):
    sys.exit("未找到 %s/lua_dec.lua，请在 dsdata 目录下执行构建" % base)

snippet = sys.argv[1] if len(sys.argv) > 1 else os.path.join(base, "v5_full_snippet.lua")
tag = sys.argv[2] if len(sys.argv) > 2 else "v5"

base_lua = open(os.path.join(base, "lua_dec.lua"), "rb").read()
snip = open(snippet, "rb").read()
merged = base_lua + b"\n" + snip
mfile = os.path.join(base, "lua_dec_%s.lua" % tag)
open(mfile, "wb").write(merged)

luac = os.path.join(base, "lua53", "luac53.exe")
luacout = os.path.join(base, "%s.luac" % tag)
r = subprocess.run([luac, "-o", luacout, mfile], capture_output=True)
print("luac rc=", r.returncode, "err=", r.stderr[:300])
if r.returncode != 0:
    sys.exit(1)
new = open(luacout, "rb").read()
print("luac size=", len(new))

newstr = new.decode("utf-8", "surrogateescape")
env = UnityPy.load(os.path.join(base, "lua.ab"))  # always based on the original lua.ab
n = 0
for o in env.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            tt["m_Script"] = newstr
            o.save_typetree(tt)
            n += 1
outdir = os.path.join(base, "out_%s" % tag)
os.makedirs(outdir, exist_ok=True)
env.save(pack="lz4", out_path=outdir)
p = os.path.join(outdir, "lua.ab")
print("patched=", n, "ab size=", os.path.getsize(p))

e2 = UnityPy.load(p)
for o in e2.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            b = tt["m_Script"].encode("utf-8", "surrogateescape")
            print("reload match=", b == new, "head=", b[:13].hex())
