# -*- coding: utf-8 -*-
import os, glob, re, json, importlib.util

spec = importlib.util.spec_from_file_location('dnf_tools', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

CLIENT = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman"
BODY = os.path.join(CLIENT, 'animation')
EFF = os.path.join(CLIENT, 'effect', 'animation', 'weaponcombo')
SKILLS = r"main/player/GhostKnight_male/GhostKnight_male_skills.json"

# ---- 1) body 16 段 ----
body_names = (['weaponcomboshort%d' % i for i in (1, 2, 3)] +
              ['weaponcomboblade%d' % i for i in (1, 2, 3, 4)] +
              ['weaponcomboblunt%d' % i for i in (1, 2, 3, 4)] +
              ['weaponcomboheavy%d' % i for i in (1, 2)] +
              ['weaponcombolight%d' % i for i in (1, 2, 3)])

body = {}
for n in body_names:
    p = os.path.join(BODY, n + '.ani')
    fr = m.CharAttackBoxesTool.parse_ani_full(p)
    atk = [i for i, f in enumerate(fr) if f['attack']]
    dmg = [i for i, f in enumerate(fr) if f['damage']]
    body[n] = {'file': n + '.ani', 'frames': len(fr), 'atk_frames': atk, 'dmg_frames': dmg}

# ---- 2) effect 源文件 -> (weapon, seg) ----
def eff_seg(fn):
    b = fn.lower()
    mo = re.match(r'short_new_0?(\d)', b)
    if mo: return ('short', int(mo.group(1)))
    if b == 'short.ani': return ('short', 0)
    mo = re.match(r'light(\d)-\d', b)
    if mo: return ('light', int(mo.group(1)))
    if b == 'light.ani': return ('light', 0)
    mo = re.match(r'katananew_?(\d)', b) or re.match(r'katana_new(\d)', b)
    if mo: return ('blade', int(mo.group(1)))
    if 'ura_katana_eff' in b: return ('blade', 4)
    mo = re.match(r'reslash_blunt0?(\d)', b)
    if mo: return ('blunt', int(mo.group(1)) + 1)
    if b == 'blunt.ani': return ('blunt', 1)
    if b == 'blunt_new.ani': return ('blunt', 2)
    if b == 'heavy.ani': return ('heavy', 1)
    if 'ura_ls_wind' in b: return ('heavy', 2)
    if b == 'blade.ani': return ('blade', 0)
    return ('?', -1)

eff_files = {}
for p in sorted(glob.glob(os.path.join(EFF, '*.ani'))):
    fn = os.path.basename(p)
    if '[pvp]' in fn.lower():
        continue
    sp, fr = m.ParseAniTool.parse_ani(open(p, 'rb').read())
    img = ''
    for f in fr:
        nm = (f.get('path') or '').replace('\\', '/').split('/')[-1]
        if nm.endswith('.img'):
            nm = nm[:-4]
        if nm and nm != '?':
            img = nm; break
    w, s = eff_seg(fn)
    eff_files[fn] = {'frames': len(fr), 'img': img, 'weapon': w, 'seg': s,
                     'pos': (fr[0]['x'], fr[0]['y']) if fr else None}

# ---- 3) skills.json effect.anims 57 条 -> 源文件 ----
strip = lambda s: s[1:] if s and s[0] == '\ufeff' else s
sk = json.loads(strip(open(SKILLS, encoding='utf-8').read()))
ef = sk['skill/swordman/weaponcombo.skl']['effect']
anims = ef['anims']
print("=== 57 effect.anims -> source file -> weapon/seg ===")
# build queue per img name (in source order)
from collections import defaultdict
q = defaultdict(list)
for fn in sorted(eff_files):
    q[eff_files[fn]['img']].append(fn)

assigned = []
for i, a in enumerate(anims):
    fn = q.get(a, [])
    src = fn.pop(0) if fn else None
    info = eff_files.get(src, {})
    assigned.append((i, a, src, info.get('weapon', '?'), info.get('seg', -1)))
    print("  %2d %-28s %-38s %s/%s" % (i, a, src, info.get('weapon', '?'), info.get('seg', -1)))

# ---- 4) group effect entries by (weapon, seg) ----
grp = defaultdict(list)
for i, a, src, w, s in assigned:
    grp[(w, s)].append(i)

print("\n=== ALIGNMENT: body segment -> effect entries ===")
weapon_of = {'weaponcomboshort': 'short', 'weaponcomboblade': 'blade',
             'weaponcomboblunt': 'blunt', 'weaponcomboheavy': 'heavy',
             'weaponcombolight': 'light'}
out = {}
for n in body_names:
    wkey = None
    for k, v in weapon_of.items():
        if n.startswith(k.replace('ome', '')) or n.startswith(k):
            wkey = v
    mo = re.search(r'(\d+)$', n)
    seg = int(mo.group(1)) if mo else 0
    effs = grp.get((wkey, seg), [])
    effs_common = grp.get((wkey, 0), [])
    out[n] = {'frames': body[n]['frames'], 'atk_frames': body[n]['atk_frames'],
              'effects_idx': effs, 'effects_common': effs_common}
    print("  %-20s body_frames=%-2d ATK@%-12s eff_idx=%s common=%s" %
          (n, body[n]['frames'], str(body[n]['atk_frames']), effs, effs_common))

os.makedirs('.tmp', exist_ok=True)
json.dump({'body': body, 'effect_assign': assigned,
           'group': {("%s/%s" % k): v for k, v in grp.items()}},
          open('.tmp/weaponcombo_alignment.json', 'w', encoding='utf-8'),
          ensure_ascii=False, indent=1)
print("\n[saved] .tmp/weaponcombo_alignment.json")
