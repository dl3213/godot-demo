# -*- coding: utf-8 -*-
"""v4：segment_effects_by_weapon 用 frame_picks（显式有效帧，排除 1×1 占位帧）。"""
import os, json, importlib.util
spec = importlib.util.spec_from_file_location('m', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
atlas = json.load(open('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', encoding='utf-8'))

def valid(fn):
    sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
    img = None; out = []
    for f in fr:
        nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if nm.endswith('.img'): nm = nm[:-4]
        if img is None and nm and nm != '?': img = nm
        if nm in atlas['anims']:
            a = atlas['anims'][nm]; fd = atlas['frames'][a['start'] + f['param']]
            if fd['w'] > 1 and fd['h'] > 1:
                out.append(f['param'])
    # 去重保序
    seen = set(); uniq = []
    for v in out:
        if v not in seen:
            seen.add(v); uniq.append(v)
    return img, uniq

SEG_FILES = {
 'ssword': [['short_new_01.ani'], ['short_new_02.ani'], ['short_new_03.ani']],
 'katana': [['katananew_1_1.ani', 'katananew_1_2.ani'], ['katananew_2_1.ani', 'katananew_2_2.ani'],
            ['katananew_3_1.ani', 'katananew_3_2.ani'], ['ura_katana_eff.ani']],
 'club': [['blunt.ani', 'reslash_blunt00_wind_front.ani'],
          ['blunt_new.ani', 'reslash_blunt01_wind_back.ani', 'reslash_blunt01_wind_front.ani'],
          ['reslash_blunt02_slash01.ani', 'reslash_blunt02_slash02.ani', 'reslash_blunt02_slash03.ani'],
          ['reslash_blunt03_flash.ani', 'reslash_blunt03_slash03.ani']],
 'hsword': [['heavy.ani'], ['ura_ls_wind_00.ani', 'ura_ls_wind_01.ani', 'ura_ls_wind_02.ani']],
 'beamsword': [['light1-3.ani', 'light1-1.ani', 'light1-4.ani'], ['light2-3.ani', 'light2-1.ani', 'light2-4.ani'],
               ['light3-3.ani', 'light3-1.ani', 'light3-4.ani']],
}
out = {}
for w, segs in SEG_FILES.items():
    out[w] = []
    for files in segs:
        e = {'anims': [], 'offsets': [], 'frame_picks': []}
        for fn in files:
            sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
            img, pk = valid(fn)
            e['anims'].append(img)
            e['offsets'].append([fr[0]['x'], fr[0]['y']])
            e['frame_picks'].append(pk)
        out[w].append(e)
json.dump(out, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v4.json', 'w', encoding='utf-8'), ensure_ascii=False, indent='\t')
for w, segs in out.items():
    print('===', w)
    for i, s in enumerate(segs):
        print('  seg%d %s fp=%s' % (i, s['anims'], s['frame_picks']))
