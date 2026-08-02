#!/usr/bin/env python3
"""给三个角色(GhostKnight_male/female、Gunner_female)的 anim_clips 补充每帧 delay 数组。

delay[i] = body 帧 (start+i) 在对应 .ani 里所有条目的延迟之和（每条 hold 上限 1s）。
用法: python tools/add_anim_delays.py
"""
import os, sys, json
sys.path.insert(0, os.path.dirname(__file__))
from parse_ani import parse_ani

BASE = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character"
PROJ = r"C:/Workspace/4dev/godot/godot-demo/main/player"
HOLD_CAP_MS = 1000

# 角色 -> (json 路径, .ani 目录)
CHARACTERS = {
    "GhostKnight_male":   (f"{PROJ}/GhostKnight_male/GhostKnight_male.json",   f"{BASE}/swordman/animation"),
    "GhostKnight_female": (f"{PROJ}/GhostKnight_female/GhostKnight_female.json", f"{BASE}/swordman/atanimation"),
    "Gunner_female":      (f"{PROJ}/Gunner_female/Gunner_female.json",          f"{BASE}/gunner/atanimation"),
}


def ani_name_from_dir(d: str) -> str:
    """dir 如 'basic/Stay' → 'stay'（.ani 文件名去扩展名、小写）。"""
    if not d:
        return ""
    return d.replace("\\", "/").split("/")[-1].lower()


def compute_delays(ani_path, start, count):
    """返回 [start..start+count-1] 每个 body 帧的延迟(ms)数组。
    帧延迟 = .ani 里该 param 所有条目的 delay 之和，每条 hold 上限 HOLD_CAP_MS。
    """
    if not os.path.exists(ani_path):
        return None
    data = open(ani_path, "rb").read()
    try:
        sprites, frames = parse_ani(data)
    except Exception:
        return None
    per_frame = {}
    for f in frames:
        p = f["param"]
        d = f["delay"] if f["delay"] else 100
        d = min(d, HOLD_CAP_MS)  # hold 上限 1s
        per_frame[p] = per_frame.get(p, 0) + d
    result = []
    for i in range(count):
        idx = start + i
        result.append(per_frame.get(idx, 100))  # 缺失帧给默认 100ms
    return result


def main():
    for char, (json_path, ani_dir) in CHARACTERS.items():
        d = json.load(open(json_path, encoding="utf-8-sig"))
        clips = d.get("anim_clips", {})
        added = 0
        missing = []
        for key, clip in clips.items():
            ani_name = ani_name_from_dir(clip.get("dir", ""))
            start = clip.get("start", 0)
            count = clip.get("count", 0)
            if count <= 0 or not ani_name:
                missing.append(f"{key}(无dir/start)")
                continue
            delays = compute_delays(f"{ani_dir}/{ani_name}.ani", start, count)
            if delays is None:
                missing.append(f"{key}({ani_name}.ani缺失)")
                continue
            clip["delay"] = delays
            added += 1
        json.dump(d, open(json_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        print(f"{char}: 加了 delay 的 {added}/{len(clips)} 个, 缺 {missing[:5]}")
        # 抽查
        for k in ["Attack1", "Stay", "Move"]:
            c = clips.get(k)
            if c and "delay" in c:
                print(f"  {k}: start={c['start']} count={c['count']} delay={c['delay']}")


if __name__ == "__main__":
    main()
