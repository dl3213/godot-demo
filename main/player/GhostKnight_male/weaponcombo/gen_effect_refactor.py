# -*- coding: utf-8 -*-
"""weaponcombo 特效重构：旧扁平 57 条 -> 按武器分组的 segment_effects_by_weapon
采用 §8.13 方案(a)：按武器分组，结构与 skill 自洽、无索引映射表。
输出: main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_refactor.json
"""
import json

strip = lambda s: s[1:] if s and s[0] == '\ufeff' else s
SK = 'main/player/GhostKnight_male/GhostKnight_male_skills.json'
sk = json.loads(strip(open(SK, encoding='utf-8').read()))
ef = sk['skill/swordman/weaponcombo.skl']['effect']

anims = ef['anims']; delays = ef['delays']; offsets = ef['offsets']; fdelays = ef['frame_delays']

# 16 段 -> effect 条目 idx（来自对齐表）
SEG = {
 'weaponcomboshort1': [40], 'weaponcomboshort2': [41], 'weaponcomboshort3': [42],
 'weaponcomboblade1': [3, 4, 5], 'weaponcomboblade2': [6, 7, 8, 9],
 'weaponcomboblade3': [10, 11, 12, 13], 'weaponcomboblade4': [46],
 'weaponcomboblunt1': [0, 29], 'weaponcomboblunt2': [1, 30, 31],
 'weaponcomboblunt3': [32, 33, 34, 35, 36], 'weaponcomboblunt4': [37, 38, 39],
 'weaponcomboheavy1': [2], 'weaponcomboheavy2': [47, 48, 49, 50, 51, 52, 53, 54, 55, 56],
 'weaponcombolight1': [14, 15, 16, 17, 18, 19], 'weaponcombolight2': [14, 20, 21, 22, 23, 24],
 'weaponcombolight3': [14, 25, 26, 27, 28],
}

def seg_entry(idxs):
    e = {'anims': [anims[i] for i in idxs], 'offsets': [offsets[i] for i in idxs]}
    dl = [delays[i] for i in idxs]
    if any(dl):
        e['delays'] = dl
    if any(fdelays[i] for i in idxs):
        e['frame_delays'] = [fdelays[i] for i in idxs]
    return e

WEAPONS = {
 'ssword':    ['weaponcomboshort1', 'weaponcomboshort2', 'weaponcomboshort3'],
 'katana':    ['weaponcomboblade1', 'weaponcomboblade2', 'weaponcomboblade3', 'weaponcomboblade4'],
 'club':      ['weaponcomboblunt1', 'weaponcomboblunt2', 'weaponcomboblunt3', 'weaponcomboblunt4'],
 'hsword':    ['weaponcomboheavy1', 'weaponcomboheavy2'],
 'beamsword': ['weaponcombolight1', 'weaponcombolight2', 'weaponcombolight3'],
}

out = {}
for w, segs in WEAPONS.items():
    out[w] = [seg_entry(SEG[s]) for s in segs]
    print('%-10s segs=%d  %s' % (w, len(segs), [s for s in segs]))

json.dump(out, open('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_refactor.json', 'w', encoding='utf-8'),
          ensure_ascii=False, indent='\t')
print('\n[saved] main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_refactor.json')
