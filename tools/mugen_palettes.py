#!/usr/bin/env python3
"""
MUGEN 调色板/服装配色解包 - 提取全部服装颜色信息

用法:
    python tools/mugen_palettes.py <unpack.json>

输出:
    {输出目录}/palettes.json            # 全部调色板完整 256 色表
    {输出目录}/sprite_palette_map.json  # 每精灵像素索引 → 各调色板颜色

palettes.json 结构:
    {
      "character_id": "Mai Shiranui",
      "palettes": {
        "sff_embedded_9000_0": {"index": [R,G,B], ...256色},
        "sff_embedded_9000_1": {...},
        "pal1_Mai-KOFM1.act": {...},
        ... 共 6 套 .act
      }
    }

sprite_palette_map.json 结构:
    {
      "sprites": {
        "0,5": {
          "size": [93, 116],
          "pixel_indices": {"249": 321, "245": 306, ...},  # 索引 → 像素数
          "colors_by_palette": {
            "sff_embedded_9000_0": {"249": [R,G,B], ...},
            "pal1_Mai-KOFM1.act": {...}
          }
        }
      }
    }

纯标准库。
"""
import json
import os
import re
import struct
import sys

from mugen_act import load_act


def _sff_palettes(sff_path: str) -> dict:
    """提取 SFF 内嵌调色板（flag=0 精灵的 PCX 末尾 768B）。"""
    with open(sff_path, "rb") as f:
        blob = f.read()
    if len(blob) < 36 or blob[:12] != b"ElecbyteSpr\x00":
        return {}
    verhi = blob[15]
    pals = {}
    if verhi == 1:
        first = struct.unpack("<I", blob[24:28])[0]
        pos = first
        for i in range(2000):
            if pos + 32 > len(blob):
                break
            hdr = blob[pos:pos + 32]
            no, ln, ax, ay, g, im, li, pf = struct.unpack("<IIhhHHHB", hdr[:19])
            if pf == 0 and ln > 769:
                data = blob[pos + 32:pos + 32 + ln]
                if len(data) > 769 and data[-769] == 0x0C:
                    pals[f"sff_embedded_{g}_{im}"] = _pal_to_dict(data[-768:])
            pos = no if (no > pos and no < len(blob)) else pos + 32 + ln
    return pals


