#!/usr/bin/env python3
"""
MUGEN SFF 精灵解包 - P1: SFF v1 (PCX) + 版本薄分发骨架

用法:
    python tools/mugen_sff.py <unpack.json 或 .sff 路径> [--palette <palette.act>]

SFF v1 子文件头（32 字节，Oracle 评审确认）:
    0-3   next offset (u32)      下一子文件头文件偏移（末项可能为垃圾值）
    4-7   length (u32)           数据长度（0 = 链接精灵）
    8-9   axis X (i16)           精灵锚点（AIR offset 相对此）
    10-11 axis Y (i16)
    12-13 group (u16)
    14-15 image (u16)
    16-17 link_index (u16)       链接精灵指向的被复制精灵索引
    18    palette flag (u8)      0=自带调色板, 1=复用前一精灵
    19-31 comment (13B)
    数据在 subfile_offset + 32；调色板内嵌 PCX 末尾 768B（-769 处 0x0C 标记）

产物:
    {输出目录}/sprites/{group:04d}_{image:04d}.png
    {输出目录}/sprites_index.json   # [{group, image, axis_x, axis_y, w, h, file}]
    {输出目录}/sff_report.json      # 统计报告

依赖: Pillow（PCX 解码）。缺失时降级为仅提取元数据。
"""
import io
import json
import os
import struct
import sys

SFF_SIGNATURE = b"ElecbyteSpr\x00"
PCX_PALETTE_MARKER = 0x0C

# 精灵分类（MUGEN 组号语义）:
#   group 9000     = 系统特效（打击火花等，来自 common1.sff 惯例）
#   group >= 6000  = 角色特效（helper/飞行道具/技能光效）
#   其余           = 人物本体
SYSTEM_FX_GROUP = 9000
FX_GROUP_THRESHOLD = 6000
CATEGORY_DIRS = {"char": "sprites", "fx": "fx", "system": "system"}


def category_for(group: int) -> str:
    if group == SYSTEM_FX_GROUP:
        return "system"
    if group >= FX_GROUP_THRESHOLD:
        return "fx"
    return "char"


def read_sff(path: str):
    """薄分发：读头 → SFFV1Reader / SFFV2Reader。"""
    with open(path, "rb") as f:
        head = f.read(16)
    if len(head) < 16 or head[:12] != SFF_SIGNATURE:
        raise ValueError(f"非 SFF 文件: {path}")
    verhi = head[15]
    if verhi == 1:
        return SFFV1Reader(path)
    if verhi == 2:
        return SFFV2Reader(path)
    raise ValueError(f"未知 SFF 版本 (verhi={verhi}): {path}")


# ---------------------------------------------------------------------------
# SFF v2 解码（P5: RLE8/LZ5/PNG + 内嵌 RGBA 调色板）
# ---------------------------------------------------------------------------

def decode_rle8(data: bytes) -> bytes:
    """RLE8 解压：前 4B = 解压后大小；bit6 清除=字面量，设置=run+颜色。"""
    size = struct.unpack("<I", data[:4])[0]
    out = bytearray()
    pos = 4
    while len(out) < size and pos < len(data):
        b = data[pos]
        pos += 1
        if b & 0x40:
            run = b & 0x3F
            if run == 0:
                run = 256
            color = data[pos]
            pos += 1
            out.extend([color] * run)
        else:
            out.append(b)
    return bytes(out[:size])


def decode_lz5(data: bytes) -> bytes:
    """LZ5 解压（MUGEN 专属 LZ77 变体）。

    控制字节 8 位 LSB-first：bit=0 字面量，bit=1 回引用；每 8 token 换新。
    字面量: d&0xE0 != 0 → 短运行(长 d>>5, 色 d&0x1F)；否则长零运行(下一字节+8)。
    回引用: d&0x3F != 0 → 短引用(距离低6位 + 控制字节高2位跨token累积)；
            d&0x3F == 0 → 长引用(距离/长度由后续字节拼出)。
    """
    size = struct.unpack("<I", data[:4])[0]
    out = bytearray()
    pos = 4
    control = 0
    control_bits = 0
    dist_high = 0

    def _read():
        nonlocal pos
        v = data[pos]
        pos += 1
        return v

    while len(out) < size and pos < len(data):
        if control_bits == 0:
            control = _read()
            control_bits = 8
        is_literal = (control & 1) == 0
        control >>= 1
        control_bits -= 1

        if is_literal:
            d = _read()
            if d & 0xE0:
                length = d >> 5
                color = d & 0x1F
                out.extend([color] * length)
            else:
                length = _read() + 8
                out.extend([0] * length)
        else:
            d = _read()
            if d & 0x3F:
                # 短引用：距离 = (d & 0x3F) | (跨 token 累积的高 2 位)
                dist_high = (control >> 6) & 0x3  # 该 token 后的控制剩余位
                dist = (d & 0x3F) | (dist_high << 6)
                length = (d >> 6) + 3
            else:
                # 长引用：下一字节距离 + 再下一字节长度
                b1 = _read()
                dist = b1 | (dist_high << 8)
                length = _read() + 1
            if dist > 0 and dist <= len(out):
                src = len(out) - dist
                for _ in range(length):
                    out.append(out[src])
                    src += 1
    return bytes(out[:size])


