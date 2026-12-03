# -*- coding: utf-8 -*-
import UnityPy, os

path = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese.ab"
outdir = r"C:\Users\19669\AppData\Local\Temp\dsdata\chinese_dump"
os.makedirs(outdir, exist_ok=True)
env = UnityPy.load(path)

i = 0
for obj in env.objects:
    if obj.type.name != "TextAsset":
        continue
    d = obj.read()
    name = getattr(d, "m_Name", f"ta_{i}")
    raw = None
    for attr in ("m_Script", "script"):
        if hasattr(d, attr):
            v = getattr(d, attr)
            if isinstance(v, (bytes, bytearray)):
                raw = bytes(v)
                break
    if raw is None and hasattr(d, "text"):
        raw = d.text.encode("utf-8", errors="ignore")
    i += 1
    safe = name.replace("/", "_")
    fp = os.path.join(outdir, f"{i}_{safe}.bin")
    with open(fp, "wb") as f:
        f.write(raw if raw else b"")
    print(f"[{i}] name={name} len={len(raw) if raw else 0} file={fp}")
    # 打印前 400 字节的可打印预览（尝试 utf-8 / utf-16）
    if raw:
        for enc in ("utf-8", "utf-16-le", "utf-16-be"):
            try:
                s = raw[:800].decode(enc, errors="strict")
                print(f"    [{enc}预览] {s[:300]!r}")
                break
            except Exception:
                continue
        else:
            print("    [十六进制前64字节]", raw[:64].hex())
