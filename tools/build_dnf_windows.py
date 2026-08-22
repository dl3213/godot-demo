# -*- coding: utf-8 -*-
"""
DNF 四窗口复刻组装脚本（PVF 权威数据驱动）
==========================================
部件源（全部来自 86 幻境客户端 NPK 解包，帧号以 PVF ui 定义为准）:
  Inventory.img        → inv_frames/    (newstyle_windows_inventory)
  WindowCommon.img     → wc_frames/     (#213-221 九宫格, #12-15 整理钮, #26/27 标签条)
  Profile.img          → profile_frames/(个人信息窗口底图 #0)
  NewItemInventory.img → newinv_frames/ (宠物页右格 #15-17)
  newuserinfo.img      → nuinfo_frames/ (宠物魔法阵 #13)
  Inventory_tw.img     → tw_frames/     (货币框 #0/1)

布局真值: PVF ui 定义坐标 + 游戏截图 (dnf_screen.png) 对照。

输出: assets/ui/inventory/dnf_*.png
用法: python tools/build_dnf_windows.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

T = r'C:\Users\Developer\AppData\Local\Temp'
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   'assets', 'ui', 'inventory')
FONT = r'C:\Windows\Fonts\simhei.ttf'
GOLD = (232, 203, 125, 255)
GOLD_DIM = (200, 170, 100, 255)
OUTLINE = (15, 12, 8, 255)


def F(src, n):
    """取部件帧，不存在则报错"""
    p = os.path.join(T, src, '%04d.png' % n)
    if not os.path.exists(p):
        raise FileNotFoundError(p)
    return Image.open(p).convert('RGBA')


def board9(w, h):
    """WindowCommon 九宫格(#213-221)拉伸成 w×h 深色面板"""
    row1 = [F('wc_frames', n) for n in (213, 214, 215)]
    row2 = [F('wc_frames', n) for n in (216, 217, 218)]
    row3 = [F('wc_frames', n) for n in (219, 220, 221)]
    cw0, ch0 = row1[0].width, row1[0].height          # 12×13
    cm, chm = row2[0].width, row2[0].height           # 12×2
    canvas = Image.new('RGBA', (w, h))
    iw, ih = w - cw0 * 2, h - ch0 - ch0               # 内区
    # 三行: 上边/中(拉伸)/下边
    ys = [(0, ch0), (ch0, h - ch0), (h - ch0, h)]
    for (y0, y1), row in zip(ys, (row1, row2, row3)):
        hh = y1 - y0
        tile_l, tile_m, tile_r = row
        canvas.paste(tile_l.resize((cw0, hh)), (0, y0))
        if iw > 0:
            canvas.paste(tile_m.resize((iw, hh)), (cw0, y0))
        canvas.paste(tile_r.resize((cw0, hh)), (w - cw0, y0))
    return canvas


def text(draw, xy, s, size=13, color=GOLD, anchor='la'):
    f = ImageFont.truetype(FONT, size)
    draw.text(xy, s, font=f, fill=color, anchor=anchor,
              stroke_width=1, stroke_fill=OUTLINE)


def label_btn(w, h, s, active=False, size=14):
    """标签按钮：windowcommon #26(黑)/#27(蓝框选中) 拉伸 + 金字"""
    base = F('wc_frames', 27 if active else 26).resize((w, h))
    d = ImageDraw.Draw(base)
    f = ImageFont.truetype(FONT, size)
    tw = d.textbbox((0, 0), s, font=f)[2]
    d.text(((w - tw) // 2, (h - size) // 2 - 2), s, font=f,
           fill=GOLD if active else GOLD_DIM, stroke_width=1, stroke_fill=OUTLINE)
    return base


def cell28():
    """28×28 物品格：inv#19 (32×32) 缩小到 30 再内缩——原版格子框"""
    c = Image.new('RGBA', (28, 28))
    src = F('inv_frames', 19).resize((30, 30))
    c.paste(src.crop((1, 1, 29, 29)), (0, 0))
    return c


def build_inventory_item_page():
    """装备栏·物品栏页整窗 V2
    avatar 板 = 九宫格底 + PVF control_group 12 格原坐标（干净无残留文字）
    背包 = 八宫格板 8×4 格；底部 重量/整理/三行货币"""
    W, H = 254, 516
    im = board9(W, H)
    d = ImageDraw.Draw(im)
    # ── 标题栏 ──
    d.rectangle([0, 0, W - 1, 30], fill=(28, 26, 24, 255))
    d.line([(0, 31), (W - 1, 31)], fill=(90, 78, 55, 255))
    text(d, (W // 2, 8), '装备栏(I)', 15, anchor='ma')
    d.text((W - 20, 6), '✕', font=ImageFont.truetype(FONT, 16), fill=(200, 190, 170, 255))
    # ── 主标签行 ──
    for i, (s, act) in enumerate([('物品栏', True), ('时装', False), ('宠物', False)]):
        im.alpha_composite(label_btn(76, 26, s, act), (10 + i * 80, 36))
    # ── avatar 板: 九宫格底 + PVF control_group 12 格原坐标 ──
    av = board9(246, 156)
    cells = [(3, 48), (35, 48), (3, 80), (35, 80), (3, 112),
             (177, 48), (209, 48), (177, 80), (209, 80), (209, 112),
             (42, 118), (170, 118)]
    c28 = cell28()
    for cx, cy in cells:
        av.alpha_composite(c28, (cx, cy))
    im.alpha_composite(av, (4, 68))
    d = ImageDraw.Draw(im)
    # ── 五分页标签 ──
    pages = ['装备', '消耗品', '材料', '副职业', '任务']
    pw = (W - 20) // len(pages)
    for i, s in enumerate(pages):
        im.alpha_composite(label_btn(pw, 22, s, i == 0, 11), (10 + i * pw, 232))
    # ── 背包板: 九宫格 8×4 格 30px ──
    bag = board9(246, 138)
    bd = ImageDraw.Draw(bag)
    for r in range(4):
        for c in range(8):
            x, y = 3 + c * 30.0, 4 + r * 32.0
            bd.rectangle([x, y, x + 27, y + 27], outline=(58, 50, 38, 220))
            bd.rectangle([x + 1, y + 1, x + 26, y + 26], fill=(18, 16, 14, 160))
    im.alpha_composite(bag, (4, 262))
    d = ImageDraw.Draw(im)
    # ── 重量条 + 整理钮 ──
    d.text((18, 410), '重量', font=ImageFont.truetype(FONT, 12), fill=GOLD_DIM)
    d.rounded_rectangle([52, 410, 182, 424], 3, fill=(10, 10, 10, 255), outline=(70, 60, 45, 255))
    btn = F('wc_frames', 12).resize((56, 20))
    im.alpha_composite(btn, (188, 407))
    text(d, (216, 409), '整理', 12, anchor='ma')
    # ── 三行货币 (tw#0 黑条 ×3) ──
    bar = F('tw_frames', 0)
    rows = [('时装硬币', '0'), ('点 券', '4,284,392'), ('金 币', '1,657,471')]
    for i, (k, v) in enumerate(rows):
        y = 434 + i * 26
        b = bar.resize((W - 24, 22))
        im.alpha_composite(b, (12, y))
        text(d, (20, y + 3), k, 11)
        text(d, (W - 20, y + 3), v, 11, anchor='ra')
    out = os.path.join(OUT, 'dnf_inventory.png')
    im.save(out)
    print('saved', out, im.size)
    return im


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    build_inventory_item_page()