class SFFV2Reader:
    """SFF v2.0/v2.01 解析器。

    头 512B（计数在 40/48 不在 28/32！）+ 28B 精灵子头 + 16B 调色板子头
    + LData/TData 数据区。调色板 RGBA 四元组（4B/色），索引 0 强制透明。
    实测 Batsu.sff: 格式 1=链接精灵(dlen=0, 从 index 复制)、2=RLE8、4=LZ5。
    """

    FMT_NAMES = {0: "raw", 2: "RLE8", 3: "RLE5", 4: "LZ5",
                 10: "PNG8", 11: "PNG24", 12: "PNG32"}

    def __init__(self, path: str):
        self.path = path
        self.blob = open(path, "rb").read()
        (self.sprite_off, self.sprite_total) = struct.unpack("<II", self.blob[36:44])
        (self.pal_off, self.pal_total) = struct.unpack("<II", self.blob[44:52])
        (self.ldata_off, self.ldata_len) = struct.unpack("<II", self.blob[52:60])
        (self.tdata_off, self.tdata_len) = struct.unpack("<II", self.blob[60:68])
        self.sprites = []
        self.palettes = []
        self._parse_sprites()
        self._parse_palettes()

    def _parse_sprites(self):
        self.group_count = self.sprite_total  # v1 兼容属性
        self.image_count = self.sprite_total
        for i in range(self.sprite_total):
            h = self.blob[self.sprite_off + i * 28: self.sprite_off + i * 28 + 28]
            if len(h) < 28:
                break
            (g, im, w, hgt, ax, ay, index, fmt, cd,
             doff, dlen, pidx, flags) = struct.unpack("<HHHHhhHBBIIHH", h)
            self.sprites.append({
                "group": g, "image": im, "w": w, "h": hgt,
                "axis_x": ax, "axis_y": ay,
                "index": index, "format": fmt, "color_depth": cd,
                "data_offset": doff, "data_length": dlen,
                "palette_index": pidx, "flags": flags,
                "file": None,
            })

    def _parse_palettes(self):
        for i in range(self.pal_total):
            h = self.blob[self.pal_off + i * 16: self.pal_off + i * 16 + 16]
            if len(h) < 16:
                break
            (g, im, ncols, index, doff, dlen) = struct.unpack("<HHHHII", h)
            rgba = self.blob[self.ldata_off + doff: self.ldata_off + doff + dlen]
            self.palettes.append({"group": g, "image": im, "ncols": ncols,
                                  "index": index, "rgba": rgba})

    def _palette_for(self, sf: dict) -> bytes:
        """精灵调色板 RGBA；越界/空时回退第一个 256 色。"""
        pidx = sf["palette_index"]
        if 0 <= pidx < len(self.palettes):
            return self.palettes[pidx]["rgba"]
        for p in self.palettes:
            if p["ncols"] == 256:
                return p["rgba"]
        return b""

    def _decode_sprite(self, sf: dict) -> bytes:
        """解码精灵像素（8-bit 索引流）或 PNG 数据。"""
        if sf["data_length"] > 0:
            data = self.blob[self.ldata_off + sf["data_offset"]:
                             self.ldata_off + sf["data_offset"] + sf["data_length"]]
        else:
            # 链接精灵：从 index 精灵复制（递归解析，已解码缓存）
            li = sf["index"]
            if li < 0 or li >= len(self.sprites):
                return b""
            return self._decode_sprite(self.sprites[li])

        fmt = sf["format"]
        if fmt == 2:
            return decode_rle8(data)
        if fmt == 4:
            return decode_lz5(data)
        if fmt in (10, 11, 12):
            return data  # PNG 直通（Image.open 处理）
        if fmt == 0:
            return data[4:]
        raise ValueError(f"SFF v2 未知压缩格式 {fmt}")

    def extract(self, out_dir: str, act_palette: bytes = None,
                export_palettes: int = 1) -> dict:
        """解码全部精灵 → PNG + sprites_index.json。

        export_palettes: v2 异色套数。P1 用调色板 palette[1,1]（MUGEN P1 默认，
        无则 palette_index 引用），P2..N 用 palette[1,2..N] 各渲染一份到
        sprites_p{k}/，sprites_index 的 palettes 字段记录切换路径。
        """
        try:
            from PIL import Image
        except ImportError:
            Image = None

        # v2 异色调色板集: palette[1,k]（MUGEN 惯例 P1-PN）
        pal_set = {}
        for p in self.palettes:
            if p["group"] == 1 and p["ncols"] == 256:
                pal_set[p["image"]] = p["rgba"]
        if pal_set:
            pal_set[1] = pal_set.get(1)  # P1 明确存在性

        index = []
        stats = {"total": len(self.sprites), "linked": 0, "decoded": 0,
                 "decoded_px": 0, "skipped": 0, "formats": {},
                 "categories": {"char": 0, "fx": 0, "system": 0},
                 "palettes_exported": 0}
        from collections import Counter
        fmt_counter = Counter(s["format"] for s in self.sprites)

        for sf in self.sprites:
            stats["formats"][self.FMT_NAMES.get(sf["format"], sf["format"])] = \
                fmt_counter[sf["format"]]
            if sf["data_length"] == 0:
                stats["linked"] += 1

            cat = category_for(sf["group"])
            stats["categories"][cat] += 1
            subdir = CATEGORY_DIRS[cat]
            cat_dir = os.path.join(out_dir, subdir)
            os.makedirs(cat_dir, exist_ok=True)
            png_name = f"{sf['group']:04d}_{sf['image']:04d}.png"
            rel_path = f"{subdir}/{png_name}"
            w = h = 0
            palettes_map = {}
            try:
                px = self._decode_sprite(sf)
                if px and Image is not None:
                    # P1 调色板: palette[1,1] > palette_index > act
                    pal_p1 = pal_set.get(1) or self._palette_for(sf)
                    if act_palette:
                        pal_p1 = act_palette
                    if sf["format"] in (10, 11, 12):
                        img = Image.open(io.BytesIO(px)).convert("RGBA")
                    else:
                        img = self._render_indexed(px, sf["w"], sf["h"], pal_p1)
                    if img is not None:
                        w, h = img.size
                        with open(os.path.join(cat_dir, png_name), "wb") as f:
                            img.save(f, "PNG")
                        stats["decoded"] += 1
                        stats["decoded_px"] += w * h
                    else:
                        stats["skipped"] += 1
                    # 异色套 P2..N
                    if export_palettes > 1 and sf["format"] not in (10, 11, 12):
                        for k in range(2, export_palettes + 1):
                            pal_k = pal_set.get(k)
                            if not pal_k:
                                continue
                            img_k = self._render_indexed(px, sf["w"], sf["h"],
                                                         pal_k)
                            p_sub = f"sprites_p{k}"
                            p_dir = os.path.join(out_dir, p_sub)
                            os.makedirs(p_dir, exist_ok=True)
                            img_k.save(os.path.join(p_dir, png_name))
                            palettes_map[str(k)] = f"{p_sub}/{png_name}"
                            stats["palettes_exported"] += 1
                else:
                    stats["skipped"] += 1
            except Exception as e:
                stats["skipped"] += 1
                print(f"[sff] 警告: 精灵 {sf['group']},{sf['image']} "
                      f"(fmt={sf['format']}) 解码失败: {e}")

            sf["file"] = rel_path if w else None
            entry = {
                "group": sf["group"], "image": sf["image"],
                "axis_x": sf["axis_x"], "axis_y": sf["axis_y"],
                "w": w, "h": h, "category": cat, "file": sf["file"],
            }
            if palettes_map:
                entry["palettes"] = palettes_map
            index.append(entry)

        with open(os.path.join(out_dir, "sprites_index.json"), "w",
                  encoding="utf-8") as f:
            json.dump(index, f, ensure_ascii=False, indent=1)
        with open(os.path.join(out_dir, "sff_report.json"), "w",
                  encoding="utf-8") as f:
            json.dump(stats, f, ensure_ascii=False, indent=2)
        return stats

    @staticmethod
    def _render_indexed(px: bytes, w: int, h: int, rgba_pal: bytes):
        """索引像素 + RGBA 调色板 → RGBA 图（索引 0 透明）。"""
        from PIL import Image
        expected = w * h
        if len(px) < expected:
            px = px + b"\x00" * (expected - len(px))
        px = px[:expected]
        img = Image.new("P", (w, h))
        img.putdata(list(px))
        rgb = bytearray()
        for i in range(256):
            if i * 4 + 2 < len(rgba_pal):
                rgb += bytes([rgba_pal[i * 4], rgba_pal[i * 4 + 1],
                              rgba_pal[i * 4 + 2]])
            else:
                rgb += bytes([0, 0, 0])
        img.putpalette(list(rgb))
        mask = img.point(lambda v: 0 if v == 0 else 255, "L")
        rgba = img.convert("RGBA")
        r, g, b, a = rgba.split()
        return Image.merge("RGBA", (r, g, b, mask))


