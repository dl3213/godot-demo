#!/usr/bin/env python3
"""快速扫描 ImagePacks2 所有 NPK 的 IMG 文件名（只读目录头，不解码内容）。
用法: python scan_npk_names.py <ImagePacks2目录> [关键词...]"""
import os
import sys

KEY_HEADER = 'puchikon@neople dungeon and fighter '

def generate_key():
    key = bytearray(256)
    hb = KEY_HEADER.encode('utf-8')
    key[:len(hb)] = hb
    dnf = b'DNF'
    for i in range(len(hb), 255):
        key[i] = dnf[i % 3]
    key[255] = 0
    return bytes(key)

def read_path(buf, key):
    data = bytes(b ^ key[i] for i, b in enumerate(buf))
    end = data.find(b'\x00')
    return data[:end].decode('utf-8', 'replace')

def scan(npk_dir, keywords):
    key = generate_key()
    hits = []
    npks = [f for f in os.listdir(npk_dir) if f.lower().endswith('.npk')]
    for name in npks:
        path = os.path.join(npk_dir, name)
        try:
            with open(path, 'rb') as f:
                head = f.read(20)
                if len(head) < 20 or head[:16] != b'NeoplePack_Bill\x00':
                    continue
                count = int.from_bytes(head[16:20], 'little')
                if count <= 0 or count > 5000:
                    continue
                for i in range(count):
                    f.seek(20 + i * 264)
                    entry = f.read(264)
                    if len(entry) < 264:
                        break
                    p = read_path(entry[8:264], key)
                    lp = p.lower()
                    if any(kw in lp for kw in keywords):
                        hits.append((name, p))
        except OSError:
            continue
    return hits

if __name__ == '__main__':
    npk_dir = sys.argv[1]
    keywords = [k.lower() for k in sys.argv[2:]]
    result = scan(npk_dir, keywords)
    print(f"命中 {len(result)} 个:")
    for n, p in result:
        print(f"  {n}  ->  {p}")
