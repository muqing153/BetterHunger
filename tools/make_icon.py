# -*- coding: utf-8 -*-
"""生成简约风格 App 图标（纯白背景 + 扁平深色齿轮，齿轮偏小）。

用户需求：简约风格、纯白色背景、齿轮小一点。
- 背景：纯白 #FFFFFF
- 齿轮：扁平单色（暖深棕黑），居中，直径约 52%，中心孔镂空
- 无渐变/噪点/暗角/铆钉，保持干净
输出沿用之前的资源路径：
  res/mipmap-*/ic_launcher.png / ic_launcher_round.png
  res/drawable-*/ic_launcher_foreground.png
"""
import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "ya_amulet_app", "app", "src", "main", "res")

S = 2048  # 超采样绘制分辨率，缩放后抗锯齿

INK = (43, 37, 31, 255)       # 齿轮：暖深棕黑
WHITE = (255, 255, 255, 255)  # 背景纯白

TEETH = 10
R_TOP = 0.260   # 齿顶半径（相对画布）—— 齿轮整体直径约 52%，偏小
R_ROOT = 0.205
R_HOLE = 0.074  # 中心孔半径


def gear_points(cx, cy, r_top, r_root, teeth):
    """平直方齿齿轮轮廓（干净，不做手绘抖动）。"""
    pts = []
    step = 2 * math.pi / teeth
    for i in range(teeth):
        a = i * step
        for frac, r in ((0.06, r_root), (0.17, r_top), (0.33, r_top), (0.44, r_root)):
            ang = a + frac * step
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    return pts


def make_full():
    img = Image.new("RGBA", (S, S), WHITE)
    d = ImageDraw.Draw(img)
    cx = cy = S / 2.0
    pts = gear_points(cx, cy, S * R_TOP, S * R_ROOT, TEETH)
    d.polygon(pts, fill=INK)
    rh = S * R_HOLE
    d.ellipse([cx - rh, cy - rh, cx + rh, cy + rh], fill=WHITE)
    return img


def make_foreground():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = S / 2.0
    pts = gear_points(cx, cy, S * R_TOP, S * R_ROOT, TEETH)
    d.polygon(pts, fill=INK)
    # 中心孔保持透明（自适应背景下显示为白色）
    rh = S * R_HOLE
    d.ellipse([cx - rh, cy - rh, cx + rh, cy + rh], fill=(0, 0, 0, 0))
    return img


def save_sized(img, path, px):
    img.resize((px, px), Image.LANCZOS).save(path)


def main():
    full = make_full()
    fg = make_foreground()

    density = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}

    for name, mul in density.items():
        mip = os.path.join(RES, "mipmap-" + name)
        os.makedirs(mip, exist_ok=True)
        px = int(round(48 * mul))
        save_sized(full, os.path.join(mip, "ic_launcher.png"), px)
        save_sized(full, os.path.join(mip, "ic_launcher_round.png"), px)

        drw = os.path.join(RES, "drawable-" + name)
        os.makedirs(drw, exist_ok=True)
        save_sized(fg, os.path.join(drw, "ic_launcher_foreground.png"), int(round(108 * mul)))

    prev = os.path.join(ROOT, "docs")
    os.makedirs(prev, exist_ok=True)
    save_sized(full, os.path.join(prev, "app_icon_preview.png"), 512)
    print("done")


if __name__ == "__main__":
    main()