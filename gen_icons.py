#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 PWA 图标（正红底 + 金色环 + 白色 T），无需外部字体
用法：python3 gen_icons.py
输出：icons/icon-192.png, icon-512.png, icon-maskable-512.png, apple-touch-icon-180.png
"""
import os
from PIL import Image, ImageDraw

RED = (204, 0, 0, 255)      # #CC0000 正红
GOLD = (201, 168, 76, 255)  # #C9A84C 金
WHITE = (255, 255, 255, 255)
BG = (253, 251, 247, 255)   # 暖米

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons")
os.makedirs(OUT, exist_ok=True)


def draw_icon(size, maskable=False):
    S = size * 4  # 先画 4 倍再缩小，边缘更干净
    img = Image.new("RGBA", (S, S), RED)
    d = ImageDraw.Draw(img)

    # 金色内描边（maskable 时留足安全区：80% 内容区）
    inset = int(S * (0.10 if maskable else 0.055))
    w = max(2, int(S * 0.012))
    d.rounded_rectangle([inset, inset, S - inset, S - inset],
                        radius=int(S * 0.20), outline=GOLD, width=w)

    # 白色字母 T：横 + 竖
    hw = int(S * 0.46)   # 横宽
    th = int(S * 0.085)  # 笔画粗
    vh = int(S * 0.40)   # 竖高
    cx, top = S // 2, int(S * 0.27)
    d.rectangle([cx - hw // 2, top, cx + hw // 2, top + th], fill=WHITE)
    d.rectangle([cx - th // 2, top, cx + th // 2, top + vh], fill=WHITE)

    # T 下方一道金色短线（表示「做T/差价」）
    gy = top + vh + int(S * 0.055)
    gw = int(S * 0.16)
    d.rectangle([cx - gw // 2, gy, cx + gw // 2, gy + max(2, int(S * 0.02))], fill=GOLD)

    return img.resize((size, size), Image.LANCZOS)


specs = [
    ("icon-192.png", 192, False),
    ("icon-512.png", 512, False),
    ("icon-maskable-512.png", 512, True),
    ("apple-touch-icon-180.png", 180, False),
]
for name, size, mask in specs:
    p = os.path.join(OUT, name)
    draw_icon(size, mask).save(p, "PNG", optimize=True)
    print(p, os.path.getsize(p), "bytes")
