# -*- coding: utf-8 -*-
"""v3：weaponcombo segment_effects_by_weapon，用【连续区间 [start,end]】表达每轨道帧范围
（_load_effect_frames: =2 项走连续区间），避免 frame_picks>2 的显式序号语义冲突。
"""
import os, json, importlib.util

spec = importlib.util.spec_from_file_location('m', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
atlas = json.loads(open('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', encoding='utf-8').read())

def range_of(fn):
    sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
    img = None; rels = []
    for f in fr:
        nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if nm.endswith('.img'):
            nm = nm[:-4]
        if nm and nm != '?' and img is None:
            img = nm
        if nm and nm != '?' and nm in atlas['anims']:
            rels.append(f['param'])
    if not rels:
        return img, [0, 0]
    return img, [min(rels), max(rels)]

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
        e = {'anims': [], 'offsets': [], 'segments': []}
        for fn in files:
            sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
            img, rng = range_of(fn)
            e['anims'].append(img)
            e['offsets'].append([fr[0]['x'], fr[0]['y']])
            e['segments'].append(rng)
        out[w].append(e)

json.dump(out, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v3.json', 'w', encoding='utf-8'),
          ensure_ascii=False, indent='\t')
for w, segs in out.items():
    print('===', w)
    for i, s in enumerate(segs):
        print('  seg%d %s segments=%s' % (i, s['anims'], s['segments']))
