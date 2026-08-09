#!/usr/bin/env python3
"""
MUGEN 精灵 Atlas 打包 - P5

用法:
    python tools/mugen_atlas.py <unpack.json>

把 mugen_sff.py 导出的 sprites/*.png 打包成多片 Atlas + Manifest（manifest 对齐
DNF effect v3 概念：atlas_files + frames 帧级索引，含 axis 锚点）。Godot 端
可用纹理图集替代上千张单 PNG，显著降低加载开销。

打包规则:
    MAX_ATLAS = 4096（与 DNF pack_atlas.gd 一致），超载自动分片
    shelf 装箱 + 1px padding，大图优先

产物:
    {输出目录}/atlas/{名}_atlas_{N}.png
    {输出目录}/atlas_manifest.json

依赖: Pillow。
"""
import json
import os
import sys

MAX_ATLAS = 4096
PAD = 1


def pack_multi(sizes, max_size):
    """增量 shelf 装箱 → [[(x,y,w,h)], ...] 多片。sizes 按大→小排序。"""
    slices = []
    cur_shelves = []  # [(y, h, x, avail_w)]
    cur = []
    for w, h in sizes:
        if w > max_size or h > max_size:
            continue  # 单张超限，跳过
        placed = None
        for i, (sy, sh, sx, avail) in enumerate(cur_shelves):
            if h <= sh and w <= avail:
                placed = (sx, sy, w, h)
                cur_shelves[i] = (sy, sh, sx + w + PAD, avail - w - PAD)
                break
        if placed is None:
            y = cur_shelves[-1][0] + cur_shelves[-1][1] + PAD if cur_shelves else 0
            if y + h <= max_size:
                placed = (0, y, w, h)
                cur_shelves.append((y, h, w + PAD, max_size - w - PAD))
            else:
                slices.append(cur)
                cur_shelves = [(0, h, w + PAD, max_size - w - PAD)]
                cur = []
                placed = (0, 0, w, h)
        cur.append(placed)
    if cur:
        slices.append(cur)
    return slices


def main() -> int:
    import argparse

    from PIL import Image

    ap = argparse.ArgumentParser(description="MUGEN 精灵 Atlas 打包")
    ap.add_argument("input", help="unpack.json")
    ap.add_argument("--max-atlas", type=int, default=MAX_ATLAS,
                    help=f"atlas 最大边长（默认 {MAX_ATLAS}）")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = manifest["output_dir"]

    with open(os.path.join(out_dir, "sprites_index.json"),
              encoding="utf-8") as f:
        sprites = json.load(f)

    # 只打包人物精灵（char，file="sprites/xxx.png"）；fx/system 分开或按需
    items = [s for s in sprites if s["file"] and s.get("category", "char") == "char"]
    if not items:
        print("[atlas] 无人物精灵可打包（仅打包 char 分类）")
        return 1

    atlas_dir = os.path.join(out_dir, "atlas")
    os.makedirs(atlas_dir, exist_ok=True)

    # 预加载图像与尺寸（file 为分类相对路径）
    sizes = []
    imgs = {}
    skipped = 0
    for s in items:
        try:
            with Image.open(os.path.join(out_dir, s["file"])) as im:
                sizes.append(im.size)
                imgs[s["file"]] = im.convert("RGBA")
        except OSError:
            skipped += 1

    valid = [(s, sz) for s, sz in zip(items, sizes)
             if sz[0] <= args.max_atlas and sz[1] <= args.max_atlas]
    if skipped:
        print(f"[atlas] 跳过 {skipped} 个无法打开的精灵")

    order = sorted(range(len(valid)), key=lambda i: -valid[i][1][0] * valid[i][1][1])
    slices = pack_multi([valid[i][1] for i in order], args.max_atlas)

    base = manifest["character_id"].replace(" ", "_")
    atlas_files = []
    all_frames = []
    consumed = 0  # 已消费的 order 索引（多片时防止 zip 从 order[0] 重新配对）
    for si, placements in enumerate(slices):
        W = args.max_atlas
        H = max((p[1] + p[3] for p in placements), default=0)
        canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        slice_order = order[consumed:consumed + len(placements)]
        consumed += len(placements)
        for pos, oi in zip(placements, slice_order):
            s, _ = valid[oi]
            img = imgs[s["file"]]
            x, y, w, h = pos
            canvas.paste(img, (x, y))
            all_frames.append({
                "atlas": si, "x": x, "y": y, "w": w, "h": h,
                "ax": s["axis_x"], "ay": s["axis_y"],
                "group": s["group"], "image": s["image"],
            })
        name = f"{base}_atlas_{si}.png"
        canvas.crop((0, 0, W, H)).save(os.path.join(atlas_dir, name))
        atlas_files.append(name)

    out_manifest = {
        "atlas_files": atlas_files,
        "max_atlas": args.max_atlas,
        "frame_count": len(all_frames),
        "frames": all_frames,
    }
    with open(os.path.join(out_dir, "atlas_manifest.json"), "w",
              encoding="utf-8") as f:
        json.dump(out_manifest, f, ensure_ascii=False, indent=1)

    print(f"[atlas] {len(all_frames)} 帧 -> {len(atlas_files)} 张 atlas")
    for i, n in enumerate(atlas_files):
        print(f"[atlas]   {i}: {n}")
    print(f"[atlas] -> {os.path.join(out_dir, 'atlas_manifest.json')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
