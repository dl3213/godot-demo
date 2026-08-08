#!/usr/bin/env python3
"""
MUGEN .cns/.st 属性解析 - P4

用法:
    python tools/mugen_cns.py <unpack.json>

CNS 语法（实测 Mai-KOFM.cns）:
    [Data]              角色属性（life/power/attack/defence/...）
    [Size]              尺寸（xscale/yscale/ground.back/front/height/...）
    [Velocity]          速度（walk.fwd/back/run.fwd/jump.y/...）
    [Statedef N]        状态定义（type/movetype/physics/anim/ctrl 摘要）
    [State N]           状态内部（触发逻辑，仅摘要）

合并主 cns + st/st0-9 全部文件。产物:
    {输出目录}/cns.json   # {data, size, velocity, statedefs[], files[]}

纯标准库。
"""
import json
import os
import re
import sys

_SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
_KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
_STATEDEF_RE = re.compile(r"^Statedef\s+(-?\d+)$", re.I)
_STATE_RE = re.compile(r"^State\s+(-?\d+)$", re.I)
_STATE_BLOCK_RE = re.compile(r"^State\s+(-?\d+)(?:\s*,\s*.*)?$", re.I)

_DATA_KEYS = {"life", "power", "attack", "defence", "fall.defence_up",
              "liedown.time", "airjuggle", "sparkno", "guard.sparkno",
              "ko.echo", "volume", "ailevel", "jump.num", "jump.neu",
              "jump.back", "jump.fwd", "aircontrol", "hightjump.num",
              "hightjump.neu", "hightjump.back", "hightjump.fwd",
              "hightjump.height", "juggle", "juggle.air", "crowntype",
              "crownheight", "crownkof", "wallekko", "wallbounce",
              "kof.wallbounce", "kof.sparkno", "attack.z", "attack.zdepth"}
_SIZE_KEYS = {"xscale", "yscale", "ground.back", "ground.front", "air.back",
              "air.front", "height", "attack.dist", "proj.attack.dist",
              "proj.doscale", "head.pos", "mid.pos", "shadowoffset",
              "draw.offset"}
_VEL_KEYS = {"walk.fwd", "walk.back", "run.fwd", "run.back", "jump.y",
             "jump.neu", "jump.back", "jump.fwd", "runjump.fwd",
             "runjump.back", "airjump.num", "airjump.height"}


def _strip_comment(line: str) -> str:
    idx = line.find(";")
    return line[:idx] if idx >= 0 else line


def _parse_int_2d(val: str):
    parts = [int(x) for x in re.split(r"[,\s]+", val.strip()) if x]
    return parts[:2] if parts else None


def parse_cns(path: str) -> dict:
    """解析单个 .cns → {"data": {}, "size": {}, "velocity": {}, "statedefs": []}"""
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()

    out = {"data": {}, "size": {}, "velocity": {}, "statedefs": []}
    section = None
    cur_statedef = None
    cur_state_block = None   # "[State N, name]" 块内（捕捉 PlaySnd）
    in_playsnd = False

    for raw in lines:
        s = _strip_comment(raw).strip()
        if not s:
            continue

        m = _SECTION_RE.match(s)
        if m:
            secname = m.group(1).strip()
            sd = _STATEDEF_RE.match(secname)
            if sd:
                section = "statedef"
                cur_statedef = {"id": int(sd.group(1))}
                out["statedefs"].append(cur_statedef)
                cur_state_block = None
                in_playsnd = False
                continue
            sb = _STATE_BLOCK_RE.match(secname)
            if sb:
                section = "state"
                cur_state_block = sb.group(1)
                in_playsnd = False
                continue
            section = secname.lower()
            cur_statedef = None
            cur_state_block = None
            in_playsnd = False
            continue

        m = _STATEDEF_RE.match(s)
        if m and section is None:
            cur_statedef = {"id": int(m.group(1))}
            out["statedefs"].append(cur_statedef)
            continue

        if section == "data" and cur_statedef is None:
            kv = _KEYVAL_RE.match(s)
            if kv and kv.group(1).lower() in _DATA_KEYS:
                out["data"][kv.group(1).lower()] = kv.group(2)
            continue

        if section == "size":
            kv = _KEYVAL_RE.match(s)
            if kv and kv.group(1).lower() in _SIZE_KEYS:
                val = kv.group(2)
                if kv.group(1).lower() in ("head.pos", "mid.pos", "draw.offset"):
                    val = _parse_int_2d(val)
                out["size"][kv.group(1).lower()] = val
            continue

        if section == "velocity":
            kv = _KEYVAL_RE.match(s)
            if kv and kv.group(1).lower() in _VEL_KEYS:
                out["velocity"][kv.group(1).lower()] = kv.group(2)
            continue

        # Statedef 内摘要（type/movetype/physics/anim/ctrl/velset 等）
        if cur_statedef is not None:
            kv = _KEYVAL_RE.match(s)
            if kv:
                key = kv.group(1).lower()
                val = kv.group(2).strip()
                if cur_state_block is not None:
                    # [State N, name] 块内：只捕 PlaySnd（MUGEN 音效，snd = g,s）
                    if key == "type" and val.lower() == "playsnd":
                        in_playsnd = True
                    elif key == "value" and in_playsnd:
                        try:
                            parts = _parse_int_2d(val)
                        except ValueError:
                            parts = None  # 变量形式（如 S192）跳过
                        if parts:
                            cur_statedef.setdefault("sounds", [])
                            if parts not in cur_statedef["sounds"]:
                                cur_statedef["sounds"].append(parts)
                        in_playsnd = False
                    continue
                if key in ("type", "movetype", "physics", "anim", "ctrl",
                           "velset", "sprpriority", "poweradd", "juggle"):
                    cur_statedef[key] = val

    return out


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN .cns/.st 属性解析")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = manifest["output_dir"]

    # 收集 cns + st/st0-9 全部引用文件
    files_sec = manifest["files"]
    cns_paths = []
    for key in ["cns", "st", "st0", "st1", "st2", "st3", "st4",
                "st5", "st6", "st7", "st8", "st9"]:
        entry = files_sec.get(key)
        if entry and entry.get("exists") and entry["path"] not in cns_paths:
            cns_paths.append(entry["path"])

    if not cns_paths:
        print(f"[cns] 错误: 未找到 CNS/ST 文件")
        return 1

    merged = {"data": {}, "size": {}, "velocity": {}, "statedefs": [],
              "files": [os.path.basename(p) for p in cns_paths]}
    seen_statedef = set()
    for p in cns_paths:
        part = parse_cns(p)
        for sec in ("data", "size", "velocity"):
            merged[sec].update(part[sec])
        for sd in part["statedefs"]:
            if sd["id"] not in seen_statedef:
                seen_statedef.add(sd["id"])
                merged["statedefs"].append(sd)
    merged["statedefs"].sort(key=lambda sd: sd["id"])

    out_path = os.path.join(out_dir, "cns.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False, indent=1)

    print(f"[cns] 文件 {len(merged['files'])} / 属性 {len(merged['data'])}"
          f" / 尺寸 {len(merged['size'])} / 速度 {len(merged['velocity'])}"
          f" / Statedef {len(merged['statedefs'])}")
    print(f"[cns] -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
