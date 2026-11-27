# -*- coding: utf-8 -*-
"""v5：segment_effects_by_weapon 段块**完整自包含**
含 anims / offsets / frame_picks（有效帧）/ delays（源 .ani 起始 delay）/ frame_delays（源 .ani 逐帧 ms）
"""
import os, json, importlib.util
spec = importlib.util.spec_from_file_location('m', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
atlas = json.load(open('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', encoding='utf-8'))

def parse(fn):
    sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
    img = None; picks = []; fds = []
    for f in fr:
        nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if nm.endswith('.img'): nm = nm[:-4]
        if img is None and nm and nm != '?': img = nm
        if nm in atlas['anims']:
            a = atlas['anims'][nm]; fd = atlas['frames'][a['start'] + f['param']]
            if fd['w'] > 1 and fd['h'] > 1:
                if f['param'] not in picks:
                    picks.append(f['param'])
                    fds.append(int(f['delay']) if f['delay'] is not None else 60)
    return img, fr[0]['x'], fr[0]['y'], picks, fds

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
        e = {'anims': [], 'offsets': [], 'delays': [], 'frame_delays': [], 'frame_picks': []}
        for fn in files:
            img, x, y, pk, fds = parse(fn)
            e['anims'].append(img)
            e['offsets'].append([x, y])
            e['frame_picks'].append(pk)
            e['delays'].append(0)
            e['frame_delays'].append(fds)
        out[w].append(e)
json.dump(out, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v5.json', 'w', encoding='utf-8'), ensure_ascii=False, indent='\t')
for w, segs in out.items():
    print('===', w)
    for i, s in enumerate(segs):
        print('  seg%d anims=%s fp=%s fdl=%s' % (i, s['anims'], s['frame_picks'], s['frame_delays']))
