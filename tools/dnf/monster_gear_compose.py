# -*- coding: utf-8 -*-
"""DNF 怪物 equ 部件合成器：body 基础帧 + N 个 equ 部件帧 逐帧 alpha 叠加 → 完整帧目录

DNF 怪物装备机制（PVF 复刻）：
- mob 文件 [equipment] 段列 N 个 .equ 部件（部件 img 在 sprite_monster_*_equipment.NPK）
- 每个部件 img 的帧序与 body img 帧序一一对应（非空槽位才有内容）
- 客户端渲染 = body 帧 + 全部部件同序帧叠加

用法:
    python monster_gear_compose.py --body <body_png目录> --parts <部件目录1,目录2,...> --out <输出目录>

说明:
- 所有 PNG 必须同尺寸画布（怪物帧统一 200x200，img_to_png.js 导出即同画布）
- alpha 有效像素 < 10 的部件帧视为空帧自动跳过（防噪点污染）
- 输出帧序与 body 帧序一致（frame_NN.png）
"""
import argparse
import os
import shutil

from PIL import Image

MIN_ALPHA = 10  # 部件帧有效像素阈值，低于此视为空帧


def count_alpha(im: Image.Image) -> int:
    a = im.getchannel("A")
    return sum(1 for p in a.getdata() if p > 8)


def list_frames(d: str):
    out = {}
    for f in sorted(os.listdir(d)):
        if f.lower().endswith(".png"):
            try:
                out[int(f.split(".")[0].split("_")[-1])] = os.path.join(d, f)
            except ValueError:
                continue
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description="body + equ 部件逐帧合成")
    ap.add_argument("--body", required=True, help="body 基础帧目录")
    ap.add_argument("--parts", required=True, help="部件目录列表，逗号分隔（按叠加顺序）")
    ap.add_argument("--out", required=True, help="输出目录")
    args = ap.parse_args()

    body_frames = list_frames(args.body)
    part_frames = [list_frames(p) for p in args.parts.split(",")]
    part_stats = []
    for pf in part_frames:
        stats = {}
        for idx, path in pf.items():
            stats[idx] = count_alpha(Image.open(path).convert("RGBA"))
        part_stats.append(stats)

    os.makedirs(args.out, exist_ok=True)
    composed = 0
    for idx, bpath in sorted(body_frames.items()):
        canvas = Image.open(bpath).convert("RGBA")
        for pi, pf in enumerate(part_frames):
            n = part_stats[pi].get(idx, 0)
            if n < MIN_ALPHA or idx not in pf:
                continue
            part = Image.open(pf[idx]).convert("RGBA")
            if part.size != canvas.size:
                raise SystemExit("尺寸不一致: part %s 帧 %d %s != body %s" % (
                    args.parts.split(",")[pi], idx, part.size, canvas.size))
            canvas.alpha_composite(part)
        canvas.save(os.path.join(args.out, "frame_%02d.png" % idx))
        composed += 1
    print("composed %d frames -> %s" % (composed, args.out))


if __name__ == "__main__":
    main()