def _pal_to_dict(pal_bytes: bytes) -> dict:
    """768B RGB → {索引: [R,G,B]}。"""
    return {str(i): [pal_bytes[i*3], pal_bytes[i*3+1], pal_bytes[i*3+2]]
            for i in range(min(256, len(pal_bytes) // 3))}


def _sprite_pixel_indices(sff_path: str, target: tuple = None) -> dict:
    """手写 PCX 解码，收集每精灵像素索引分布。"""
    with open(sff_path, "rb") as f:
        blob = f.read()
    if len(blob) < 36 or blob[:12] != b"ElecbyteSpr\x00":
        return {}
    verhi = blob[15]
    if verhi != 1:
        return {}
    from collections import Counter
    first = struct.unpack("<I", blob[24:28])[0]
    result = {}
    pos = first
    for i in range(3000):
        if pos + 32 > len(blob):
            break
        hdr = blob[pos:pos + 32]
        no, ln, ax, ay, g, im, li, pf = struct.unpack("<IIhhHHHB", hdr[:19])
        if ln > 0 and (target is None or (g, im) == target):
            data = blob[pos + 32:pos + 32 + ln]
            if len(data) >= 128:
                h = data[:128]
                if h[3] == 8 and h[65] == 1:
                    bpl = struct.unpack("<H", h[66:68])[0]
                    x0 = struct.unpack("<H", h[4:6])[0]
                    x1 = struct.unpack("<H", h[8:10])[0]
                    y0 = struct.unpack("<H", h[6:8])[0]
                    y1 = struct.unpack("<H", h[10:12])[0]
                    w, hgt = x1 - x0 + 1, y1 - y0 + 1
                    body = data[:-768] if len(data) > 769 and data[-769] == 0x0C else data
                    stream = body[128:]
                    px = []
                    p = 0
                    for _row in range(hgt):
                        rowbuf = []
                        while len(rowbuf) < bpl and p < len(stream):
                            b = stream[p]; p += 1
                            if b & 0xC0 == 0xC0:
                                run = b & 0x3F
                                v = stream[p] if p < len(stream) else 0
                                p += 1
                                rowbuf.extend([v] * run)
                            else:
                                rowbuf.append(b)
                        px.extend(rowbuf[:w])
                    cnt = Counter(px)
                    result[f"{g},{im}"] = {
                        "size": [w, hgt],
                        "pixel_indices": {str(k): v for k, v in
                                          sorted(cnt.items(), key=lambda kv: -kv[1])},
                    }
        pos = no if (no > pos and no < len(blob)) else pos + 32 + ln
    return result


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN 调色板/服装配色解包")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = manifest["output_dir"]
    char_dir = os.path.dirname(manifest["def_path"])
    sff_path = manifest["files"].get("sprite", {}).get("path") or \
               manifest["files"].get("sff", {}).get("path")

    # 1. 全部调色板
    pals = _sff_palettes(sff_path)
    pal_dir = os.path.join(char_dir, "paletas") if os.path.isdir(
        os.path.join(char_dir, "paletas")) else os.path.join(char_dir, "Paletas")
    pal_dir = os.path.join(char_dir, "Paletas") if os.path.isdir(
        os.path.join(char_dir, "Paletas")) else pal_dir
    if os.path.isdir(pal_dir):
        for fn in sorted(os.listdir(pal_dir)):
            if fn.lower().endswith(".act"):
                key = "pal%s_%s" % (re.sub(r"\D", "", fn), fn)
                try:
                    pals[key] = _pal_to_dict(load_act(os.path.join(pal_dir, fn)))
                except ValueError as e:
                    print(f"[pal] 跳过 {fn}: {e}")

    palettes_out = {
        "character_id": manifest["character_id"],
        "palettes": pals,
    }
    with open(os.path.join(out_dir, "palettes.json"), "w", encoding="utf-8") as f:
        json.dump(palettes_out, f, ensure_ascii=False, indent=1)

    # 2. 精灵像素索引 → 各调色板颜色映射
    sprites_px = _sprite_pixel_indices(sff_path)
    map_out = {"character_id": manifest["character_id"], "sprites": {}}
    for key, info in sprites_px.items():
        entry = {"size": info["size"], "pixel_indices": info["pixel_indices"],
                 "colors_by_palette": {}}
        for pname, pal in pals.items():
            entry["colors_by_palette"][pname] = {
                idx: pal.get(idx, [0, 0, 0]) for idx in info["pixel_indices"]}
        map_out["sprites"][key] = entry
    with open(os.path.join(out_dir, "sprite_palette_map.json"), "w",
              encoding="utf-8") as f:
        json.dump(map_out, f, ensure_ascii=False, indent=1)

    # 3. 报告：站姿 0,5 的索引 × 各调色板对照
    print(f"[pal] 调色板: {len(pals)} 套")
    for pname in pals:
        print(f"  {pname}")
    print(f"[pal] 精灵索引映射: {len(map_out['sprites'])} 个精灵")
    stand = map_out.get("sprites", {}).get("0,5")
    if stand:
        print("\n=== 站姿 0,5 像素索引 × 各调色板颜色 ===")
        top_idx = list(stand["pixel_indices"].items())[:8]
        header = "索引(px) | " + " | ".join(
            p.replace("sff_embedded_", "sff_").replace(".act", "")[:12]
            for p in pals)
        print(header)
        for idx, count in top_idx:
            row = f"{idx}({count}) | "
            row += " | ".join(
                "(%d,%d,%d)" % tuple(stand["colors_by_palette"][p][idx])
                for p in pals)
            print(row)
    print(f"\n[pal] -> {os.path.join(out_dir, 'palettes.json')}")
    print(f"[pal] -> {os.path.join(out_dir, 'sprite_palette_map.json')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
