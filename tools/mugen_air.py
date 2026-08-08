#!/usr/bin/env python3
"""
MUGEN AIR 动画解析 - P2

用法:
    python tools/mugen_air.py <unpack.json>

AIR 语法（Oracle 评审 + 实测确认，Mai-KOFM.air 263 动作）:
    [Begin Action N]            动作开头（N 为保留动作号）
    Clsn2Default: 2             默认受击盒声明（新语法，随后 N 行 Clsn2[i] = ...）
      Clsn2[0] = -17, -85, 20, 1
    Clsn2: 2                    旧语法块声明（随后 N 行 Clsn2: x1, y1, x2, y2）
      Clsn2: -36, 1, 29, -24
    Loopstart                   循环起点
    0,0, 0,0, 4                 帧行: group,image, x,y, ticks[,flip[,blend]]
    0,5, 0,0, 3,H               flip=H/V/HV；blend=A/S/ASxxxDyyy

Clsn 语法与 mugenversion 不严格绑定（Fighter Factory 对 2001 目标也写新语法），
必须同时支持两种。Clsn 块作用于后续帧，直到重新定义；ClsnNDefault 作用于
无自有框的帧。

产物:
    {输出目录}/anims.json   # {action_no: {name, loopstart, frames[]}}
    {输出目录}/clsn.json    # 碰撞盒摘要（去重合并）

纯标准库。
"""
import json
import os
import re
import sys

# 保留动作号 → 语义名（MUGEN 标准动作映射）
ACTION_NAMES = {
    0: "Stand", 1: "Crouch", 2: "CrouchAtk", 3: "CrouchAtk", 4: "CrouchAtk",
    5: "Turn", 6: "Turn", 7: "Taunt",
    10: "Crouch", 11: "Crouch", 12: "Crouch",
    20: "WalkF", 21: "WalkB",
    30: "JumpStart", 31: "Jump", 32: "JumpLand", 33: "JumpLand",
    40: "JumpUp", 41: "JumpF", 42: "JumpB", 43: "JumpUpB",
    44: "JumpNeutral", 45: "JumpUpF", 46: "JumpBack",
    50: "AirAtk", 51: "AirAtk", 52: "AirAtk", 53: "AirAtk",
    54: "AirAtk", 55: "AirAtk", 56: "AirAtk", 57: "AirAtk",
    100: "RunF", 105: "RunB",
    110: "BackHop", 111: "FwdHop", 112: "HopBack", 113: "HopFwd",
    120: "GuardF", 121: "GuardB", 122: "GuardC", 123: "GuardC", 124: "GuardC",
    130: "Recovery", 131: "Recovery", 132: "Recovery", 133: "Recovery",
    140: "GuardBreak", 150: "Knockdown", 151: "Knockdown", 152: "Knockdown",
    155: "Fall", 156: "Fall", 160: "Wakeup",
    5000: "HitLight", 5001: "HitMedium", 5002: "HitHeavy", 5003: "HitAir",
    5010: "HitLight", 5011: "HitMedium", 5012: "HitHeavy", 5013: "HitAir",
    5020: "HitCrouch", 5021: "HitCrouch", 5022: "HitCrouch",
    5030: "Down", 5031: "Down", 5032: "Down", 5033: "Down",
    5040: "DownBound", 5041: "DownBound",
    5050: "DownGetHit",
    5060: "DownRecover",
    5070: "DeathStart",
    5080: "Death",
    5100: "LieDown", 5101: "LieDown", 5102: "LieDown", 5110: "LieDown",
    5120: "GetUp", 5121: "GetUp", 5122: "GetUp",
    5130: "GetUpFwd", 5131: "GetUpBwd",
    5150: "Stun",
    5200: "ThrowStart", 5210: "ThrowHit", 5220: "ThrowRecover",
    5300: "GuardBreak", 5310: "GuardBreak",
}

