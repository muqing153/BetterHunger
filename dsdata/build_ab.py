# -*- coding: utf-8 -*-
"""Build an injected lua.ab WITHOUT recompiling the game's Lua.

正确做法：保留游戏“当前版本原版”的 Main 字节码原样，运行时用 load() 执行它，
再执行我们自己的功能片段。这样完全不改动游戏原始逻辑（加入世界等功能不会坏），
无论游戏怎么更新，只要喂给它“当前原版 lua.ab”即可。

Usage: python build_ab.py [snippet.lua] [tag] [original_lua.ab]
  - snippet  默认 v5_snippet.lua
  - tag      默认 v5
  - original 默认 current_original_lua.ab（不存在则回退 lua_original.ab）
"""
import os
import subprocess
import sys

import UnityPy

HERE = os.path.dirname(os.path.abspath(__file__))

snippet = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "v5_snippet.lua")
tag = sys.argv[2] if len(sys.argv) > 2 else "v5"
orig_path = sys.argv[3] if len(sys.argv) > 3 else os.path.join(HERE, "current_original_lua.ab")
if not os.path.exists(orig_path):
    orig_path = os.path.join(HERE, "lua_original.ab")

# 1) 从 pristine 原版 bundle 里取原始 Main 字节码
env = UnityPy.load(orig_path)
orig_bytes = None
for o in env.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            orig_bytes = tt["m_Script"].encode("utf-8", "surrogateescape")
if orig_bytes is None:
    sys.exit("Main not found in " + orig_path)
print("original:", orig_path, "Main bytes=", len(orig_bytes))

# 2) 生成 bootstrap：长括号内嵌原始字节码（原样，不重编译），load 后执行，再跑片段
def pick_long(bs):
    for n in range(0, 25):
        op = b"[" + b"=" * n + b"["
        cl = b"]" + b"=" * n + b"]"
        if cl not in bs and op not in bs:
            return op, cl
    return None

head = b"local __ya_s="
tail = (b"\nlocal __ya_f,__ya_e=load(__ya_s,'@lua_original','b')\n"
        b"if not __ya_f then error('YA load original failed: '..tostring(__ya_e)) end\n"
        b"__ya_f()\n")
snip = open(snippet, "rb").read()
esc = "".join("\\%03d" % x for x in orig_bytes)
boot = head + b'"' + esc.encode() + b'"' + tail + snip
print("embed: escaped, src bytes=", len(boot))

mfile = os.path.join(HERE, "boot_%s.lua" % tag)
open(mfile, "wb").write(boot)

luac = os.path.join(HERE, "lua53", "luac53.exe")
luacout = os.path.join(HERE, "%s.luac" % tag)
r = subprocess.run([luac, "-o", luacout, mfile], capture_output=True)
print("luac rc=", r.returncode, "err=", r.stderr[:300])
if r.returncode != 0:
    sys.exit(1)
new = open(luacout, "rb").read()
print("luac size=", len(new))

# 3) 把 bootstrap 编译产物写回 Main，打包成注入版 lua.ab
newstr = new.decode("utf-8", "surrogateescape")
n = 0
for o in env.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            tt["m_Script"] = newstr
            o.save_typetree(tt)
            n += 1
outdir = os.path.join(HERE, "out_%s" % tag)
os.makedirs(outdir, exist_ok=True)
for f in os.listdir(outdir):
    if f.endswith(".ab"):
        try:
            os.remove(os.path.join(outdir, f))
        except OSError:
            pass
env.save(pack="lz4", out_path=outdir)
produced = [f for f in os.listdir(outdir) if f.endswith(".ab")]
p = os.path.join(outdir, "lua.ab")
if produced:
    src = os.path.join(outdir, produced[0])
    if os.path.abspath(src) != os.path.abspath(p):
        os.replace(src, p)
print("patched=", n, "ab size=", os.path.getsize(p))

e2 = UnityPy.load(p)
for o in e2.objects:
    if o.type.name == "TextAsset":
        tt = o.read_typetree()
        if tt.get("m_Name") == "Main":
            b = tt["m_Script"].encode("utf-8", "surrogateescape")
            print("reload match=", b == new, "head=", b[:13].hex())
