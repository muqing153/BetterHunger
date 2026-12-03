# -*- coding: utf-8 -*-
import re, os

po_path = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese_txt\Chinese_-4102855689484458995.txt"
s = open(po_path, encoding="utf-8", errors="replace").read()

# 按空行分块解析 PO
blocks = s.split("\n\n")
rep = []
rep.append("===== STRINGS.NAMES.* 中含“护符”的条目 =====")
for b in blocks:
    if 'STRINGS.NAMES.' not in b:
        continue
    if '护符' not in b:
        continue
    ctx = re.search(r'msgctxt "([^"]+)"', b)
    mid = re.search(r'msgid "([^"]*)"', b)
    mstr = re.search(r'msgstr "([^"]*)"', b)
    rep.append("  ctx=%s | en=%s | cn=%s" % (
        ctx.group(1) if ctx else "",
        mid.group(1) if mid else "",
        mstr.group(1) if mstr else ""))

rep.append("\n===== 全文中含“磨”字的片段 =====")
n = 0
for m in re.finditer("磨", s):
    i = m.start()
    rep.append("  ..." + s[max(0,i-25):i+25].replace("\n","\\n"))
    n += 1
    if n >= 20: break
if n == 0:
    rep.append("  （全语言包无任何“磨”字）")

# 所有含 amulet 的 msgctxt NAMES 中文
rep.append("\n===== 所有 NAMES 中 msgid 含 amulet 的 =====")
for b in blocks:
    if 'STRINGS.NAMES.' in b and re.search(r'msgid "[^"]*[Aa]mulet', b):
        ctx = re.search(r'msgctxt "([^"]+)"', b)
        mid = re.search(r'msgid "([^"]*)"', b)
        mstr = re.search(r'msgstr "([^"]*)"', b)
        rep.append("  %s | %s => %s" % (ctx.group(1) if ctx else "", mid.group(1) if mid else "", mstr.group(1) if mstr else ""))

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\amulet_report.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
