# -*- coding: utf-8 -*-
"""
DNF UI 部件导出器（场景开发用）
================================
把 PVF ui 定义引用的部件帧从 NPK 解包产物中导出为 Godot 独立纹理资产。
不做拼接——拼接/组合交给 Godot 场景（NinePatchRect/TextureRect/Button）。

来源目录（img_to_png.js 导出缓存，见 tools/AGENTS.md）:
  wc_frames   = Interface2/Common/WindowCommon.img  (378帧)
  inv_frames  = Interface/newstyle/windows/Inventory/Inventory.img (72帧)
  tw_frames   = 同上 Inventory_tw.img               (8帧)
  profile_frames = Interface2/Profile/Profile.img    (55帧)
  newinv_frames  = Interface/NewItemInventory.img     (28帧)
  nuinfo_frames  = Interface/UserInfomation/newuserinfo.img (15帧)

输出: assets/ui/dnf_parts/<语义名>.png
用法: python tools/export_dnf_parts.py
"""
import os
import shutil

T = r'C:\Users\Developer\AppData\Local\Temp'
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   'assets', 'ui', 'dnf_parts')

# (源目录, 帧号, 输出名)  —— 帧号依据 PVF ui 定义与视觉比对
PARTS = [
    # ── WindowCommon：窗口九宫格（board image #213-221，四角/边/心）──
    ('wc_frames', 213, 'board_tl'),
    ('wc_frames', 214, 'board_tm'),
    ('wc_frames', 215, 'board_tr'),
    ('wc_frames', 216, 'board_ml'),
    ('wc_frames', 217, 'board_mm'),
    ('wc_frames', 218, 'board_mr'),
    ('wc_frames', 219, 'board_bl'),
    ('wc_frames', 220, 'board_bm'),
    ('wc_frames', 221, 'board_br'),
    # ── WindowCommon：按钮 ──
    ('wc_frames', 12, 'btn_sort_normal'),      # 整理钮 蓝底
    ('wc_frames', 13, 'btn_sort_hover'),       # 整理钮 亮蓝
    ('wc_frames', 26, 'tab_dark'),             # 深色条(216x40 标签/按钮底)
    ('wc_frames', 27, 'tab_active'),           # 蓝框条(216x40 选中态)
    # ── Inventory：装备栏 ──
    ('inv_frames', 11, 'panel_avatar'),        # avatar 穿戴区底板(246x156 含立绘背景)
    ('inv_frames', 12, 'panel_creature'),      # 宠物页底板(246x141)
    ('inv_frames', 19, 'cell_gold'),           # 32×32 金框格(金币框/特殊格)
    ('inv_frames', 20, 'cell_blue'),           # 32×32 蓝框格
    ('inv_frames', 21, 'panel_bag'),           # 物品页背包板(238x96)
    ('inv_frames', 1,  'weight_fill'),         # 重量条红色进度(122x7)
    ('inv_frames', 2,  'weight_slot'),         # 重量条黑色槽
    ('inv_frames', 18, 'deco_magic_circle'),   # 魔阵装饰(110x46 LINEARDODGE)
    # ── Inventory_tw：底部货币行 ──
    ('tw_frames', 0, 'bar_currency'),          # 行背景框(左栏)
    ('tw_frames', 1, 'bar_currency_b'),        # 行背景框(右栏变体)
    ('tw_frames', 2, 'bar_currency_s'),        # 短条变体
    ('tw_frames', 4, 'icon_token'),            # 代币券 C 图标
    ('tw_frames', 5, 'icon_point'),            # 点券 C 图标(黄)
    ('tw_frames', 6, 'icon_rabbit'),           # 活动/兔子图标
    ('tw_frames', 7, 'icon_gold'),             # 金币堆图标
    # ── Profile：个人信息窗（后续窗口用，先备齐）──
    ('profile_frames', 0,  'panel_userinfo'),  # 个人信息窗口底图
    ('profile_frames', 14, 'stat_icons'),      # 属性小图标集
    ('profile_frames', 27, 'frame_badge_a'),   # 徽章框A
    ('profile_frames', 28, 'frame_badge_b'),   # 徽章框B
    # ── 宠物页（后续）──
    ('newinv_frames', 15, 'pet_side_a'),
    ('newinv_frames', 16, 'pet_side_b'),
    ('newinv_frames', 17, 'pet_side_c'),
    ('nuinfo_frames', 13, 'pet_circle'),       # 宠物魔法阵底座
]


def synthesize_board(out):
    """九宫格 9 片 → 反向合成单张源图 board_source.png (26×27)，
    供 Godot NinePatchRect 使用（patch_margin: l/r=12, t/b=13）"""
    from PIL import Image as I
    def g(name):
        p = os.path.join(OUT, name + '.png')
        return I.open(p).convert('RGBA')
    tl, tm, tr = g('board_tl'), g('board_tm'), g('board_tr')
    ml, mm, mr = g('board_ml'), g('board_mm'), g('board_mr')
    bl, bm, br = g('board_bl'), g('board_bm'), g('board_br')
    cw, ch = tl.size                      # 12×13
    mw, mh = tm.size[0], ml.size[1]       # 中段原尺寸
    W, H = cw * 2 + mw, ch * 2 + mh
    canvas = I.new('RGBA', (W, H))
    for img, x, y in [(tl,0,0),(tm,cw,0),(tr,W-cw,0),
                      (ml,0,ch),(mm,cw,ch),(mr,W-cw,ch),
                      (bl,0,H-ch),(bm,cw,H-ch),(br,W-cw,H-ch)]:
        canvas.paste(img, (x, y))
    canvas.save(os.path.join(OUT, 'board_source.png'))
    print('synthesize board_source.png', canvas.size)


def main():
    os.makedirs(OUT, exist_ok=True)
    ok = fail = 0
    for src, n, name in PARTS:
        p = os.path.join(T, src, '%04d.png' % n)
        if not os.path.exists(p):
            print('!! MISSING', src, n, '->', name)
            fail += 1
            continue
        shutil.copy2(p, os.path.join(OUT, name + '.png'))
        ok += 1
    from PIL import Image as _  # noqa 确保 PIL 可用
    synthesize_board(OUT)
    print(f'导出 {ok} / 缺失 {fail} → {OUT}')


if __name__ == '__main__':
    main()
