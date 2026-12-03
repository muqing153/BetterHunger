# coding: utf-8
"""Copy the maintained v5 snippet into the file used by build_ab.py.

v5_snippet.lua is already self-contained (v2 head + v5 tail); keeping this
script makes the legacy build command continue to work.
"""
import os
import shutil

BASE = os.path.dirname(os.path.abspath(__file__))
src = os.path.join(BASE, "v5_snippet.lua")
dst = os.path.join(BASE, "v5_full_snippet.lua")
shutil.copyfile(src, dst)
print("WROTE", dst, os.path.getsize(dst))
