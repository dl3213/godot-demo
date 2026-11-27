# -*- coding: utf-8 -*-
"""里·鬼剑术 16 条 anim_clips 生成器（只读 PVF 解包 + 输出 JSON，不改项目文件）
输出: main/player/GhostKnight_male/weaponcombo/weaponcombo_anim_clips.json
"""
import os, json, importlib.util

spec = importlib.util.spec_from_file_location('dnf_tools', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

BODY = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/animation"
DRAFT = 'main/player/GhostKnight_male/weaponcombo/weaponcombo_boxless_draft.json'
OUT = 'main/player/GhostKnight_male/weaponcombo/weaponcombo_anim_clips.json'

NAMES = (['weaponcomboshort%d' % i for i in (1, 2, 3)] +
         ['weaponcomboblade%d' % i for i in (1, 2, 3, 4)] +
         ['weaponcomboblunt%d' % i for i in (1, 2, 3, 4)] +
         ['weaponcomboheavy%d' % i for i in (1, 2)] +
         ['weaponcombolight%d' % i for i in (1, 2, 3)])

with open(DRAFT, encoding='utf-8') as f:
    draft = json.load(f)

out = {}
for n in NAMES:
    p = os.path.join(BODY, n + '.ani')
    sprites, fr = m.ParseAniTool.parse_ani(open(p, 'rb').read())
    full = m.CharAttackBoxesTool.parse_ani_full(p)
    delays = [f['delay'] for f in fr]
    # PVF 原样：无 [DELAY] 的帧为 None（如 weaponcomboblunt2 f4）→ 按惯例沿用前一帧延迟
    for i in range(1, len(delays)):
        if delays[i] is None:
            delays[i] = delays[i - 1]
    if delays and delays[0] is None:
        delays[0] = 100
    frames = [f['param'] for f in fr]
    damage_box = {str(i): f['damage'] for i, f in enumerate(full) if f['damage']}
    attack_box = {str(i): f['attack'] for i, f in enumerate(full) if f['attack']}

    entry = {
        "dir": "skill/weaponcombo",
        "pvf_path": "character/swordman/animation/%s.ani" % n,
        "start": frames[0],
        "count": len(frames),
        "fps": round(1000.0 / delays[0], 2),
        "loop": False,
        "image_pos": [fr[0]['x'], fr[0]['y']],
        "delay": delays,
        "frames": frames,
        "damage_box": damage_box,
    }
    if attack_box:
        entry["attack_box"] = attack_box
        entry["attack_box_source"] = "原版：PVF 动画自带 [ATTACK BOX]（角色空间），无需 47 抵消"
    else:
        entry["attack_box"] = draft.get(n, {})
        entry["attack_box_source"] = "手写：PVF 无 ATTACK_BOX；本盒 = 受击盒(DAMAGE BOX)并集 + 前向外扩 40%，与 blade/blunt 原版盒同系，待实机微调"
    out[n] = entry
    print("%-20s frames=%-2d fps=%-6s dmg=%-2d atk=%s src=%s" %
          (n, entry['count'], entry['fps'], len(damage_box),
           len(attack_box) if attack_box else 'draft', entry['attack_box_source'][:6]))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
json.dump(out, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent='\t')
print("\n[saved]", OUT)
