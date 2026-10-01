# -*- coding: utf-8 -*-
import os, json, importlib.util

spec = importlib.util.spec_from_file_location('dnf_tools', 'tools/dnf/dnf_tools.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

CLIENT = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/animation"

BOXLESS = ['weaponcomboshort1', 'weaponcomboshort2', 'weaponcomboshort3',
           'weaponcomboheavy1', 'weaponcomboheavy2',
           'weaponcombolight1', 'weaponcombolight2', 'weaponcombolight3']

def dmg_rect(b):
    # 六元组 = [x1,y1,x2,y2,z1,z2] -> 两对角点
    x1, y1, x2, y2 = b[0], b[1], b[2], b[3]
    return (min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2))

print("=== draft attack_box for 8 boxless segments (from DAMAGE BOX union, +forward extension) ===")
out = {}
for seg in BOXLESS:
    fr = m.CharAttackBoxesTool.parse_ani_full(os.path.join(CLIENT, seg + '.ani'))
    boxes = {}
    for i, f in enumerate(fr):
        if not f['damage']:
            continue
        rs = [dmg_rect(b) for b in f['damage']]
        minx = min(r[0] for r in rs); miny = min(r[1] for r in rs)
        maxx = max(r[2] for r in rs); maxy = max(r[3] for r in rs)
        w = maxx - minx; h = maxy - miny
        # 攻击盒 = 受击盒并集，前方(maxx)外扩 40% 宽度（武器延伸），高度保持
        ext = int(w * 0.4)
        boxes[str(i)] = [[minx, miny, 0, w + ext, h, h]]
    out[seg] = boxes
    # 展示首帧与末帧
    keys = sorted(boxes, key=int)
    print("  %-20s frames=%d  first=%s  last=%s" %
          (seg, len(boxes), boxes.get('0'), boxes.get(keys[-1]) if keys else None))

json.dump(out, open('.tmp/weaponcombo_boxless_draft.json', 'w', encoding='utf-8'), indent=1)
print("\n[saved] .tmp/weaponcombo_boxless_draft.json")

print("\n=== 对照：原版盒尺度(blade/blunt) ===")
for seg in ['weaponcomboblade1', 'weaponcomboblunt1']:
    fr = m.CharAttackBoxesTool.parse_ani_full(os.path.join(CLIENT, seg + '.ani'))
    print("  %s:" % seg)
    for i, f in enumerate(fr):
        if f['attack']:
            print("     f%d %s" % (i, f['attack']))
