#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 PWA 图标（以 icons/source-logo.png 为唯一母版，宝华 2026-12-09 定的新 logo）

母版只有 256×256，直接放大到 512 会软，所以：
  - 先平铺到米色底（去透明四角，避免部分桌面白/黑角）
  - Lanczos 放大 + 轻微锐化补边缘
  - maskable 版按 80% 安全区重排（Android 会裁成圆形/方形，内容不能贴边）

用法：python3 gen_icons.py
输出：icons/icon-192.png, icon-512.png, icon-maskable-512.png, apple-touch-icon-180.png
"""
import os

from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "icons", "source-logo.png")
OUT = os.path.join(HERE, "icons")

CREAM = (244, 241, 236, 255)  # 母版纸色，用来填平透明角


def flatten(im):
    """把透明角铺成纸色，避免启动器出现白/黑角"""
    bg = Image.new("RGBA", im.size, CREAM)
    bg.alpha_composite(im)
    return bg


def render(size, maskable=False):
    src = flatten(Image.open(SRC).convert("RGBA"))
    if maskable:
        # 内容缩到 80%，居中，四周留安全区
        inner = int(size * 0.80)
        art = src.resize((inner, inner), Image.LANCZOS)
        canvas = Image.new("RGBA", (size, size), CREAM)
        off = (size - inner) // 2
        canvas.paste(art, (off, off))
        return canvas
    art = src.resize((size, size), Image.LANCZOS)
    if size > src.width:  # 放大时补一点锐度
        art = art.filter(ImageFilter.UnsharpMask(radius=1.2, percent=60, threshold=3))
    return art


SPECS = [
    ("icon-192.png", 192, False),
    ("icon-512.png", 512, False),
    ("icon-maskable-512.png", 512, True),
    ("apple-touch-icon-180.png", 180, False),
]

for name, size, mask in SPECS:
    p = os.path.join(OUT, name)
    render(size, mask).convert("RGBA").save(p, "PNG", optimize=True)
    print(f"{p}  {os.path.getsize(p)} bytes  {size}x{size}")
