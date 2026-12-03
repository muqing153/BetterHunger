# -*- coding: utf-8 -*-
import UnityPy, os, json

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese.ab"
env = UnityPy.load(path)

for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    print("=== TextAsset object, path_id=", obj.path_id)
    tt = obj.read_typetree()
    print("  keys:", list(tt.keys()))
    for k, v in tt.items():
        if isinstance(v, (bytes, bytearray)):
            print(f"  {k}: <bytes len={len(v)}> preview_hex={bytes(v)[:64].hex()}")
        elif isinstance(v, str):
            print(f"  {k}: <str len={len(v)}> preview={v[:120]!r}")
        else:
            print(f"  {k}: {type(v)} {str(v)[:80]}")
