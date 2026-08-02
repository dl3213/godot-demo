#!/usr/bin/env python3
"""按 atgunner.chr 的完整动画集重建女枪 anim_clips。
逐帧序列模型：每个动画 = body 帧序列(含复用) + 每帧时长(含 hold)，严格按 .ani 原文件。
用法: python tools/rebuild_gunner_anims.py
"""
import os, sys, json, re
sys.path.insert(0, os.path.dirname(__file__))
from parse_ani import parse_ani

ANI_DIR = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/gunner/atanimation"
CHR_DUMP = r"C:/Workspace/4dev/godot/godot-demo/tools/atgunner_chr_full.txt"
GUNNER_JSON = r"C:/Workspace/4dev/godot/godot-demo/main/player/Gunner_female/Gunner_female.json"

# 基础状态 -> 单 .ani 文件（严格按原文件）
BASIC_SINGLE = {
    "Attack1": "attack1", "Attack2": "attack2",
    "Stay": "stay", "Move": "move", "Dash": "dash", "DashAttack": "dashattack",
    "Jump": "jump", "Damage1": "damage1", "Damage2": "damage2",
    "Down": "down", "Overturn": "overturn", "Guard": "bulletguard",
    "Rest": "rest", "Sit": "sit",
}
# 多段组合：JumpAttack = ready+shoot+end（.chr etc motion 归为一组）
BASIC_MULTI = {
    "JumpAttack": ["jumpattackready", "jumpattackshoot", "jumpattackend"],
}
LOOP_ANIMS = {"Stay", "Move", "Dash", "Rest", "Sit"}


def read_frames(ani_name):
    p = os.path.join(ANI_DIR, ani_name + ".ani")
    if not os.path.exists(p):
        return None
    data = open(p, "rb").read()
    sprites, frames = parse_ani(data)
    return (sprites, frames) if frames else None


def make_clip(ani_names, loop, image_pos):
    """拼出动画 clip —— 全部用简单模型 start/count/fps。"""
    seq, raw_durs = [], []
    for a in ani_names:
        r = read_frames(a)
        if not r:
            return None
        for f in r[1]:
            seq.append(f["param"])
            raw_durs.append(f["delay"] if f["delay"] else 1000)
    # fps = 平均真实帧率（排除 hold 不计入，仅作 SpriteFrames 基准）
    real = [d for d in raw_durs if d < 1000]
    fps = round(1000 / (sum(real) / len(real)), 2) if real and len(seq) > 1 else 8.0
    return {
        "dir": "basic/" + ani_names[0],
        "start": min(seq),
        "count": max(seq) - min(seq) + 1,
        "fps": fps,
        "loop": loop,
        "image_pos": image_pos,
    }


def main():
    t = open(CHR_DUMP, encoding="utf-8").read()
    etc_m = re.search(r'\[node\] etc motion\n(.*?)(?=\n\s*\[node\])', t, re.S)
    etc_anis = re.findall(r'str\[\d+\]=atanimation/(\w+)\.ani', etc_m.group(1)) if etc_m else []
    etc_anis = list(dict.fromkeys(etc_anis))

    clips = {}

    # 基础状态（严格按原 .ani 单文件）
    for state, a in BASIC_SINGLE.items():
        c = make_clip([a], state in LOOP_ANIMS, [-238, -327])
        if c:
            clips[state] = c
            print(f"{state}: {('frames='+str(c['frames'])) if 'frames' in c else ('start='+str(c['start'])+' count='+str(c['count']))}")

    # JumpAttack 多段
    c = make_clip(BASIC_MULTI["JumpAttack"], False, [-238, -327])
    if c:
        clips["JumpAttack"] = c
        print(f"JumpAttack: {('frames='+str(c['frames'])) if 'frames' in c else ('start='+str(c['start'])+' count='+str(c['count']))}")

    # etc motion 里引用 gg_body 的动画（单文件逐帧）
    skip = set(BASIC_SINGLE.values()) | {"jumpattackready", "jumpattackshoot", "jumpattackend"}
    for a in etc_anis:
        if a in skip or a in ("attack1", "attack2", "jumpattack"):
            continue
        r = read_frames(a)
        if not r:
            continue
        if not r[0] or "gg_body" not in r[0][0]:
            continue
        c = make_clip([a], False, [-238, -327])
        if c:
            clips[a] = c

    d = json.load(open(GUNNER_JSON, encoding="utf-8-sig"))
    d["anim_clips"] = clips
    json.dump(d, open(GUNNER_JSON, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(f"\n完成: anim_clips 共 {len(clips)} 个动画")


if __name__ == "__main__":
    main()