_ACTION_RE = re.compile(r"^\[Begin Action\s+(-?\d+)\]")
_FRAME_RE = re.compile(
    r"^(\d+)\s*,\s*(\d+)\s*,\s*(-?\d+)\s*,\s*(-?\d+)\s*,\s*(-?\d+)"
    r"(?:\s*,\s*([HVAhva]{1,2}))?"          # flip: H/V/HV
    r"(?:\s*,\s*([A-Sa-s][\w/.]*))?"        # blend: A/S/ASxxxDyyy
    r"(?:\s*,\s*([\d.]+)\s*,\s*([\d.]+))?"  # xscale, yscale (1.1+)
    r"(?:\s*,\s*(-?[\d.]+))?"               # angle (1.1+)
)
_CLSN_DEFAULT_RE = re.compile(r"^Clsn(\d)Default:\s*(\d+)$", re.I)
_CLSN_NEW_RE = re.compile(r"^Clsn(\d)\[(\d+)\]\s*=\s*(.+)$", re.I)
_CLSN_OLD_RE = re.compile(r"^Clsn(\d):\s*(.*)$", re.I)


def _strip_comment(line: str) -> str:
    idx = line.find(";")
    return line[:idx] if idx >= 0 else line


def _parse_rect(text: str):
    """'x1, y1, x2, y2' → [x1,y1,x2,y2]（min/max 归一化）。"""
    parts = [int(x) for x in re.split(r"[,\s]+", text.strip()) if x]
    if len(parts) != 4:
        return None
    x1, y1, x2, y2 = parts
    return [min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)]


def _parse_frame(s: str):
    m = _FRAME_RE.match(s)
    if not m:
        return None
    return {
        "sprite": [int(m.group(1)), int(m.group(2))],
        "offset": [int(m.group(3)), int(m.group(4))],
        "ticks": int(m.group(5)),
        "flip": m.group(6).upper() if m.group(6) else None,
        "blend": m.group(7) if m.group(7) else None,
        "scale": [float(m.group(8)) if m.group(8) else 1.0,
                  float(m.group(9)) if m.group(9) else 1.0],
        "angle": float(m.group(10)) if m.group(10) else 0.0,
    }