class SFFV1Reader:
    """SFF v1.01 解析器。"""

    def __init__(self, path: str):
        self.path = path
        self.file_size = os.path.getsize(path)
        self.group_count = 0
        self.image_count = 0
        self.first_subfile = 0
        self.subheader_size = 0
        self.palette_type = 0
        self.subfiles = []  # list[dict]
        self._parse_header()
        self._parse_subfiles()

    # -- 头部 ------------------------------------------------------------

    def _parse_header(self):
        with open(self.path, "rb") as f:
            head = f.read(36)
        if len(head) < 36:
            raise ValueError(f"SFF 头部不足: {self.path}")
        (
            self.group_count,
            self.image_count,
            self.first_subfile,
            self.subheader_size,
        ) = struct.unpack("<IIII", head[16:32])
        self.palette_type = head[32]
        if self.subheader_size < 32:
            raise ValueError(f"SFF 子文件头大小异常: {self.subheader_size}")

    # -- 子文件遍历 -------------------------------------------------------

    def _parse_subfiles(self):
        subfiles = []
        with open(self.path, "rb") as f:
            pos = self.first_subfile
            for idx in range(self.image_count):
                if pos <= 0 or pos + self.subheader_size > self.file_size:
                    break
                f.seek(pos)
                hdr = f.read(self.subheader_size)
                if len(hdr) < 19:
                    break
                (next_off, length, axis_x, axis_y, group, image,
                 link_index, pal_flag) = struct.unpack("<IIhhHHHB", hdr[:19])
                comment = hdr[19:32]
                data = b""
                if length > 0:
                    f.seek(pos + self.subheader_size)
                    data = f.read(length)
                subfiles.append({
                    "offset": pos,
                    "next_offset": next_off,
                    "length": length,
                    "axis_x": axis_x,
                    "axis_y": axis_y,
                    "group": group,
                    "image": image,
                    "link_index": link_index,
                    "palette_flag": pal_flag,
                    "comment": comment.rstrip(b"\x00 ").decode("latin-1", "replace"),
                    "data": data,
                })
                # 用 next_offset 步进；垃圾值时顺序兜底
                if next_off > pos and next_off + self.subheader_size <= self.file_size:
                    pos = next_off
                else:
                    pos = pos + self.subheader_size + length
        self.subfiles = subfiles

    # -- 调色板 ----------------------------------------------------------

    def _shared_palette(self) -> bytes:
        """SFF 共享调色板（palette type=1 SHARED 模式）。

        MUGEN 语义：共享调色板 = 文件中第一个子文件的内嵌调色板，
        所有 palette_flag=1 的精灵复用。实测 Mai-KOFM.sff 第一个子文件
        (9000,0) 的内嵌调色板即角色正确配色（棕红/肤/米黄），而外部
        .act 可能与精灵索引不匹配（作者打包失误），故默认用内嵌。
        """
        if not self.subfiles:
            return b""
        return self._palette_for(self.subfiles[0])

    def _resolve_data(self, sf: dict, depth: int = 0) -> bytes:
        """解析精灵数据：length==0 时复制 link_index 精灵的数据。"""
        if sf["length"] > 0:
            return sf["data"]
        if depth > 8:
            return b""
        li = sf["link_index"]
        if 0 <= li < len(self.subfiles):
            return self._resolve_data(self.subfiles[li], depth + 1)
        return b""

    def _palette_for(self, sf: dict) -> bytes:
        """精灵内嵌调色板（768B RGB）或 b''。"""
        data = self._resolve_data(sf)
        if len(data) > 769 and data[-769] == PCX_PALETTE_MARKER:
            return data[-768:]
        return b""

    # -- 解码 ------------------------------------------------------------

    def _decode_pcx(self, data: bytes, act_palette: bytes, palette_reverse: bool = False) -> bytes:
        """PCX 数据 → RGBA PNG bytes。索引 0 转透明。

        palette_reverse: MUGEN SFF v1 的 .act 调色板按 **pal[255 - 像素索引]**
        反查（实测 Mai-KOFM4.act 反查 15/15 匹配 FFU 导出色，正查 0/15）。
        """
        try:
            from PIL import Image
        except ImportError:
            raise RuntimeError("需要 Pillow: pip install pillow")

        embedded = b""
        body = data
        if len(data) > 769 and data[-769] == PCX_PALETTE_MARKER:
            body = data[:-768]
            embedded = data[-768:]

        # 调色板: .act > 内嵌；.act 需反查（pal[255-idx]）
        if act_palette:
            if palette_reverse:
                # 构造反查 LUT: lut[idx] = pal[255 - idx]
                lut = bytearray(768)
                for i in range(256):
                    src = 255 - i
                    lut[i*3] = act_palette[src*3]
                    lut[i*3+1] = act_palette[src*3+1]
                    lut[i*3+2] = act_palette[src*3+2]
                pal = bytes(lut)
            else:
                pal = act_palette
        else:
            pal = embedded
        pcx = body + bytes([PCX_PALETTE_MARKER]) + pal

        img = Image.open(io.BytesIO(pcx))
        img.load()
        if img.mode == "P":
            # 索引 0 → 透明（MUGEN 硬约定）
            try:
                mask = img.point(lambda i: 0 if i == 0 else 255, "L")
            except Exception:
                idx = img.tobytes()
                mask = Image.frombytes(
                    "L", img.size, bytes(0 if b == 0 else 255 for b in idx)
                )
            rgba = img.convert("RGBA")
            r, g, b, a = rgba.split()
            rgba = Image.merge("RGBA", (r, g, b, mask))
        else:
            rgba = img.convert("RGBA")

        buf = io.BytesIO()
        rgba.save(buf, "PNG")
        return buf.getvalue()

    # -- 导出 ------------------------------------------------------------

    def extract(self, out_dir: str, act_palette: bytes = None,
                export_palettes: int = 1) -> dict:
        """解码全部精灵 → PNG + sprites_index.json。返回统计。

        act_palette: .act 调色板（MUGEN SFF v1 需 **反查** pal[255-idx]，
        实测 Mai-KOFM4.act 反查 15/15 匹配 FFU 导出色）。None = 用 SFF
        内嵌共享调色板（直接查表，仅 fallback）。export_palettes: v1 暂不支持
        多套导出（.act 需显式 --palette 指定）。
        """
        if export_palettes > 1:
            print("[sff] 提示: SFF v1 异色导出未实现（多套 .act 需分别 --palette）")
        try:
            from PIL import Image
        except ImportError:
            Image = None

        index = []
        stats = {
            "total": len(self.subfiles),
            "linked": 0,
            "own_palette": 0,
            "shared_palette": 0,
            "decoded": 0,
            "decoded_px": 0,
            "categories": {"char": 0, "fx": 0, "system": 0},
        }

        # 调色板: .act（反查）> SFF 内嵌共享（直接查，fallback）
        override_pal = act_palette
        reverse_pal = override_pal is not None

        # 共享调色板 = 第一个子文件（index 0）内嵌；flag=0 精灵用自带
        shared_palette = self._palette_for(self.subfiles[0]) if self.subfiles else b""
        for sf in self.subfiles:
            if sf["palette_flag"] == 0:
                stats["own_palette"] += 1
            else:
                stats["shared_palette"] += 1

            data = self._resolve_data(sf)
            if sf["length"] == 0:
                stats["linked"] += 1

            cat = category_for(sf["group"])
            stats["categories"][cat] += 1
            subdir = CATEGORY_DIRS[cat]
            cat_dir = os.path.join(out_dir, subdir)
            os.makedirs(cat_dir, exist_ok=True)
            png_name = f"{sf['group']:04d}_{sf['image']:04d}.png"
            rel_path = f"{subdir}/{png_name}"
            w = h = 0
            if data and Image is not None:
                try:
                    if override_pal:
                        pal = override_pal  # .act（反查）
                    elif sf["palette_flag"] == 0:
                        pal = self._palette_for(sf)  # flag=0 自带
                    else:
                        pal = shared_palette  # flag=1 复用共享
                    png_bytes = self._decode_pcx(data, pal, reverse_pal)
                    with open(os.path.join(cat_dir, png_name), "wb") as f:
                        f.write(png_bytes)
                    with Image.open(io.BytesIO(png_bytes)) as im:
                        w, h = im.size
                    stats["decoded"] += 1
                    stats["decoded_px"] += w * h
                except Exception as e:  # 单帧失败不中断
                    print(f"[sff] 警告: 精灵 {sf['group']},{sf['image']} 解码失败: {e}")

            index.append({
                "group": sf["group"],
                "image": sf["image"],
                "axis_x": sf["axis_x"],
                "axis_y": sf["axis_y"],
                "w": w,
                "h": h,
                "category": cat,
                "file": rel_path if w else None,
            })

        with open(os.path.join(out_dir, "sprites_index.json"), "w",
                  encoding="utf-8") as f:
            json.dump(index, f, ensure_ascii=False, indent=1)
        with open(os.path.join(out_dir, "sff_report.json"), "w",
                  encoding="utf-8") as f:
            json.dump(stats, f, ensure_ascii=False, indent=2)
        return stats


