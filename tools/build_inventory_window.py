# -*- coding: utf-8 -*-
"""
装备栏底图组装脚本
==================
源: DNF 客户端 iteminventorywindow.img 帧0（291×410 经典金属窗口）
组装:
  1. 顶部韩文标签 '아이템드로어' → 覆盖为中文 '装扮栏'（金黄像素字+黑描边）
  2. 补画 L12(80,77) / R10(177,77) 两个原版预留扩展槽边框
     （复制相邻格整格 + 原生背景贴中心盖图标残留）
输出: assets/ui/inventory/itemwindow.png

用法: python tools/build_inventory_window.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

SRC = r'C:\Users\Developer\AppData\Local\Temp\opencode\inv_win\0000.png'
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   'assets', 'ui', 'inventory', 'itemwindow.png')
PREVIEW = r'C:\Users\Developer\AppData\Local\Temp\opencode\inv_win\_assembled.png'

# 标签区（韩文 아이템드로어 所在）：窗口右上凸出部分
LABEL_BOX = (150, 4, 272, 32)          # x0,y0,x1,y1（覆盖范围）
LABEL_TEXT = '装扮栏'
LABEL_COLOR = (232, 203, 125, 255)     # 原版金字色
LABEL_OUTLINE = (20, 16, 10, 255)
FONT_PATH = r'C:\Windows\Fonts\simhei.ttf'
FONT_SIZE = 17

# 预留扩展槽：dst=(格左上x, 格左上y) 32×32；src=采样源格左上
# 右块仅 2 列带框（x=208/240/272 竖线），x=176 列的 R00/R10 为无框扩展位，一并补画
EXTEND_SLOTS = [
    {'dst': (80, 77),  'src': (48, 77),   'bg_from': (80, 45)},   # L12 ← 复制L11边框, 中心用L02下方原生背景
    {'dst': (176, 45), 'src': (208, 45),  'bg_from': (176, 77)},  # R00 ← 复制R01边框
    {'dst': (176, 77), 'src': (208, 77),  'bg_from': (176, 45)},  # R10 ← 复制R11边框
]
CELL = 32          # 格子含边框尺寸
ICON_INSET = 5     # 图标区内缩（中心 22×22 用原生背景覆盖）


def cover_label(im):
    """用标签区周边的窗口顶栏纹理平铺覆盖韩文，再绘制中文。"""
    px = im.load()
    x0, y0, x1, y1 = LABEL_BOX
    # 采样标签左侧同一行的顶栏纹理条（每行用 x=x0-6..x0-1 的 6px 平铺）
    for y in range(y0, y1):
        for x in range(x0, x1):
            sx = x0 - 6 + (x - x0) % 6
            px[x, y] = px[sx, y]
    draw = ImageDraw.Draw(im)
    font = ImageFont.truetype(FONT_PATH, FONT_SIZE)
    bbox = draw.textbbox((0, 0), LABEL_TEXT, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    tx = x0 + ((x1 - x0) - tw) // 2 - bbox[0]
    ty = y0 + ((y1 - y0) - th) // 2 - bbox[1]
    for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)]:
        draw.text((tx + dx, ty + dy), LABEL_TEXT, font=font, fill=LABEL_OUTLINE)
    draw.text((tx, ty), LABEL_TEXT, font=font, fill=LABEL_COLOR)


def add_extend_slots(im):
    """补画预留扩展槽：整格复制邻格边框，中心贴原生背景去图标。"""
    for slot in EXTEND_SLOTS:
        dx, dy = slot['dst']
        sx, sy = slot['src']
        bx, by = slot['bg_from']
        tile = im.crop((sx, sy, sx + CELL, sy + CELL))            # 邻格整格（含边框+图标）
        bg = im.crop((bx + ICON_INSET, by + ICON_INSET,
                      bx + CELL - ICON_INSET, by + CELL - ICON_INSET))  # 原生背景块
        # 中心贴回原生背景（盖掉采样源的图标），边缘留 5px 保住边框
        tile.paste(bg, (ICON_INSET, ICON_INSET))
        im.paste(tile, (dx, dy))


def main():
    im = Image.open(SRC).convert('RGBA')
    add_extend_slots(im)
    cover_label(im)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    im.save(OUT)
    im.save(PREVIEW)
    print('saved:', OUT)
    print('preview:', PREVIEW, im.size)


if __name__ == '__main__':
    main()
