#!/usr/bin/env python3
"""迭代清理 SeriasRoom/assets 未引用素材：move 到 .tmp/asset_cleanup_staging/
用法: python cleanup_assets.py   (跑两轮: 第一轮 tres/png/img/mp3, 第二轮浮现的孤儿 png)"""
import os
import re
import shutil

PROJ = r'C:\Workspace\4dev\godot\godot-demo'
ASSETS = os.path.join(PROJ, 'main', 'scene', 'SeriasRoom', 'assets')
STAGING = os.path.join(PROJ, '.tmp', 'asset_cleanup_staging')

PAT = re.compile(r'SeriasRoom/assets/[^"\r\n]+')

def collect_refs():
    refs = set()
    for root, dirs, files in os.walk(PROJ):
        if '.godot' in root or 'addons' in root:
            continue
        if root.replace('\\', '/').endswith('SeriasRoom/assets'):
            pass  # assets 内文件作为引用源保留扫描
        for fn in files:
            if not fn.lower().endswith(('.gd', '.tscn', '.tres', '.json')):
                continue
            p = os.path.join(root, fn)
            try:
                txt = open(p, 'r', encoding='utf-8', errors='replace').read()
            except OSError:
                continue
            for m in PAT.finditer(txt):
                refs.add(m.group(0))
    return refs

def unreferenced(refs):
    out = []
    for root, dirs, files in os.walk(ASSETS):
        for fn in files:
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, ASSETS).replace('\\', '/')
            if f'SeriasRoom/assets/{rel}' in refs:
                continue
            if rel.endswith('.import'):
                if f'SeriasRoom/assets/{rel[:-7]}' in refs:
                    continue
            out.append(rel)
    return out

rounds = 0
total = 0
while True:
    rounds += 1
    refs = collect_refs()
    ur = unreferenced(refs)
    if not ur:
        break
    print(f'-- 第{rounds}轮: 移出 {len(ur)} 项, 当前残留引用来自废弃 tres 的孤儿 png 将逐轮浮现 --')
    for rel in ur:
        src = os.path.join(ASSETS, rel)
        dst = os.path.join(STAGING, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.move(src, dst)
        total += 1
    if rounds >= 4:
        break
print(f'完成: 共移出 {total} 项到 .tmp/asset_cleanup_staging/')