def _load_manifest(path: str) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def main() -> int:
    import argparse

    from mugen_act import load_palette_any

    ap = argparse.ArgumentParser(description="MUGEN SFF v1 精灵解包")
    ap.add_argument("input", help="unpack.json 或 .sff 文件")
    ap.add_argument("--palette", help="显式应用的 .act 调色板（默认用 SFF 内嵌共享调色板，实测更可靠）")
    ap.add_argument("--export-palettes", type=int, default=1,
                    help="v2 异色套数（P1 + P2..N 各渲染一份到 sprites_p{k}/，默认 1）")
    args = ap.parse_args()

    inp = os.path.abspath(args.input)
    if inp.lower().endswith(".json"):
        manifest = _load_manifest(inp)
        sff_path = manifest["files"].get("sprite", {}).get("path") or \
                   manifest["files"].get("sff", {}).get("path")
        out_dir = manifest["output_dir"]
        default_pal = manifest.get("default_palette")
    else:
        manifest = None
        sff_path = inp
        out_dir = os.path.dirname(inp)
        default_pal = None

    if not sff_path or not os.path.isfile(sff_path):
        print(f"[sff] 错误: 找不到 SFF: {sff_path}")
        return 1

    act_palette = None
    if args.palette:
        if not os.path.isfile(args.palette):
            print(f"[sff] 错误: 找不到调色板: {args.palette}")
            return 1
        act_palette = load_palette_any(args.palette)
        print(f"[sff] 应用外部调色板: {args.palette} ({len(act_palette)}B)")
    elif manifest and manifest.get("default_palette") and \
            os.path.isfile(manifest["default_palette"]):
        # 自动用 def 的 pal1（pal.defaults[0]）— MUGEN 实际渲染调色板（反查）
        act_palette = load_palette_any(manifest["default_palette"])
        print(f"[sff] 自动应用 pal1: {manifest['default_palette']}"
              f"（{len(act_palette)}B, 反查 255-idx）")
    else:
        print("[sff] 无 .act 调色板，使用 SFF 内嵌共享调色板（直接查表 fallback）")

    reader = read_sff(sff_path)
    version = "v1.01" if hasattr(reader, "subheader_size") else "v2.0"
    print(f"[sff] SFF {version}: {reader.group_count} 组 / {reader.image_count} 精灵"
          + (f" / 子头 {reader.subheader_size}B"
             if hasattr(reader, "subheader_size") else ""))

    stats = reader.extract(out_dir, act_palette, args.export_palettes)
    print(f"[sff] 统计: 总 {stats['total']} / 解码 {stats['decoded']}"
          f"（{stats['decoded_px']:,}px）"
          + (f" / 跳过 {stats['skipped']}" if stats.get("skipped") else ""))
    if stats.get("palettes_exported"):
        print(f"[sff] 异色导出: {stats['palettes_exported']} 额外帧"
              f"（P2..P{args.export_palettes}）")
    if stats.get("linked"):
        print(f"[sff] 链接精灵: {stats['linked']}")
    if "formats" in stats:
        print(f"[sff] 格式: {stats['formats']}")
    elif "own_palette" in stats:
        print(f"[sff] 调色板: 自带 {stats['own_palette']} / 复用 {stats['shared_palette']}")
    print(f"[sff] -> {os.path.join(out_dir, 'sprites_index.json')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