def parse_air(path: str) -> dict:
    """解析 .air → {action_no_str: {name, loopstart, frames[]}}。"""
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()

    actions: dict = {}
    cur_id = None
    cur = None
    clsn1_default = None
    clsn2_default = None
    pending = None  # {"key","remain","boxes","is_default","style"}

    def apply_pending():
        """pending 块完成 → 设为默认或附加到上一帧。"""
        nonlocal clsn1_default, clsn2_default, pending
        if pending is None:
            return
        key, boxes = pending["key"], pending["boxes"]
        if pending["is_default"]:
            if key == "1":
                clsn1_default = [list(r) for r in boxes]
            else:
                clsn2_default = [list(r) for r in boxes]
        else:
            if boxes and cur and cur["frames"]:
                cur["frames"][-1][f"clsn{key}"] = [list(r) for r in boxes]
        pending = None

    def finalize():
        if cur_id is not None and cur is not None:
            actions[str(cur_id)] = cur

    for raw in lines:
        s = _strip_comment(raw).strip()
        if not s:
            continue

        m = _ACTION_RE.match(s)
        if m:
            finalize()
            cur_id = int(m.group(1))
            cur = {"name": ACTION_NAMES.get(cur_id, f"Custom{cur_id}"),
                   "loopstart": -1, "frames": []}
            clsn1_default = clsn2_default = None
            pending = None
            continue
        if cur is None:
            continue

        # Loopstart
        if s.lower() == "loopstart":
            cur["loopstart"] = len(cur["frames"])
            continue

        # 负 time 结束行（-1 = 不循环，循环由 Loopstart 标记）
        if re.match(r"^\s*-\d+\s*$", s):
            continue

        # 帧行
        frame = _parse_frame(s)
        if frame:
            if pending:  # 未完成的 Clsn 块 → 丢弃
                pending = None
            if clsn1_default:
                frame["clsn1"] = [list(r) for r in clsn1_default]
            if clsn2_default:
                frame["clsn2"] = [list(r) for r in clsn2_default]
            cur["frames"].append(frame)
            continue

        # ClsnNDefault: N（新语法默认块，随后 N 行 ClsnN[i] = ...）
        m = _CLSN_DEFAULT_RE.match(s)
        if m:
            apply_pending()
            pending = {"key": m.group(1), "remain": int(m.group(2)),
                       "boxes": [], "is_default": True, "style": None}
            continue

        # ClsnN[i] = x1,y1,x2,y2（新语法）
        m = _CLSN_NEW_RE.match(s)
        if m:
            rect = _parse_rect(m.group(3))
            if rect is None:
                continue
            if pending and pending["is_default"] and pending["style"] is None:
                pending["style"] = "new"
            if pending and pending["style"] == "new" and pending["is_default"]:
                pending["boxes"].append(rect)
                pending["remain"] -= 1
                if pending["remain"] <= 0:
                    apply_pending()
            else:
                if cur["frames"]:
                    cur["frames"][-1].setdefault(
                        f"clsn{m.group(1)}", []).append(rect)
            continue

        # ClsnN: rest（旧语法：块声明 N 或框数据行）
        m = _CLSN_OLD_RE.match(s)
        if m:
            key, rest = m.group(1), m.group(2).strip()
            if rest.isdigit():
                apply_pending()
                pending = {"key": key, "remain": int(rest), "boxes": [],
                           "is_default": False, "style": "old"}
                continue
            rect = _parse_rect(rest)
            if rect is None:
                continue
            if pending and pending["style"] == "old" and \
                    pending["key"] == key and not pending["is_default"]:
                pending["boxes"].append(rect)
                pending["remain"] -= 1
                if pending["remain"] <= 0:
                    apply_pending()
            else:
                if cur["frames"]:
                    cur["frames"][-1].setdefault(f"clsn{key}", []).append(rect)
            continue

        # 其他（Clsn1Default 无参、Interpolate、未知行）忽略
        continue

    finalize()
    return actions


def build_clsn_summary(actions: dict) -> dict:
    """碰撞盒摘要：{action_no: {clsn1: [...], clsn2: [...]}} 去重合并。"""
    summary = {}
    for aid, act in actions.items():
        c1, c2 = set(), set()
        for fr in act["frames"]:
            for r in fr.get("clsn1", []):
                c1.add(tuple(r))
            for r in fr.get("clsn2", []):
                c2.add(tuple(r))
        entry = {}
        if c1:
            entry["clsn1"] = [list(r) for r in sorted(c1)]
        if c2:
            entry["clsn2"] = [list(r) for r in sorted(c2)]
        if entry:
            summary[aid] = entry
    return summary


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN AIR 动画解析")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    air_path = manifest["files"].get("anim", {}).get("path") or \
               manifest["files"].get("air", {}).get("path")
    out_dir = manifest["output_dir"]
    if not air_path or not os.path.isfile(air_path):
        print(f"[air] 错误: 找不到 AIR: {air_path}")
        return 1

    actions = parse_air(air_path)
    summary = build_clsn_summary(actions)

    with open(os.path.join(out_dir, "anims.json"), "w", encoding="utf-8") as f:
        json.dump(actions, f, ensure_ascii=False, indent=1)
    with open(os.path.join(out_dir, "clsn.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=1)

    n_frames = sum(len(a["frames"]) for a in actions.values())
    n_loop = sum(1 for a in actions.values() if a["loopstart"] >= 0)
    n_clsn1 = sum(1 for a in actions.values() if any(
        "clsn1" in fr for fr in a["frames"]))
    print(f"[air] 动作 {len(actions)} / 帧 {n_frames} / 循环 {n_loop} / 含Clsn1 {n_clsn1}")
    print(f"[air] -> {os.path.join(out_dir, 'anims.json')}")
    print(f"[air] -> {os.path.join(out_dir, 'clsn.json')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
