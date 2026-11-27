# -*- coding: utf-8 -*-
"""太刀里鬼特效（男鬼权威 attack.nut）：生成 segment_effects_by_weapon.katana。"""
import os, json, importlib.util
spec = importlib.util.spec_from_file_location('m', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)

EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
atlas = json.load(open('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', encoding='utf-8'))

def frames_of(fn):
    sp, fr = m.ParseAniTool.parse_ani(open(os.path.join(EFF, fn), 'rb').read())
    img = None; pos = None
    for f in fr:
        nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if nm.endswith('.img'): nm = nm[:-4]
        if nm and nm != '?':
            if img is None:
                img = nm
                pos = [f['x'], f['y']]   # 该 img 首次出现的帧 POS
            elif nm == img and pos is None:
                pos = [f['x'], f['y']]
    a = atlas['anims'].get(img, {})
    return img, pos or [0, 0], a.get('count', 0)

# 太刀 4 段（attack.nut case 1）：段->[特效 .ani]
KATANA = [
    ['ura_katana_eff.ani'],
    ['katana_new1_under_effect.ani', 'katana_new1_upper_effect.ani'],
    ['ura_katana_eff.ani'],
    ['katana_new2_under_effect.ani', 'katana_new2_upper_effect.ani'],
]

seg = []
for files in KATANA:
    e = {'anims': [], 'offsets': [], 'frame_picks': []}
    for fn in files:
        img, pos, cnt = frames_of(fn)
        e['anims'].append(img)
        e['offsets'].append(pos)
        e['frame_picks'].append(list(range(cnt)))   # 整组
    seg.append(e)
    print('seg: anims=%s offsets=%s picks=%s' % (e['anims'], e['offsets'], [len(p) for p in e['frame_picks']]))

json.dump(seg, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_katana_effects.json','w',encoding='utf-8'), ensure_ascii=False, indent='\t')
print('[saved] main/player/GhostKnight_male/weaponcombo/weaponcombo_katana_effects.json')
