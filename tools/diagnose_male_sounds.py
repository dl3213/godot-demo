#!/usr/bin/env python3
"""男鬼未命中 sound 的 audio.xml 模糊匹配诊断"""
import json
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

AUDIO_XML = r"C:/Workspace/game/86幻境/86幻境客户端/audio.xml"
BASE = r"C:/Workspace/4dev/godot/godot-demo/main/player"

raw = open(AUDIO_XML, encoding="utf-8").read()
entries = [(f.replace("\\", "/"), i) for f, i in re.findall(
    r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw)]
# 文件名（小写，去扩展名、去下划线）→ ID
norm_map = {}
for f, i in entries:
    base = f.split("/")[-1].lower().replace(".ogg", "").replace("_", "")
    norm_map.setdefault(base, []).append((i, f))

sk = json.load(open(BASE + "/GhostKnight_male/GhostKnight_male_skills.json", encoding="utf-8"))
miss_list = []
for k, v in sk.items():
    s = v.get("sound")
    if not s:
        continue
    if not any(s.lower() == f.split("/")[-1].lower() for f, _ in entries):
        miss_list.append((k.split("/")[-1], s))

print(f"未命中 {len(miss_list)} 个，模糊匹配：")
for skill, snd in miss_list[:20]:
    n = snd.lower().replace(".ogg", "").replace("_", "")
    hits = norm_map.get(n, [])
    if hits:
        print(f"  {skill}: {snd} -> 相似 {hits[:3]}")
    else:
        print(f"  {skill}: {snd} -> audio.xml 无相似（可能音效不在 audio.xml）")
