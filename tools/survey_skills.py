#!/usr/bin/env python3
"""三角色技能系统可行性统计：command 可解析 + 动画在 anim_clips + 特效打包。

输出：每个角色的可用技能清单（指令文本、动画、特效、音效、MP/冷却待提取标记）。
"""
import json
import os
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

BASE = r"C:/Workspace/4dev/godot/godot-demo/main/player"
DIR_MAP = {"→": "R", "←": "L", "↑": "U", "↓": "D"}


def parse_cmd(cmd: str):
    """解析 DNF 指令文本 → (方向序列, 终结键) 或 None。支持 →→+Z、↓↑+Z、Z、↑(按住)+Z。"""
    if not cmd:
        return None
    cmd = cmd.replace("操作指令", "").replace(":", "").replace("：", "").replace(" ", "")
    # 特殊前置（动作中/被攻击中/跳跃状态/流心动作）暂不支持 → None
    if any(k in cmd for k in ["动作中", "被攻击", "被背击", "跳跃状态", "按住稍停", "流心"]):
        return None
    m = re.match(r"^(.*?)[+＋]([A-Za-z]+)$", cmd)
    if not m:
        # 无方向序列：纯键（Z / Space / X）
        if re.fullmatch(r"(Z|X|Space|C)", cmd):
            return ([], cmd)
        return None
    seq, key = m.group(1), m.group(2)
    if not re.fullmatch(r"(Z|X|Space|C)", key):
        return None
    dirs = [DIR_MAP.get(ch) for ch in seq]
    if any(d is None for d in dirs):
        return None
    return (dirs, key)


def main():
    for c in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
        cfg = json.load(open(os.path.join(BASE, c, c + ".json"), encoding="utf-8"))
        clips = {k.lower() for k in cfg.get("anim_clips", {})}
        sk = json.load(open(os.path.join(BASE, c, c + "_skills.json"), encoding="utf-8"))
        eff_dir = os.path.join(BASE, c, "effect")
        packed = set(os.listdir(eff_dir)) if os.path.isdir(eff_dir) else set()
        ok = []
        for key, v in sk.items():
            if v.get("type") != "[active]":
                continue
            parsed = parse_cmd(v.get("command") or "")
            if not parsed:
                continue
            anims = v.get("animation") or []
            if not anims or anims[0].lower() not in clips:
                continue
            fx = v.get("effect") or {}
            fx_dir = (fx.get("dir") or "").rstrip("/").split("/")[-1]
            if fx_dir and fx_dir not in packed:
                continue
            ok.append((key.split("/")[-1], v.get("name"), parsed, len(anims), v.get("sound") or ""))
        print(f"=== {c}: 可用技能 {len(ok)} 个")
        for name, cn, parsed, na, snd in ok[:25]:
            dirs, key = parsed
            print(f"    {name} <- {''.join(dirs)}+{key} | anim={na}段 sound={snd.split('/')[-1] if snd else '-'}")


if __name__ == "__main__":
    main()
