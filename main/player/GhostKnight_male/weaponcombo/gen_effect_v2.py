# -*- coding: utf-8 -*-
"""修正 weaponcombo segment_effects_by_weapon：为每轨道补 frame_picks（= 源 .ani 的帧序号）
依据：每条源 effect .ani 的 [IMAGE] 帧号（在 atlas anim 组内的相对序号）。
"""
import os, glob, json, importlib.util

spec = importlib.util.spec_from_file_location('m', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
atlas = json.loads(open('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', encoding='utf-8').read())

def anim_group(param_img_stem):
    a = atlas['anims'].get(param_img_stem)
    return a

def frame_picks(fn):
    """返回该源 .ani 的帧在 atlas 所属 anim 组内的相对序号列表（去重、保序）。"""
    sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
    out = []
    for f in fr:
        img = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if img.endswith('.img'):
            img = img[:-4]
        if img == '?' or img not in atlas['anims']:
            continue
        rel = f['param']  # atlas anim 组内相对序号 = param
        if rel not in out:
            out.append(rel)
    return out

# 16 段 -> 每条轨道的源 .ani（与 §3 对齐表 + 源目录一致）
SEG_FILES = {
 'ssword': [['short_new_01.ani'], ['short_new_02.ani'], ['short_new_03.ani']],
 'katana': [['katananew_1_1.ani', 'katananew_1_2.ani'],
            ['katananew_2_1.ani', 'katananew_2_2.ani'],
            ['katananew_3_1.ani', 'katananew_3_2.ani'],
            ['ura_katana_eff.ani']],
 'club':   [['blunt.ani', 'reslash_blunt00_wind_front.ani'],
            ['blunt_new.ani', 'reslash_blunt01_wind_back.ani', 'reslash_blunt01_wind_front.ani'],
            ['reslash_blunt02_slash01.ani', 'reslash_blunt02_slash02.ani', 'reslash_blunt02_slash03.ani'],
            ['reslash_blunt03_flash.ani', 'reslash_blunt03_slash03.ani']],
 'hsword': [['heavy.ani'], ['ura_ls_wind_00.ani', 'ura_ls_wind_01.ani', 'ura_ls_wind_02.ani']],
 'beamsword': [['light1-3.ani', 'light1-1.ani', 'light1-4.ani'],
               ['light2-3.ani', 'light2-1.ani', 'light2-4.ani'],
               ['light3-3.ani', 'light3-1.ani', 'light3-4.ani']],
}

out = {}
for w, segs in SEG_FILES.items():
    out[w] = []
    for files in segs:
        e = {'anims': [], 'offsets': [], 'frame_picks': []}
        for fn in files:
            sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
            img = None
            for f in fr:
                nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
                if nm.endswith('.img'):
                    nm = nm[:-4]
                if nm and nm != '?':
                    img = nm; break
            e['anims'].append(img)
            e['offsets'].append([fr[0]['x'], fr[0]['y']])
            e['frame_picks'].append(frame_picks(fn))
        out[w].append(e)

json.dump(out, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v2.json', 'w', encoding='utf-8'),
          ensure_ascii=False, indent='\t')
for w, segs in out.items():
    print('===', w)
    for i, s in enumerate(segs):
        print('  seg%d anims=%s frame_picks=%s' % (i, s['anims'], s['frame_picks']))
