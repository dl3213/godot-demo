#!/usr/bin/env python3
"""audio.xml 技能音效 TAG 搜索：EFFECT ID → FILE 映射表"""
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

raw = open(r"C:/Workspace/game/86幻境/86幻境客户端/audio.xml", encoding="utf-8").read()
print("EFFECT 总数:", len(re.findall(r"<EFFECT ", raw)))

# 全部 EFFECT 条目（ID → FILE；属性顺序 FILE 在前 ID 在后）
entries = re.findall(r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw)
print("解析条目:", len(entries))
# 转成 ID → FILE
entries = [(i, f) for f, i in entries]

for kw in ["kill_point", "siryun", "headshot", "upper_slash", "aerialknee", "liftslash", "multihead", "backstep", "grenade"]:
    hits = [(i, f) for i, f in entries if kw.lower() in i.lower()]
    print(f"=== {kw} : {len(hits)} 条")
    for i, f in hits[:8]:
        print(f"    ID={i} FILE={f}")
