#!/usr/bin/env python3
"""audio.xml 权威音效 ID 注入：给三角色 _skills.json 的 sound 字段补充 sound_id。

audio.xml 的 <EFFECT FILE="..." ID="..."/> 是完整音效数据库（29159 条）。
sound 字段（文件名）若在 audio.xml 找到同名 FILE → 注入权威 ID（sound_id）。
未命中的保持 sound_id 为空（文件来自 npk 解包但 audio.xml 未收录）。
"""
import json
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

AUDIO_XML = r"C:/Workspace/game/86幻境/86幻境客户端/audio.xml"
BASE = r"C:/Workspace/4dev/godot/godot-demo/main/player"

raw = open(AUDIO_XML, encoding="utf-8").read()
# 文件名（小写）→ ID
file_to_id = {}
for f, i in re.findall(r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw):
    file_to_id[f.replace("\\", "/").split("/")[-1].lower()] = i

for c in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
    path = BASE + "/" + c + "/" + c + "_skills.json"
    sk = json.load(open(path, encoding="utf-8"))
    total = hit = 0
    for v in sk.values():
        s = v.get("sound")
        if not s:
            continue
        total += 1
        sid = file_to_id.get(s.lower())
        if sid:
            v["sound_id"] = sid
            hit += 1
    with open(path, "w", encoding="utf-8") as f:
        json.dump(sk, f, ensure_ascii=False, indent=1)
    print(f"{c}: sound {total} 个 -> 注入权威 sound_id {hit} 个")
