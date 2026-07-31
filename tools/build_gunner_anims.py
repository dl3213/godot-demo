#!/usr/bin/env python3
"""构建女枪手 anim_clips：解析基础状态对应的 .ani，输出 start/count/fps。

用法: python tools/build_gunner_anims.py
"""
import os, sys, json
sys.path.insert(0, os.path.dirname(__file__))
from parse_ani import parse_ani

ANI_DIR = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/gunner/atanimation"

# 游戏状态 → 枪手 .ani 文件名（基础动作）
STATE_MAP = {
    "Stay": "stay", "Move": "move", "Dash": "dash", "DashAttack": "dashattack",
    "Attack1": "attack1", "Attack2": "attack2", "Attack3": None,
    "Jump": "jump", "JumpAttack": "jumpattack", "Damage1": "damage1",
    "Damage2": "damage2", "Down": "down", "Overturn": "overturn",
    "Guard": "bulletguard", "Rest": "rest", "Sit": "sit",
}

# 循环类动画
LOOP_ANIMS = {"Stay", "Move", "Dash", "Rest", "Sit"}


def build():
    clips = {}
    for state, ani_name in STATE_MAP.items():
        if not ani_name:
            print(f"{state}: (未映射，枪手无 attack3)")
            continue
        p = os.path.join(ANI_DIR, ani_name + ".ani")
        if not os.path.exists(p):
            clips[state] = None
            print(f"{state} <- {ani_name}.ani: (缺失)")
            continue
        data = open(p, "rb").read()
        sprites, frames = parse_ani(data)
        if not frames:
            print(f"{state} <- {ani_name}.ani: 无帧")
            continue
        params = [f["param"] for f in frames]
        delays = [f["delay"] for f in frames if f["delay"]]
        start = min(params)
        end = max(params)
        count = end - start + 1
        # fps：排除 DNF 的"停住"标记（delay>=1000ms，通常是末尾帧），取真实帧的均值
        real_delays = [d for d in delays if d < 1000]
        if real_delays and count > 1:
            fps = round(1000 / (sum(real_delays) / len(real_delays)), 2)
        else:
            fps = 8.0  # 1 帧动画或全 hold 时给默认
        # 帧是否连续（无缺口）
        contig = (count == len(set(params)))
        clip = {"dir": "basic/" + ani_name, "start": start, "count": count, "fps": fps,
                "loop": state in LOOP_ANIMS}
        clips[state] = clip
        print(f"{state} <- {ani_name}.ani: start={start} count={count} fps={fps} "
              f"loop={clip['loop']} 连续={contig} (params {min(params)}..{max(params)})")
    return clips


if __name__ == "__main__":
    build()
