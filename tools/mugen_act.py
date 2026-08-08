#!/usr/bin/env python3
"""MUGEN .act 调色板读取 - P1

.act 格式（两种）:
    768 字节  = 256 × RGB 三元组（MUGEN 2001 常用）
    1024 字节 = 256 × 4 字节（R,G,B,A），MUGEN 1.0+ 常用

输出: 768 字节 RGB bytes（PCX 调色板可直接使用）。
纯标准库。
"""
import os


def load_act(path: str) -> bytes:
    """读取 .act → 768B RGB 调色板。"""
    with open(path, "rb") as f:
        data = f.read()
    n = len(data)
    if n == 768:
        return data
    if n == 1024:
        out = bytearray(768)
        for i in range(256):
            out[i * 3] = data[i * 4]
            out[i * 3 + 1] = data[i * 4 + 1]
            out[i * 3 + 2] = data[i * 4 + 2]
        return bytes(out)
    raise ValueError(f"未知 .act 大小 {n} 字节（应为 768 或 1024）: {path}")


def load_gif_palette(path: str) -> bytes:
    """从 GIF 文件提取 256 色调色板 → 768B RGB。

    MUGEN 角色预览 GIF（images/*.gif）常携带作者认可的正确角色调色板
    （实测 Mai 的 a.gif 调色板 = 真红89/肤69/白30，渲染站姿为红色和服；
    而 SFF 内嵌 9000,0 为暗棕蓝、.act 为黑底，均与精灵不匹配）。
    """
    from PIL import Image

    with Image.open(path) as img:
        img.load()
        pal = img.getpalette()
    if pal is None:
        raise ValueError(f"GIF 无调色板: {path}")
    return bytes(pal[:768])


def load_palette_any(path: str) -> bytes:
    """自动识别 .act / .gif → 768B RGB 调色板。"""
    ext = os.path.splitext(path)[1].lower()
    if ext == ".gif":
        return load_gif_palette(path)
    return load_act(path)


def main() -> int:
    import sys

    if len(sys.argv) != 2:
        print("用法: python tools/mugen_act.py <palette.act|palette.gif>")
        return 2
    path = os.path.abspath(sys.argv[1])
    pal = load_palette_any(path)
    print(f"[act] {path} -> {len(pal)} 字节 RGB 调色板")
    print(f"[act] 前 12 字节: {pal[:12].hex(' ')}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
