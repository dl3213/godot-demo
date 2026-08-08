#!/usr/bin/env python3
"""
MUGEN .snd 音效解包 - P4

用法:
    python tools/mugen_snd.py <unpack.json>

SND v1.01 格式（Oracle 评审 + 实测确认）:
    头 24 字节: 签名 "ElecbyteSnd\\0"(12) + 版本(4: 00 01 00 01)
              + 数量(u32@16) + 首子文件偏移(u32@20)
    ⚠️ 无 subfile header size 字段（区别于 SFF）！
    子头 16 字节: next_offset(u32) + length(u32) + group(u32) + sample(u32)
    数据在子头 + 16，length = RIFF size + 8（实测）
    写前校验 "RIFF" 魔数；末项 next 指针可能为垃圾值

产物:
    {输出目录}/sounds/{group:04d}_{sample:04d}.wav
    {输出目录}/sounds_index.json

纯标准库。
"""
import json
import os
import struct
import sys

SND_SIGNATURE = b"ElecbyteSnd\x00"


def parse_snd(path: str):
    """解析 .snd → [(group, sample, data)] 列表 + 统计。"""
    with open(path, "rb") as f:
        head = f.read(24)
    if len(head) < 24 or head[:12] != SND_SIGNATURE:
        raise ValueError(f"非 SND 文件: {path}")
    count, first = struct.unpack("<II", head[16:24])
    file_size = os.path.getsize(path)

    sounds = []
    with open(path, "rb") as f:
        pos = first
        seen = set()
        for i in range(count):
            if pos <= 0 or pos + 16 > file_size or pos in seen:
                break
            seen.add(pos)
            f.seek(pos)
            hdr = f.read(16)
            if len(hdr) < 16:
                break
            next_off, length, group, sample = struct.unpack("<IIII", hdr)
            data = b""
            if length > 0:
                f.seek(pos + 16)
                data = f.read(length)
            sounds.append((group, sample, data))
            if next_off > pos and next_off + 16 <= file_size:
                pos = next_off
            else:
                pos = pos + 16 + length
    return sounds, count


def extract_snd(out_dir: str, snd_path: str) -> dict:
    """解包全部音效 → wav + sounds_index.json。"""
    sounds, declared = parse_snd(snd_path)
    snd_dir = os.path.join(out_dir, "sounds")
    os.makedirs(snd_dir, exist_ok=True)

    index = []
    stats = {"declared": declared, "parsed": len(sounds), "written": 0,
             "skipped_not_riff": 0}
    for group, sample, data in sounds:
        rel = f"{group:04d}_{sample:04d}.wav"
        entry = {"group": group, "sample": sample, "file": None}
        if data:
            if data[:4] == b"RIFF":
                with open(os.path.join(snd_dir, rel), "wb") as f:
                    f.write(data)
                entry["file"] = rel
                stats["written"] += 1
            else:
                stats["skipped_not_riff"] += 1
        index.append(entry)

    with open(os.path.join(out_dir, "sounds_index.json"), "w",
              encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
    return stats


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN .snd 音效解包")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    snd_path = manifest["files"].get("sound", {}).get("path") or \
               manifest["files"].get("snd", {}).get("path")
    out_dir = manifest["output_dir"]
    if not snd_path or not os.path.isfile(snd_path):
        print(f"[snd] 错误: 找不到 SND: {snd_path}")
        return 1

    stats = extract_snd(out_dir, snd_path)
    print(f"[snd] 声明 {stats['declared']} / 解析 {stats['parsed']} / "
          f"写出 {stats['written']} wav"
          + (f" / 跳过非RIFF {stats['skipped_not_riff']}"
             if stats["skipped_not_riff"] else ""))
    print(f"[snd] -> {os.path.join(out_dir, 'sounds_index.json')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
