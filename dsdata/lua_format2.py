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

rep = []
rep.append("m_Script 类型: %s  长度: %d" % (type(mscript).__name__, len(mscript)))
# 原始字节：m_Script 若为 str，用 latin-1 还原原始字节
try:
    raw = mscript.encode("latin-1", errors="strict")
    rep.append("latin-1 可逆编码: 是")
except Exception as e:
    raw = mscript.encode("utf-8", errors="replace")
    rep.append("latin-1 不可逆: %s" % e)

rep.append("前64字节hex: " + raw[:64].hex())
rep.append("前80字节repr: " + repr(raw[:80]))
rep.append("magic is lua bytecode(\\x1bLua): %s" % (raw[:4] == b"\x1bLua"))
if raw[:4]==b"\x1bLua":
    ver = raw[4]
    rep.append("lua version byte: 0x%02x" % ver)
rep.append("前200KB可打印比例: %.2f" % (sum(1 for b in raw[:200000] if 32<=b<127 or b in(9,10,13))/200000))

def ctx(kw, n=2, span=200):
    out=[]; key=kw.encode("utf-8"); idx=0;c=0
    while c<n:
        i=raw.find(key,idx)
        if i<0: break
        seg=raw[max(0,i-50):i+span]
        s=''.join(chr(b) if 32<=b<127 else '.' for b in seg)
        out.append("    ..."+s); idx=i+len(key);c+=1
    return out

for kw in ["IsEquipBuildAmulet","CheckBlackAmulet","Bag_Type","inventoryData","Equipbag","Activeitembag"]:
    rep.append("\n### %s" % kw)
    rep.extend(ctx(kw))

# 保存原始 Main 字节
open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_Main_raw.bin","wb").write(raw)

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_format2.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done; rawlen", len(raw))
