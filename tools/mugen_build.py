#!/usr/bin/env python3
"""
MUGEN 人物主清单合成 - P3

用法:
    python tools/mugen_build.py <unpack.json>

读取 unpack.json + anims.json + clsn.json + sprites_index.json + sff_report.json
（P4 的 commands.json / cns.json / sounds 就位后自动并入），合成独立 MUGEN
schema 的 {角色}.json 主清单。

产物:
    {输出目录}/{角色名}.json

纯标准库。
"""
import json
import os
import sys


def _load(out_dir: str, name: str):
    path = os.path.join(out_dir, name)
    if not os.path.isfile(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def _parse_localcoord(raw: str):
    parts = [int(x) for x in raw.replace(" ", "").split(",") if x]
    return parts[:2] if len(parts) >= 2 else [320, 240]


def build(out_dir: str, manifest: dict) -> dict:
    name = manifest["character_id"]
    info = manifest["info"]

    anims = _load(out_dir, "anims.json") or {}
    clsn = _load(out_dir, "clsn.json") or {}
    sprites = _load(out_dir, "sprites_index.json") or []
    sff_report = _load(out_dir, "sff_report.json") or {}
    commands = _load(out_dir, "commands.json")
    cns = _load(out_dir, "cns.json")
    skills = _load(out_dir, "skills.json")

    # anim 引用检查：缺失精灵（AIR-SFF 数据不匹配）
    have = {(s["group"], s["image"]) for s in sprites if s.get("file")}
    need = set()
    for act in anims.values():
        for fr in act["frames"]:
            need.add(tuple(fr["sprite"]))
    missing_sprites = sorted(need - have)

    main = {
        "character_id": name,
        "displayname": manifest.get("displayname", name),
        "source_def": manifest.get("def_path", ""),
        "engine": info.get("engine", "unknown"),
        "mugenversion": info.get("mugenversion", ""),
        "author": info.get("author", ""),
        "versiondate": info.get("versiondate", ""),
        "localcoord": _parse_localcoord(info.get("localcoord", "320,240")),
        "palette": manifest.get("default_palette", ""),
        "files": {
            "sprites_index": "sprites_index.json",
            "anims": "anims.json",
            "clsn": "clsn.json",
            "sounds": "sounds/",
        },
        "statistics": {
            "sprites": len(sprites),
            "sprites_decoded": sum(1 for s in sprites if s.get("file")),
            "anims": len(anims),
            "anim_frames": sum(len(a["frames"]) for a in anims.values()),
            "actions_with_clsn1": sum(
                1 for a in anims.values() if any("clsn1" in fr for fr in a["frames"])),
            "sff": sff_report,
        },
        "warnings": [],
    }

    # 引用缺失
    if missing_sprites:
        main["warnings"].append({
            "type": "missing_sprites",
            "detail": f"AIR 引用了 {len(missing_sprites)} 个 SFF 中不存在的精灵",
            "items": missing_sprites[:50],
        })

    # P4 产物自动并入
    if commands is not None:
        main["files"]["commands"] = "commands.json"
        main["statistics"]["commands"] = len(commands)
    if cns is not None:
        main["files"]["cns"] = "cns.json"
        main["statistics"]["statedefs"] = len(cns.get("statedefs", []))
    if skills is not None:
        main["files"]["skills"] = "skills.json"
        main["statistics"]["skills"] = skills.get("statistics", {}).get("bound_skills", 0)
    sounds_dir = os.path.join(out_dir, "sounds")
    if os.path.isdir(sounds_dir):
        n_snd = len([f for f in os.listdir(sounds_dir) if f.lower().endswith(".wav")])
        if n_snd:
            main["statistics"]["sounds"] = n_snd

    out_path = os.path.join(out_dir, f"{name}.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(main, f, ensure_ascii=False, indent=2)
    return main, out_path


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN 人物主清单合成")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = manifest["output_dir"]
    main_json, out_path = build(out_dir, manifest)

    print(f"[build] {main_json['character_id']} "
          f"({main_json['engine']}, localcoord={main_json['localcoord']})")
    print(f"[build] 精灵 {main_json['statistics']['sprites']} / "
          f"动画 {main_json['statistics']['anims']} / "
          f"帧 {main_json['statistics']['anim_frames']} / "
          f"Clsn1动作 {main_json['statistics']['actions_with_clsn1']}")
    for w in main_json["warnings"]:
        print(f"[build] 警告: {w['detail']}")
    print(f"[build] -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
