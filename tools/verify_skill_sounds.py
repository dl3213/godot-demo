#!/usr/bin/env python3
"""交叉验证：_skills.json 的 sound 字段 vs audio.xml EFFECT 表（权威 ID 映射）。

audio.xml 的 <EFFECT FILE="..." ID="..."/> 是完整音效数据库（29159 条）。
skill sound 字段的文件名若能在此找到同名 FILE → 获得权威 ID。
"""
import json
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

AUDIO_XML = r"C:/Workspace/game/86幻境/86幻境客户端/audio.xml"
BASE = r"C:/Workspace/4dev/godot/godot-demo/main/player"

raw = open(AUDIO_XML, encoding="utf-8").read()
# FILE 名（去路径、小写）→ ID
file_to_id = {}
for f, i in re.findall(r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw):
    file_to_id[f.replace("\\", "/").split("/")[-1].lower()] = i

for c in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
    sk = json.load(open(BASE + "/" + c + "/" + c + "_skills.json", encoding="utf-8"))
    total = matched = 0
    missing = []
    for k, v in sk.items():
        s = v.get("sound")
        if not s:
            continue
        total += 1
        sid = file_to_id.get(s.lower())
        if sid:
            matched += 1
        else:
            missing.append((k.split("/")[-1], s))
    print(f"=== {c}: sound {total} 个 | audio.xml 权威命中 {matched} | 未命中 {len(missing)}")
    for m in missing[:10]:
        print("   MISS:", m)
