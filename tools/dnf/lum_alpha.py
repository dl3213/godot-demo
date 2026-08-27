#!/usr/bin/env python3
"""LINEARDODGE 光效素材重烘焙: alpha = max(r,g,b), 黑底变透明, 光斑保留。
用法: python lum_alpha.py <png路径> [更多png...]"""
import sys

try:
    import numpy as np
    from PIL import Image

    def process(path: str) -> None:
        im = Image.open(path).convert("RGBA")
        arr = np.array(im, dtype=np.uint8)
        rgb = arr[:, :, :3].astype(np.int32)
        # alpha = max(R,G,B)，rgb 保持原值（亮度衰减由 alpha 承担）
        alpha = np.max(rgb, axis=2).astype(np.uint8)
        out = np.empty_like(arr)
        out[:, :, :3] = rgb.astype(np.uint8)
        out[:, :, 3] = alpha
        Image.fromarray(out, "RGBA").save(path)
        print(f"  numpy 处理: {path}")

except ImportError:
    from PIL import Image

    def process(path: str) -> None:
        im = Image.open(path).convert("RGBA")
        px = im.load()
        w, h = im.size
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                px[x, y] = (r, g, b, max(r, g, b))
        im.save(path)
        print(f"  逐像素处理: {path}")

if __name__ == "__main__":
    files = sys.argv[1:]
    for f in files:
        process(f)
    print(f"完成: {len(files)} 个文件")
