# -*- coding: utf-8 -*-
raw = open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_main.txt","rb").read()
rep=[]
rep.append("文件长度: %d" % len(raw))
rep.append("前64字节hex: " + raw[:64].hex())
rep.append("前80字节repr: " + repr(raw[:80]))
# lua 字节码 magic
rep.append("含 \\x1bLua: %s" % (b"\x1bLua" in raw[:64]))
rep.append("含 'LuaS': %s" % (b"LuaS" in raw[:64]))
# 统计可打印比例
sample = raw[:200000]
printable = sum(1 for b in sample if 32 <= b < 127 or b in (9,10,13))
rep.append("前200KB可打印比例: %.2f" % (printable/len(sample)))

# 关键片段上下文（用latin-1安全处理）
def ctx(kw, n=3, span=160):
    out=[]
    key=kw.encode('utf-8')
    idx=0;c=0
    while c<n:
        i=raw.find(key,idx)
        if i<0: break
        seg=raw[max(0,i-40):i+span]
        # 转成可打印转义
        s=''.join(chr(b) if 32<=b<127 else '.' for b in seg)
        out.append("    ..."+s)
        idx=i+len(key);c+=1
    return out

for kw in ["IsEquipBuildAmulet","CheckBlackAmulet","Bag_Type","inventoryData","Equipbag"]:
    rep.append("\n### %s" % kw)
    rep.extend(ctx(kw))

open(r"C:\Users\19669\AppData\Local\Temp\dsdata\lua_format.txt","w",encoding="utf-8",errors="replace").write("\n".join(rep))
print("done")
