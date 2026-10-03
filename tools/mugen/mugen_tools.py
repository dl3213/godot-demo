#!/usr/bin/env python3
"""
MUGEN 人物解包链单一入口（由 tools/mugen/ 下 11 个独立脚本机械合并而来）

运行方式:
    python tools/mugen/mugen_tools.py <子命令> [原参数...]

子命令 ↔ 原脚本对应关系:
    unpack    <- mugen_unpack.py    .def 入口解析 + 版本探测 + 文件清单 → unpack.json
    sff       <- mugen_sff.py       SFF v1(PCX)/v2(RLE8/LZ5/PNG) → 分类精灵 PNG + sprites_index.json
    act       <- mugen_act.py       .act/.gif 调色板读取 → 768B RGB
    air       <- mugen_air.py       .air → anims.json + clsn.json
    snd       <- mugen_snd.py       .snd v1 → sounds/*.wav + sounds_index.json
    cmd       <- mugen_cmd.py       .cmd → commands.json
    cns       <- mugen_cns.py       .cns/.st → cns.json
    skills    <- mugen_skills.py    Statedef -1 触发链 → skills.json
    atlas     <- mugen_atlas.py     sprites/*.png → atlas/*_atlas_{N}.png + atlas_manifest.json
    palettes  <- mugen_palettes.py  调色板解包 → palettes.json + sprite_palette_map.json
    build     <- mugen_build.py     合成 {角色}.json 主清单

典型调用顺序:
    python tools/mugen/mugen_tools.py unpack <角色目录>
    python tools/mugen/mugen_tools.py sff|air|snd|cmd|cns <unpack.json>   # 可并行
    python tools/mugen/mugen_tools.py build <unpack.json>
    python tools/mugen/mugen_tools.py atlas <unpack.json>                 # 可选
    （skills / palettes / act 按需补充）

每个子命令的行为、参数、输出与原脚本完全一致（纯机械搬移）；
各类 docstring 即原脚本文档，其中用法示例仍指原单脚本文件名。
"""
import argparse
import io
import json
import os
import re
import struct
import sys


# ---------------------------------------------------------------------------
# 文本解码（2026-10-03 修）：MUGEN 人物包的 .cmd/.cns/.air/.def 多为 Shift-JIS(cp932)，
# 早期实现按 `encoding="utf-8", errors="replace"` 读 → 每个日文字符的字节被替换成 U+FFFD，
# **有损且不可逆**，再以 UTF-8 写进 commands.json / skills.json（Kyo / Leona 实测各上千处）。
# 统一走 本模块 的 read_text/read_lines：utf-8-sig → cp932 → latin-1（仅兜底且告警）。
# ---------------------------------------------------------------------------
class MugenText:
    """MUGEN 文本文件编码自动识别（严格解码，不再用 errors="replace"）。"""

    ENCODINGS = ("utf-8-sig", "cp932", "latin-1")  # latin-1 永不抛错 → 只作最后兜底

    @staticmethod
    def read_text(path: str) -> str:
        for enc in MugenText.ENCODINGS:
            try:
                with open(path, "r", encoding=enc) as f:
                    raw = f.read()
            except (UnicodeDecodeError, OSError):
                continue
            if enc == "latin-1":
                print(f"[warn] {path}: utf-8 与 cp932 均解不开，回退 latin-1（可能乱码）")
            return raw
        raise OSError(f"无法读取文本: {path}")

    @staticmethod
    def read_lines(path: str) -> list:
        return MugenText.read_text(path).splitlines()


# ---------------------------------------------------------------------------
# unpack <- mugen_unpack.py
# ---------------------------------------------------------------------------
class UnpackTool:
    """
    MUGEN 人物包解包工具 - P0: .def 入口解析 + 版本探测 + 文件清单

    用法:
        python tools/mugen/mugen_unpack.py <角色目录> [输出目录]

    角色目录 = 含 .def 的 MUGEN 人物文件夹（或解压后的人物包）。
    输出目录默认 = 项目根下 mugen_chars/{name}/。

    产物:
        {输出目录}/unpack.json   # 主清单：info + files + 缺失/告警

    纯标准库，无第三方依赖。
    """

    _SECTION_RE = re.compile(r"^\[([^\]]+)\]")
    _KEYVAL_RE = re.compile(r"^([^=]+?)\s*=\s*(.*)$")

    # 兼容键：sprite=（2001）vs sff=（1.0+）；anim=（2001）vs air=（1.0+）
    _FILES_KEYS = [
        "sprite", "sff", "anim", "air", "sound", "snd", "cmd", "cns",
        "st", "st0", "st1", "st2", "st3", "st4", "st5", "st6", "st7", "st8", "st9",
        "stcommon", "common1", "common2",
    ]
    _PAL_KEYS = [f"pal{i}" for i in range(1, 13)]
    _ENGINE_FILES = {"stcommon", "common1", "common2"}  # 引擎文件，缺失仅告警

    @staticmethod
    def strip_comment(line: str) -> str:
        """去掉 ; 注释（保留路径，Windows 路径无分号）。"""
        idx = line.find(";")
        if idx >= 0:
            line = line[:idx]
        return line.strip()

    @staticmethod
    def _clean_value(raw: str) -> str:
        raw = raw.strip()
        if len(raw) >= 2 and raw[0] == raw[-1] == '"':
            raw = raw[1:-1]
        return raw.strip()

    @staticmethod
    def parse_def(path: str) -> dict:
        """解析 .def → {节名: {键: 值}}。编码走 MugenText（utf-8-sig → cp932 → latin-1）。
        ⚠️ 旧实现是 `utf-8-sig → latin-1`，而 latin-1 永不失败 → Shift-JIS 的 .def 会静默变乱码。"""
        raw = MugenText.read_text(path)

        sections: dict = {}
        current: str = None
        for line in raw.splitlines():
            line = UnpackTool.strip_comment(line)
            if not line:
                continue
            m = UnpackTool._SECTION_RE.match(line)
            if m:
                current = m.group(1).strip()
                sections.setdefault(current, {})
                continue
            if current is None:
                continue  # 节外的散行忽略
            kv = UnpackTool._KEYVAL_RE.match(line)
            if kv:
                key = kv.group(1).strip()
                val = UnpackTool._clean_value(kv.group(2))
                sections[current][key] = val
        return sections

    @staticmethod
    def detect_engine(info: dict) -> dict:
        """从 [Info] mugenversion 探测引擎/格式版本。"""
        mv = info.get("mugenversion", "").strip()
        if not mv:
            return {"mugenversion": "", "engine": "unknown"}
        mv_clean = mv.replace(" ", "")
        if mv_clean in ("1.0", "1.1"):
            return {"mugenversion": mv, "engine": f"MUGEN {mv_clean}"}
        if "," in mv:
            return {"mugenversion": mv, "engine": "MUGEN 2001"}
        return {"mugenversion": mv, "engine": "unknown"}

    @staticmethod
    def _parse_int_list(raw: str) -> list:
        return [int(x) for x in re.split(r"[,\s]+", raw.strip()) if x]

    @staticmethod
    def collect_files(files: dict, base_dir: str) -> dict:
        """解析 [Files] → 标准化文件清单（路径归一化 + 存在性检查）。"""
        result: dict = {}
        missing = []
        warnings = []

        def resolve(name: str) -> str:
            p = name.replace("\\", "/")
            return os.path.normpath(os.path.join(base_dir, p))

        for key in UnpackTool._FILES_KEYS:
            val = files.get(key)
            if not val:
                continue
            full = resolve(val)
            exists = os.path.isfile(full)
            result[key] = {"path": full, "exists": exists, "name": val}
            if not exists:
                if key in UnpackTool._ENGINE_FILES:
                    warnings.append(f"{key} = {val} 未找到（引擎公共文件，角色包通常不含）")
                else:
                    missing.append(f"{key} = {val}")

        for key in UnpackTool._PAL_KEYS:
            val = files.get(key)
            if not val:
                continue
            full = resolve(val)
            exists = os.path.isfile(full)
            result[key] = {"path": full, "exists": exists, "name": val}
            if not exists:
                missing.append(f"{key} = {val}")

        return {"files": result, "missing": missing, "warnings": warnings}

    @staticmethod
    def find_def(char_dir: str) -> str:
        """定位入口 .def：优先与目录同名，否则取唯一 .def，再兜底第一个。"""
        if not os.path.isdir(char_dir):
            raise OSError(f"角色目录不存在: {char_dir}")
        base = os.path.basename(char_dir.rstrip("/\\"))
        candidates = [f for f in os.listdir(char_dir) if f.lower().endswith(".def")]
        if not candidates:
            raise OSError(f"{char_dir} 下无 .def 文件")
        for c in candidates:
            if os.path.splitext(c)[0].lower() == base.lower():
                return os.path.join(char_dir, c)
        if len(candidates) == 1:
            return os.path.join(char_dir, candidates[0])
        # 多 .def：取含 [Files] 且引用 sprite/sff 的角色 def（区别于 stage def）
        for c in candidates:
            try:
                sec = UnpackTool.parse_def(os.path.join(char_dir, c))
                fs = sec.get("Files", {})
                if "sprite" in fs or "sff" in fs:
                    return os.path.join(char_dir, c)
            except OSError:
                continue
        return os.path.join(char_dir, candidates[0])

    @staticmethod
    def run(argv) -> int:
        if len(argv) < 1:
            print(UnpackTool.__doc__)
            return 2
        char_dir = os.path.abspath(argv[0])

        def_path = UnpackTool.find_def(char_dir)
        print(f"[unpack] 入口 .def: {def_path}")
        sections = UnpackTool.parse_def(def_path)

        info = sections.get("Info", {})
        files_sec = sections.get("Files", {})
        engine = UnpackTool.detect_engine(info)
        pal_defaults = UnpackTool._parse_int_list(info.get("pal.defaults", ""))

        collected = UnpackTool.collect_files(files_sec, os.path.dirname(def_path))

        name = info.get("name", os.path.splitext(os.path.basename(def_path))[0])
        displayname = info.get("displayname", name)

        # 默认调色板：pal.defaults[0] → palN 键 → .act 文件
        default_pal = None
        if pal_defaults:
            pal_key = f"pal{pal_defaults[0]}"
            pal_entry = collected["files"].get(pal_key)
            if pal_entry and pal_entry["exists"]:
                default_pal = pal_entry["path"]

        # 输出目录：mugen_chars/{name}/
        out_dir = None
        if len(argv) >= 2:
            out_dir = os.path.abspath(argv[1])
        else:
            proj_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
            out_dir = os.path.join(proj_root, "mugen_chars", name)
        os.makedirs(out_dir, exist_ok=True)

        manifest = {
            "character_id": name,
            "displayname": displayname,
            "def_path": def_path,
            "output_dir": out_dir,
            "info": {
                "name": info.get("name", ""),
                "displayname": displayname,
                "versiondate": info.get("versiondate", ""),
                "author": info.get("author", ""),
                "mugenversion": engine["mugenversion"],
                "engine": engine["engine"],
                "pal_defaults": pal_defaults,
                "localcoord": info.get("localcoord", "320,240"),
            },
            "default_palette": default_pal,
            **collected,
        }

        out_path = os.path.join(out_dir, "unpack.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
        print(f"[unpack] 引擎: {engine['engine']} | 调色板默认: {default_pal or '(无)'}")
        print(f"[unpack] 缺失: {collected['missing'] if collected['missing'] else '无'}")
        for w in collected["warnings"]:
            print(f"[unpack] 告警: {w}")
        print(f"[unpack] 清单 -> {out_path}")
        return 0


# ---------------------------------------------------------------------------
# sff <- mugen_sff.py
# ---------------------------------------------------------------------------
class SffTool:
    """
    MUGEN SFF 精灵解包 - P1: SFF v1 (PCX) + 版本薄分发骨架

    用法:
        python tools/mugen/mugen_sff.py <unpack.json 或 .sff 路径> [--palette <palette.act>]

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

    SFF_SIGNATURE = b"ElecbyteSpr\x00"
    PCX_PALETTE_MARKER = 0x0C

    # 精灵分类（MUGEN 组号语义）:
    #   group 9000     = 系统特效（打击火花等，来自 common1.sff 惯例）
    #   group >= 6000  = 角色特效（helper/飞行道具/技能光效）
    #   其余           = 人物本体
    SYSTEM_FX_GROUP = 9000
    FX_GROUP_THRESHOLD = 6000
    CATEGORY_DIRS = {"char": "sprites", "fx": "fx", "system": "system"}

    @staticmethod
    def category_for(group: int) -> str:
        if group == SffTool.SYSTEM_FX_GROUP:
            return "system"
        if group >= SffTool.FX_GROUP_THRESHOLD:
            return "fx"
        return "char"

    @staticmethod
    def read_sff(path: str):
        """薄分发：读头 → SFFV1Reader / SFFV2Reader。"""
        with open(path, "rb") as f:
            head = f.read(16)
        if len(head) < 16 or head[:12] != SffTool.SFF_SIGNATURE:
            raise ValueError(f"非 SFF 文件: {path}")
        verhi = head[15]
        if verhi == 1:
            return SffTool.SFFV1Reader(path)
        if verhi == 2:
            return SffTool.SFFV2Reader(path)
        raise ValueError(f"未知 SFF 版本 (verhi={verhi}): {path}")

    @staticmethod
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

    @staticmethod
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
                return SffTool.decode_rle8(data)
            if fmt == 4:
                return SffTool.decode_lz5(data)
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

                cat = SffTool.category_for(sf["group"])
                stats["categories"][cat] += 1
                subdir = SffTool.CATEGORY_DIRS[cat]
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
            if len(data) > 769 and data[-769] == SffTool.PCX_PALETTE_MARKER:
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
            if len(data) > 769 and data[-769] == SffTool.PCX_PALETTE_MARKER:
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
            pcx = body + bytes([SffTool.PCX_PALETTE_MARKER]) + pal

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

                cat = SffTool.category_for(sf["group"])
                stats["categories"][cat] += 1
                subdir = SffTool.CATEGORY_DIRS[cat]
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

    @staticmethod
    def _load_manifest(path: str) -> dict:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN SFF v1 精灵解包")
        ap.add_argument("input", help="unpack.json 或 .sff 文件")
        ap.add_argument("--palette", help="显式应用的 .act 调色板（默认用 SFF 内嵌共享调色板，实测更可靠）")
        ap.add_argument("--export-palettes", type=int, default=1,
                        help="v2 异色套数（P1 + P2..N 各渲染一份到 sprites_p{k}/，默认 1）")
        args = ap.parse_args(argv)

        inp = os.path.abspath(args.input)
        if inp.lower().endswith(".json"):
            manifest = SffTool._load_manifest(inp)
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
            act_palette = ActTool.load_palette_any(args.palette)
            print(f"[sff] 应用外部调色板: {args.palette} ({len(act_palette)}B)")
        elif manifest and manifest.get("default_palette") and \
                os.path.isfile(manifest["default_palette"]):
            # 自动用 def 的 pal1（pal.defaults[0]）— MUGEN 实际渲染调色板（反查）
            act_palette = ActTool.load_palette_any(manifest["default_palette"])
            print(f"[sff] 自动应用 pal1: {manifest['default_palette']}"
                  f"（{len(act_palette)}B, 反查 255-idx）")
        else:
            print("[sff] 无 .act 调色板，使用 SFF 内嵌共享调色板（直接查表 fallback）")

        reader = SffTool.read_sff(sff_path)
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


# ---------------------------------------------------------------------------
# act <- mugen_act.py
# ---------------------------------------------------------------------------
class ActTool:
    """
    MUGEN .act 调色板读取 - P1

    .act 格式（两种）:
        768 字节  = 256 × RGB 三元组（MUGEN 2001 常用）
        1024 字节 = 256 × 4 字节（R,G,B,A），MUGEN 1.0+ 常用

    输出: 768 字节 RGB bytes（PCX 调色板可直接使用）。
    纯标准库。
    """

    @staticmethod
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

    @staticmethod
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

    @staticmethod
    def load_palette_any(path: str) -> bytes:
        """自动识别 .act / .gif → 768B RGB 调色板。"""
        ext = os.path.splitext(path)[1].lower()
        if ext == ".gif":
            return ActTool.load_gif_palette(path)
        return ActTool.load_act(path)

    @staticmethod
    def run(argv) -> int:
        if len(argv) != 1:
            print("用法: python tools/mugen/mugen_act.py <palette.act|palette.gif>")
            return 2
        path = os.path.abspath(argv[0])
        pal = ActTool.load_palette_any(path)
        print(f"[act] {path} -> {len(pal)} 字节 RGB 调色板")
        print(f"[act] 前 12 字节: {pal[:12].hex(' ')}")
        return 0


# ---------------------------------------------------------------------------
# air <- mugen_air.py
# ---------------------------------------------------------------------------
class AirTool:
    """
    MUGEN AIR 动画解析 - P2

    用法:
        python tools/mugen/mugen_air.py <unpack.json>

    AIR 语法（Oracle 评审 + 实测确认，Mai-KOFM.air 263 动作）:
        [Begin Action N]            动作开头（N 为保留动作号）
        Clsn2Default: 2             默认受击盒声明（新语法，随后 N 行 Clsn2[i] = ...）
          Clsn2[0] = -17, -85, 20, 1
        Clsn2: 2                    旧语法块声明（随后 N 行 Clsn2: x1, y1, x2, y2）
          Clsn2: -36, 1, 29, -24
        Loopstart                   循环起点
        0,0, 0,0, 4                 帧行: group,image, x,y, ticks[,flip[,blend]]
        0,5, 0,0, 3,H               flip=H/V/HV；blend=A/S/ASxxxDyyy

    Clsn 语法与 mugenversion 不严格绑定（Fighter Factory 对 2001 目标也写新语法），
    必须同时支持两种。Clsn 块作用于后续帧，直到重新定义；ClsnNDefault 作用于
    无自有框的帧。

    产物:
        {输出目录}/anims.json   # {action_no: {name, loopstart, frames[]}}
        {输出目录}/clsn.json    # 碰撞盒摘要（去重合并）

    纯标准库。
    """

    # 保留动作号 → 语义名（MUGEN 标准动作映射）
    ACTION_NAMES = {
        0: "Stand", 1: "Crouch", 2: "CrouchAtk", 3: "CrouchAtk", 4: "CrouchAtk",
        5: "Turn", 6: "Turn", 7: "Taunt",
        10: "Crouch", 11: "Crouch", 12: "Crouch",
        20: "WalkF", 21: "WalkB",
        30: "JumpStart", 31: "Jump", 32: "JumpLand", 33: "JumpLand",
        40: "JumpUp", 41: "JumpF", 42: "JumpB", 43: "JumpUpB",
        44: "JumpNeutral", 45: "JumpUpF", 46: "JumpBack",
        50: "AirAtk", 51: "AirAtk", 52: "AirAtk", 53: "AirAtk",
        54: "AirAtk", 55: "AirAtk", 56: "AirAtk", 57: "AirAtk",
        100: "RunF", 105: "RunB",
        110: "BackHop", 111: "FwdHop", 112: "HopBack", 113: "HopFwd",
        120: "GuardF", 121: "GuardB", 122: "GuardC", 123: "GuardC", 124: "GuardC",
        130: "Recovery", 131: "Recovery", 132: "Recovery", 133: "Recovery",
        140: "GuardBreak", 150: "Knockdown", 151: "Knockdown", 152: "Knockdown",
        155: "Fall", 156: "Fall", 160: "Wakeup",
        5000: "HitLight", 5001: "HitMedium", 5002: "HitHeavy", 5003: "HitAir",
        5010: "HitLight", 5011: "HitMedium", 5012: "HitHeavy", 5013: "HitAir",
        5020: "HitCrouch", 5021: "HitCrouch", 5022: "HitCrouch",
        5030: "Down", 5031: "Down", 5032: "Down", 5033: "Down",
        5040: "DownBound", 5041: "DownBound",
        5050: "DownGetHit",
        5060: "DownRecover",
        5070: "DeathStart",
        5080: "Death",
        5100: "LieDown", 5101: "LieDown", 5102: "LieDown", 5110: "LieDown",
        5120: "GetUp", 5121: "GetUp", 5122: "GetUp",
        5130: "GetUpFwd", 5131: "GetUpBwd",
        5150: "Stun",
        5200: "ThrowStart", 5210: "ThrowHit", 5220: "ThrowRecover",
        5300: "GuardBreak", 5310: "GuardBreak",
    }

    _ACTION_RE = re.compile(r"^\[Begin Action\s+(-?\d+)\]")
    _FRAME_RE = re.compile(
        r"^(\d+)\s*,\s*(\d+)\s*,\s*(-?\d+)\s*,\s*(-?\d+)\s*,\s*(-?\d+)"
        r"(?:\s*,\s*([HVAhva]{1,2}))?"          # flip: H/V/HV
        r"(?:\s*,\s*([A-Sa-s][\w/.]*))?"        # blend: A/S/ASxxxDyyy
        r"(?:\s*,\s*([\d.]+)\s*,\s*([\d.]+))?"  # xscale, yscale (1.1+)
        r"(?:\s*,\s*(-?[\d.]+))?"               # angle (1.1+)
    )
    _CLSN_DEFAULT_RE = re.compile(r"^Clsn(\d)Default:\s*(\d+)$", re.I)
    _CLSN_NEW_RE = re.compile(r"^Clsn(\d)\[(\d+)\]\s*=\s*(.+)$", re.I)
    _CLSN_OLD_RE = re.compile(r"^Clsn(\d):\s*(.*)$", re.I)

    @staticmethod
    def _strip_comment(line: str) -> str:
        idx = line.find(";")
        return line[:idx] if idx >= 0 else line

    @staticmethod
    def _parse_rect(text: str):
        """'x1, y1, x2, y2' → [x1,y1,x2,y2]（min/max 归一化）。"""
        parts = [int(x) for x in re.split(r"[,\s]+", text.strip()) if x]
        if len(parts) != 4:
            return None
        x1, y1, x2, y2 = parts
        return [min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)]

    @staticmethod
    def _parse_frame(s: str):
        m = AirTool._FRAME_RE.match(s)
        if not m:
            return None
        return {
            "sprite": [int(m.group(1)), int(m.group(2))],
            "offset": [int(m.group(3)), int(m.group(4))],
            "ticks": int(m.group(5)),
            "flip": m.group(6).upper() if m.group(6) else None,
            "blend": m.group(7) if m.group(7) else None,
            "scale": [float(m.group(8)) if m.group(8) else 1.0,
                      float(m.group(9)) if m.group(9) else 1.0],
            "angle": float(m.group(10)) if m.group(10) else 0.0,
        }

    @staticmethod
    def parse_air(path: str) -> dict:
        """解析 .air → {action_no_str: {name, loopstart, frames[]}}。"""
        lines = MugenText.read_lines(path)

        actions: dict = {}
        cur_id = None
        cur = None
        clsn1_default = None
        clsn2_default = None
        pending = None  # {"key","remain","boxes","is_default","style"}

        def apply_pending():
            """pending 块完成 → 设为默认或附加到上一帧。"""
            nonlocal clsn1_default, clsn2_default, pending
            if pending is None:
                return
            key, boxes = pending["key"], pending["boxes"]
            if pending["is_default"]:
                if key == "1":
                    clsn1_default = [list(r) for r in boxes]
                else:
                    clsn2_default = [list(r) for r in boxes]
            else:
                if boxes and cur and cur["frames"]:
                    cur["frames"][-1][f"clsn{key}"] = [list(r) for r in boxes]
            pending = None

        def finalize():
            if cur_id is not None and cur is not None:
                actions[str(cur_id)] = cur

        for raw in lines:
            s = AirTool._strip_comment(raw).strip()
            if not s:
                continue

            m = AirTool._ACTION_RE.match(s)
            if m:
                finalize()
                cur_id = int(m.group(1))
                cur = {"name": AirTool.ACTION_NAMES.get(cur_id, f"Custom{cur_id}"),
                       "loopstart": -1, "frames": []}
                clsn1_default = clsn2_default = None
                pending = None
                continue
            if cur is None:
                continue

            # Loopstart
            if s.lower() == "loopstart":
                cur["loopstart"] = len(cur["frames"])
                continue

            # 负 time 结束行（-1 = 不循环，循环由 Loopstart 标记）
            if re.match(r"^\s*-\d+\s*$", s):
                continue

            # 帧行
            frame = AirTool._parse_frame(s)
            if frame:
                if pending:  # 未完成的 Clsn 块 → 丢弃
                    pending = None
                if clsn1_default:
                    frame["clsn1"] = [list(r) for r in clsn1_default]
                if clsn2_default:
                    frame["clsn2"] = [list(r) for r in clsn2_default]
                cur["frames"].append(frame)
                continue

            # ClsnNDefault: N（新语法默认块，随后 N 行 ClsnN[i] = ...）
            m = AirTool._CLSN_DEFAULT_RE.match(s)
            if m:
                apply_pending()
                pending = {"key": m.group(1), "remain": int(m.group(2)),
                           "boxes": [], "is_default": True, "style": None}
                continue

            # ClsnN[i] = x1,y1,x2,y2（新语法）
            m = AirTool._CLSN_NEW_RE.match(s)
            if m:
                rect = AirTool._parse_rect(m.group(3))
                if rect is None:
                    continue
                if pending and pending["is_default"] and pending["style"] is None:
                    pending["style"] = "new"
                if pending and pending["style"] == "new" and pending["is_default"]:
                    pending["boxes"].append(rect)
                    pending["remain"] -= 1
                    if pending["remain"] <= 0:
                        apply_pending()
                else:
                    if cur["frames"]:
                        cur["frames"][-1].setdefault(
                            f"clsn{m.group(1)}", []).append(rect)
                continue

            # ClsnN: rest（旧语法：块声明 N 或框数据行）
            m = AirTool._CLSN_OLD_RE.match(s)
            if m:
                key, rest = m.group(1), m.group(2).strip()
                if rest.isdigit():
                    apply_pending()
                    pending = {"key": key, "remain": int(rest), "boxes": [],
                               "is_default": False, "style": "old"}
                    continue
                rect = AirTool._parse_rect(rest)
                if rect is None:
                    continue
                if pending and pending["style"] == "old" and \
                        pending["key"] == key and not pending["is_default"]:
                    pending["boxes"].append(rect)
                    pending["remain"] -= 1
                    if pending["remain"] <= 0:
                        apply_pending()
                else:
                    if cur["frames"]:
                        cur["frames"][-1].setdefault(f"clsn{key}", []).append(rect)
                continue

            # 其他（Clsn1Default 无参、Interpolate、未知行）忽略
            continue

        finalize()
        return actions

    @staticmethod
    def build_clsn_summary(actions: dict) -> dict:
        """碰撞盒摘要：{action_no: {clsn1: [...], clsn2: [...]}} 去重合并。"""
        summary = {}
        for aid, act in actions.items():
            c1, c2 = set(), set()
            for fr in act["frames"]:
                for r in fr.get("clsn1", []):
                    c1.add(tuple(r))
                for r in fr.get("clsn2", []):
                    c2.add(tuple(r))
            entry = {}
            if c1:
                entry["clsn1"] = [list(r) for r in sorted(c1)]
            if c2:
                entry["clsn2"] = [list(r) for r in sorted(c2)]
            if entry:
                summary[aid] = entry
        return summary

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN AIR 动画解析")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        air_path = manifest["files"].get("anim", {}).get("path") or \
                   manifest["files"].get("air", {}).get("path")
        out_dir = manifest["output_dir"]
        if not air_path or not os.path.isfile(air_path):
            print(f"[air] 错误: 找不到 AIR: {air_path}")
            return 1

        actions = AirTool.parse_air(air_path)
        summary = AirTool.build_clsn_summary(actions)

        with open(os.path.join(out_dir, "anims.json"), "w", encoding="utf-8") as f:
            json.dump(actions, f, ensure_ascii=False, indent=1)
        with open(os.path.join(out_dir, "clsn.json"), "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False, indent=1)

        n_frames = sum(len(a["frames"]) for a in actions.values())
        n_loop = sum(1 for a in actions.values() if a["loopstart"] >= 0)
        n_clsn1 = sum(1 for a in actions.values() if any(
            "clsn1" in fr for fr in a["frames"]))
        print(f"[air] 动作 {len(actions)} / 帧 {n_frames} / 循环 {n_loop} / 含Clsn1 {n_clsn1}")
        print(f"[air] -> {os.path.join(out_dir, 'anims.json')}")
        print(f"[air] -> {os.path.join(out_dir, 'clsn.json')}")
        return 0


# ---------------------------------------------------------------------------
# snd <- mugen_snd.py
# ---------------------------------------------------------------------------
class SndTool:
    """
    MUGEN .snd 音效解包 - P4

    用法:
        python tools/mugen/mugen_snd.py <unpack.json>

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

    SND_SIGNATURE = b"ElecbyteSnd\x00"

    @staticmethod
    def parse_snd(path: str):
        """解析 .snd → [(group, sample, data)] 列表 + 统计。"""
        with open(path, "rb") as f:
            head = f.read(24)
        if len(head) < 24 or head[:12] != SndTool.SND_SIGNATURE:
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

    @staticmethod
    def extract_snd(out_dir: str, snd_path: str) -> dict:
        """解包全部音效 → wav + sounds_index.json。"""
        sounds, declared = SndTool.parse_snd(snd_path)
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

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN .snd 音效解包")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        snd_path = manifest["files"].get("sound", {}).get("path") or \
                   manifest["files"].get("snd", {}).get("path")
        out_dir = manifest["output_dir"]
        if not snd_path or not os.path.isfile(snd_path):
            print(f"[snd] 错误: 找不到 SND: {snd_path}")
            return 1

        stats = SndTool.extract_snd(out_dir, snd_path)
        print(f"[snd] 声明 {stats['declared']} / 解析 {stats['parsed']} / "
              f"写出 {stats['written']} wav"
              + (f" / 跳过非RIFF {stats['skipped_not_riff']}"
                 if stats["skipped_not_riff"] else ""))
        print(f"[snd] -> {os.path.join(out_dir, 'sounds_index.json')}")
        return 0


# ---------------------------------------------------------------------------
# cmd <- mugen_cmd.py
# ---------------------------------------------------------------------------
class CmdTool:
    """
    MUGEN .cmd 命令解析 - P4

    用法:
        python tools/mugen/mugen_cmd.py <unpack.json>

    CMD 语法（实测 Mai-KOFM.cmd）:
        [Remap]             按键映射（x/y/z/a/b/c/s）
        [Defaults]          默认参数
          command.time = 15
          command.buffer.time = 1
        [Command]           命令定义
          name = "Illusion dream"
          command = ~D, DF, F, x
        [Statedef -1]       常驻状态（AI 触发逻辑，仅摘要）

    命令序列保留 MUGEN 原始语法（方向 F/D/B/U + 修饰 ~松开 >按住 /未按 $未按
    +同帧 ,顺序 |或 &与 ( )分组 + 按键 x/y/z/a/b/c/s p/k 拳/腿 S/F/P/K）。

    产物:
        {输出目录}/commands.json   # {name: {sequence, time, buffer_time}}

    纯标准库。
    """

    _CMD_RE = re.compile(r"^\s*\[Command\]\s*$", re.I)
    _NAME_RE = re.compile(r"^\s*name\s*=\s*\"?([^\"]+?)\"?\s*$", re.I)
    _CMDSEQ_RE = re.compile(r"^\s*command\s*=\s*(.+)$", re.I)
    _DEFAULTS_RE = re.compile(r"^\s*\[Defaults\]\s*$", re.I)
    _KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
    _SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
    _REMAP_RE = re.compile(r"^\s*\[Remap\]\s*$", re.I)

    @staticmethod
    def _strip_comment(line: str) -> str:
        idx = line.find(";")
        return line[:idx] if idx >= 0 else line

    @staticmethod
    def parse_cmd(path: str) -> dict:
        """解析 .cmd → {"defaults": {...}, "commands": {name: {...}}, "remap": {...}}"""
        lines = MugenText.read_lines(path)

        result = {"defaults": {}, "remap": {}, "commands": {}}
        section = None
        cur_name = None
        cur_seq = None

        def flush():
            nonlocal cur_name, cur_seq
            if cur_name is not None and cur_seq is not None:
                result["commands"][cur_name] = {
                    "sequence": cur_seq,
                    "time": result["defaults"].get("command.time"),
                    "buffer_time": result["defaults"].get("command.buffer.time"),
                }
            cur_name = None
            cur_seq = None

        for raw in lines:
            s = CmdTool._strip_comment(raw).strip()
            if not s:
                continue

            m = CmdTool._SECTION_RE.match(s)
            if m:
                newsec = m.group(1).lower()
                if newsec == "command" and cur_name is not None:
                    flush()
                section = newsec
                continue

            if section == "command":
                m = CmdTool._NAME_RE.match(s)
                if m:
                    flush()
                    cur_name = m.group(1)
                    continue
                m = CmdTool._CMDSEQ_RE.match(s)
                if m and cur_name is not None:
                    cur_seq = m.group(1).strip()
                    continue
                continue

            if section in ("defaults", "remap"):
                m = CmdTool._KEYVAL_RE.match(s)
                if m:
                    result[section][m.group(1).lower()] = m.group(2)
                continue

        # 收尾最后一个命令
        flush()

        return result

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN .cmd 命令解析")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        cmd_path = manifest["files"].get("cmd", {}).get("path")
        out_dir = manifest["output_dir"]
        if not cmd_path or not os.path.isfile(cmd_path):
            print(f"[cmd] 错误: 找不到 CMD: {cmd_path}")
            return 1

        parsed = CmdTool.parse_cmd(cmd_path)
        out_path = os.path.join(out_dir, "commands.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(parsed, f, ensure_ascii=False, indent=1)

        print(f"[cmd] 命令 {len(parsed['commands'])} 个"
              f" / 默认 time={parsed['defaults'].get('command.time')}"
              f" / remap {len(parsed['remap'])} 项")
        print(f"[cmd] -> {out_path}")
        return 0


# ---------------------------------------------------------------------------
# cns <- mugen_cns.py
# ---------------------------------------------------------------------------
class CnsTool:
    """
    MUGEN .cns/.st 属性解析 - P4

    用法:
        python tools/mugen/mugen_cns.py <unpack.json>

    CNS 语法（实测 Mai-KOFM.cns）:
        [Data]              角色属性（life/power/attack/defence/...）
        [Size]              尺寸（xscale/yscale/ground.back/front/height/...）
        [Velocity]          速度（walk.fwd/back/run.fwd/jump.y/...）
        [Statedef N]        状态定义（type/movetype/physics/anim/ctrl 摘要）
        [State N]           状态内部（触发逻辑，仅摘要）

    合并主 cns + st/st0-9 全部文件。产物:
        {输出目录}/cns.json   # {data, size, velocity, statedefs[], files[]}

    纯标准库。
    """

    _SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
    _KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
    _STATEDEF_RE = re.compile(r"^Statedef\s+(-?\d+)$", re.I)
    _STATE_RE = re.compile(r"^State\s+(-?\d+)$", re.I)
    _STATE_BLOCK_RE = re.compile(r"^State\s+(-?\d+)(?:\s*,\s*.*)?$", re.I)

    _DATA_KEYS = {"life", "power", "attack", "defence", "fall.defence_up",
                  "liedown.time", "airjuggle", "sparkno", "guard.sparkno",
                  "ko.echo", "volume", "ailevel", "jump.num", "jump.neu",
                  "jump.back", "jump.fwd", "aircontrol", "hightjump.num",
                  "hightjump.neu", "hightjump.back", "hightjump.fwd",
                  "hightjump.height", "juggle", "juggle.air", "crowntype",
                  "crownheight", "crownkof", "wallekko", "wallbounce",
                  "kof.wallbounce", "kof.sparkno", "attack.z", "attack.zdepth"}
    _SIZE_KEYS = {"xscale", "yscale", "ground.back", "ground.front", "air.back",
                  "air.front", "height", "attack.dist", "proj.attack.dist",
                  "proj.doscale", "head.pos", "mid.pos", "shadowoffset",
                  "draw.offset"}
    _VEL_KEYS = {"walk.fwd", "walk.back", "run.fwd", "run.back", "jump.y",
                 "jump.neu", "jump.back", "jump.fwd", "runjump.fwd",
                 "runjump.back", "airjump.num", "airjump.height"}

    @staticmethod
    def _strip_comment(line: str) -> str:
        idx = line.find(";")
        return line[:idx] if idx >= 0 else line

    @staticmethod
    def _parse_int_2d(val: str):
        parts = [int(x) for x in re.split(r"[,\s]+", val.strip()) if x]
        return parts[:2] if parts else None

    @staticmethod
    def parse_cns(path: str) -> dict:
        """解析单个 .cns → {"data": {}, "size": {}, "velocity": {}, "statedefs": []}"""
        lines = MugenText.read_lines(path)

        out = {"data": {}, "size": {}, "velocity": {}, "statedefs": []}
        section = None
        cur_statedef = None
        cur_state_block = None   # "[State N, name]" 块内（捕捉 PlaySnd）
        in_playsnd = False

        for raw in lines:
            s = CnsTool._strip_comment(raw).strip()
            if not s:
                continue

            m = CnsTool._SECTION_RE.match(s)
            if m:
                secname = m.group(1).strip()
                sd = CnsTool._STATEDEF_RE.match(secname)
                if sd:
                    section = "statedef"
                    cur_statedef = {"id": int(sd.group(1))}
                    out["statedefs"].append(cur_statedef)
                    cur_state_block = None
                    in_playsnd = False
                    continue
                sb = CnsTool._STATE_BLOCK_RE.match(secname)
                if sb:
                    section = "state"
                    cur_state_block = sb.group(1)
                    in_playsnd = False
                    continue
                section = secname.lower()
                cur_statedef = None
                cur_state_block = None
                in_playsnd = False
                continue

            m = CnsTool._STATEDEF_RE.match(s)
            if m and section is None:
                cur_statedef = {"id": int(m.group(1))}
                out["statedefs"].append(cur_statedef)
                continue

            if section == "data" and cur_statedef is None:
                kv = CnsTool._KEYVAL_RE.match(s)
                if kv and kv.group(1).lower() in CnsTool._DATA_KEYS:
                    out["data"][kv.group(1).lower()] = kv.group(2)
                continue

            if section == "size":
                kv = CnsTool._KEYVAL_RE.match(s)
                if kv and kv.group(1).lower() in CnsTool._SIZE_KEYS:
                    val = kv.group(2)
                    if kv.group(1).lower() in ("head.pos", "mid.pos", "draw.offset"):
                        val = CnsTool._parse_int_2d(val)
                    out["size"][kv.group(1).lower()] = val
                continue

            if section == "velocity":
                kv = CnsTool._KEYVAL_RE.match(s)
                if kv and kv.group(1).lower() in CnsTool._VEL_KEYS:
                    out["velocity"][kv.group(1).lower()] = kv.group(2)
                continue

            # Statedef 内摘要（type/movetype/physics/anim/ctrl/velset 等）
            if cur_statedef is not None:
                kv = CnsTool._KEYVAL_RE.match(s)
                if kv:
                    key = kv.group(1).lower()
                    val = kv.group(2).strip()
                    if cur_state_block is not None:
                        # [State N, name] 块内：只捕 PlaySnd（MUGEN 音效，snd = g,s）
                        if key == "type" and val.lower() == "playsnd":
                            in_playsnd = True
                        elif key == "value" and in_playsnd:
                            try:
                                parts = CnsTool._parse_int_2d(val)
                            except ValueError:
                                parts = None  # 变量形式（如 S192）跳过
                            if parts:
                                cur_statedef.setdefault("sounds", [])
                                if parts not in cur_statedef["sounds"]:
                                    cur_statedef["sounds"].append(parts)
                            in_playsnd = False
                        continue
                    if key in ("type", "movetype", "physics", "anim", "ctrl",
                               "velset", "sprpriority", "poweradd", "juggle"):
                        cur_statedef[key] = val

        return out

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN .cns/.st 属性解析")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        out_dir = manifest["output_dir"]

        # 收集 cns + st/st0-9 全部引用文件
        files_sec = manifest["files"]
        cns_paths = []
        for key in ["cns", "st", "st0", "st1", "st2", "st3", "st4",
                    "st5", "st6", "st7", "st8", "st9"]:
            entry = files_sec.get(key)
            if entry and entry.get("exists") and entry["path"] not in cns_paths:
                cns_paths.append(entry["path"])

        if not cns_paths:
            print(f"[cns] 错误: 未找到 CNS/ST 文件")
            return 1

        merged = {"data": {}, "size": {}, "velocity": {}, "statedefs": [],
                  "files": [os.path.basename(p) for p in cns_paths]}
        seen_statedef = set()
        for p in cns_paths:
            part = CnsTool.parse_cns(p)
            for sec in ("data", "size", "velocity"):
                merged[sec].update(part[sec])
            for sd in part["statedefs"]:
                if sd["id"] not in seen_statedef:
                    seen_statedef.add(sd["id"])
                    merged["statedefs"].append(sd)
        merged["statedefs"].sort(key=lambda sd: sd["id"])

        out_path = os.path.join(out_dir, "cns.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(merged, f, ensure_ascii=False, indent=1)

        print(f"[cns] 文件 {len(merged['files'])} / 属性 {len(merged['data'])}"
              f" / 尺寸 {len(merged['size'])} / 速度 {len(merged['velocity'])}"
              f" / Statedef {len(merged['statedefs'])}")
        print(f"[cns] -> {out_path}")
        return 0


# ---------------------------------------------------------------------------
# skills <- mugen_skills.py
# ---------------------------------------------------------------------------
class SkillsTool:
    """
    MUGEN 技能链解析 - 命令 → 技能触发映射

    用法:
        python tools/mugen/mugen_skills.py <unpack.json>

    解析 .cmd/.cns 中 [Statedef -1] 节的 [State] 块，提取:
        type = ChangeState + value = 目标状态 + trigger* = command = "技能名" 及条件
    关联 commands.json 的命令序列，建立"操作 → 技能"触发链。

    产物:
        {输出目录}/skills.json
        # {"character_id", "by_command": {命令名: [技能...]}, "skills": [...], "statistics": {...}}

    纯标准库。
    """

    _SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
    _STATE_INNER_RE = re.compile(r"^State\s+(-?\d+)\s*(?:,\s*(.*))?$", re.I)
    _KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
    _CMD_RE = re.compile(r'command\s*=\s*"([^"]+)"', re.I)

    @staticmethod
    def _strip_comment(line: str) -> str:
        idx = line.find(";")
        return line[:idx] if idx >= 0 else line

    @staticmethod
    def parse_statedef_minus1(path: str) -> list:
        """解析文件的 [Statedef -1] 节 → [State] 块列表（支持多个 -1 节）。"""
        lines = MugenText.read_lines(path)

        blocks = []
        in_sd = False
        cur = None
        for raw in lines:
            s = SkillsTool._strip_comment(raw).strip()
            if not s:
                continue
            m = SkillsTool._SECTION_RE.match(s)
            if m:
                sec = m.group(1).strip()
                if sec.lower() == "statedef -1":
                    in_sd = True
                    continue
                if in_sd:
                    sm = SkillsTool._STATE_INNER_RE.match(sec)
                    if sm:
                        if cur:
                            blocks.append(cur)
                        cur = {"name": (sm.group(2) or "").strip(), "fields": []}
                        continue
                    # 其他节：退出 Statedef -1
                    if cur:
                        blocks.append(cur)
                    in_sd = False
                    cur = None
                    continue
                continue
            if not in_sd:
                continue
            if cur is not None:
                kv = SkillsTool._KEYVAL_RE.match(s)
                if kv:
                    cur["fields"].append((kv.group(1).lower(), kv.group(2).strip()))
        if cur:
            blocks.append(cur)
        return blocks

    @staticmethod
    def _extract_command(field_text: str):
        """从 trigger 文本提取 command = "name"（第一个匹配）。"""
        m = SkillsTool._CMD_RE.search(field_text)
        return m.group(1) if m else None

    @staticmethod
    def _split_conditions(text: str) -> list:
        """按 && 分割 trigger 条件，返回不含 command 的纯条件列表。"""
        conds = []
        for part in re.split(r"\s*&&\s*", text):
            p = part.strip()
            if not p or SkillsTool._CMD_RE.search(p):
                continue
            if p.lower().startswith("power"):
                conds.append(p)
            elif p.lower() in ("numproj = 0", "numproj=0") or p.lower().startswith("numproj"):
                conds.append(p)
            elif "statetype" in p.lower() or "state" in p.lower():
                conds.append(p)
            elif p.lower().startswith("ctrl"):
                conds.append(p)
            else:
                conds.append(p)
        return conds

    @staticmethod
    def build_skills(unpack_path: str) -> dict:
        with open(unpack_path, "r", encoding="utf-8") as f:
            manifest = json.load(f)
        out_dir = manifest["output_dir"]
        char_id = manifest["character_id"]

        # 文件清单：cmd + 所有 cns/st
        files_sec = manifest["files"]
        paths = []
        for key in ["cmd", "cns", "st", "st0", "st1", "st2", "st3", "st4",
                    "st5", "st6", "st7", "st8", "st9"]:
            entry = files_sec.get(key)
            if entry and entry.get("exists") and entry["path"] not in paths:
                paths.append(entry["path"])

        # 命令序列表
        commands = {}
        cmd_path = os.path.join(out_dir, "commands.json")
        if os.path.isfile(cmd_path):
            with open(cmd_path, encoding="utf-8") as f:
                commands = json.load(f).get("commands", {})

        skills = []
        by_command = {}
        n_blocks = 0
        n_changestate = 0
        n_bound = 0
        for p in paths:
            for blk in SkillsTool.parse_statedef_minus1(p):
                n_blocks += 1
                fields = dict(blk["fields"])
                btype = fields.get("type", "")
                if btype.lower() != "changestate":
                    continue
                n_changestate += 1
                value = fields.get("value", "")
                # 提取所有 trigger 里的 command
                cmds = []
                conds = []
                for k, v in blk["fields"]:
                    if k.startswith("trigger"):
                        c = SkillsTool._extract_command(v)
                        if c:
                            cmds.append(c)
                        conds.extend(SkillsTool._split_conditions(v))
                if not cmds:
                    continue
                n_bound += 1
                for c in cmds:
                    entry = {
                        "command": c,
                        "sequence": commands.get(c, {}).get("sequence", ""),
                        "time": commands.get(c, {}).get("time"),
                        "target_state": value,
                        "state_name": blk["name"],
                        "conditions": list(dict.fromkeys(conds)),
                    }
                    skills.append(entry)
                    by_command.setdefault(c, []).append(entry)

        result = {
            "character_id": char_id,
            "by_command": by_command,
            "skills": skills,
            "statistics": {
                "statedef_minus1_blocks": n_blocks,
                "changestate_blocks": n_changestate,
                "bound_skills": len(skills),
                "unique_commands": len(by_command),
            },
        }
        out_path = os.path.join(out_dir, "skills.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False, indent=1)
        return result, out_path

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN 技能链解析")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        result, out_path = SkillsTool.build_skills(os.path.abspath(args.input))
        st = result["statistics"]
        print(f"[skills] {result['character_id']}: 块 {st['statedef_minus1_blocks']}"
              f" / ChangeState {st['changestate_blocks']}"
              f" / 技能 {st['bound_skills']} / 命令 {st['unique_commands']}")
        for cmd, entries in list(result["by_command"].items())[:5]:
            targets = [e["target_state"] for e in entries]
            print(f"  {cmd}: -> {targets}")
        print(f"[skills] -> {out_path}")
        return 0


# ---------------------------------------------------------------------------
# atlas <- mugen_atlas.py
# ---------------------------------------------------------------------------
class AtlasTool:
    """
    MUGEN 精灵 Atlas 打包 - P5

    用法:
        python tools/mugen/mugen_atlas.py <unpack.json>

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

    MAX_ATLAS = 4096
    PAD = 1

    @staticmethod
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
                    cur_shelves[i] = (sy, sh, sx + w + AtlasTool.PAD, avail - w - AtlasTool.PAD)
                    break
            if placed is None:
                y = cur_shelves[-1][0] + cur_shelves[-1][1] + AtlasTool.PAD if cur_shelves else 0
                if y + h <= max_size:
                    placed = (0, y, w, h)
                    cur_shelves.append((y, h, w + AtlasTool.PAD, max_size - w - AtlasTool.PAD))
                else:
                    slices.append(cur)
                    cur_shelves = [(0, h, w + AtlasTool.PAD, max_size - w - AtlasTool.PAD)]
                    cur = []
                    placed = (0, 0, w, h)
            cur.append(placed)
        if cur:
            slices.append(cur)
        return slices

    @staticmethod
    def run(argv) -> int:
        from PIL import Image

        ap = argparse.ArgumentParser(description="MUGEN 精灵 Atlas 打包")
        ap.add_argument("input", help="unpack.json")
        ap.add_argument("--max-atlas", type=int, default=AtlasTool.MAX_ATLAS,
                        help=f"atlas 最大边长（默认 {AtlasTool.MAX_ATLAS}）")
        args = ap.parse_args(argv)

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
        slices = AtlasTool.pack_multi([valid[i][1] for i in order], args.max_atlas)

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


# ---------------------------------------------------------------------------
# palettes <- mugen_palettes.py
# ---------------------------------------------------------------------------
class PalettesTool:
    """
    MUGEN 调色板/服装配色解包 - 提取全部服装颜色信息

    用法:
        python tools/mugen/mugen_palettes.py <unpack.json>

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

    @staticmethod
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
                        pals[f"sff_embedded_{g}_{im}"] = PalettesTool._pal_to_dict(data[-768:])
                pos = no if (no > pos and no < len(blob)) else pos + 32 + ln
        return pals

    @staticmethod
    def _pal_to_dict(pal_bytes: bytes) -> dict:
        """768B RGB → {索引: [R,G,B]}。"""
        return {str(i): [pal_bytes[i*3], pal_bytes[i*3+1], pal_bytes[i*3+2]]
                for i in range(min(256, len(pal_bytes) // 3))}

    @staticmethod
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

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN 调色板/服装配色解包")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        out_dir = manifest["output_dir"]
        char_dir = os.path.dirname(manifest["def_path"])
        sff_path = manifest["files"].get("sprite", {}).get("path") or \
                   manifest["files"].get("sff", {}).get("path")

        # 1. 全部调色板
        pals = PalettesTool._sff_palettes(sff_path)
        pal_dir = os.path.join(char_dir, "paletas") if os.path.isdir(
            os.path.join(char_dir, "paletas")) else os.path.join(char_dir, "Paletas")
        pal_dir = os.path.join(char_dir, "Paletas") if os.path.isdir(
            os.path.join(char_dir, "Paletas")) else pal_dir
        if os.path.isdir(pal_dir):
            for fn in sorted(os.listdir(pal_dir)):
                if fn.lower().endswith(".act"):
                    key = "pal%s_%s" % (re.sub(r"\D", "", fn), fn)
                    try:
                        pals[key] = PalettesTool._pal_to_dict(ActTool.load_act(os.path.join(pal_dir, fn)))
                    except ValueError as e:
                        print(f"[pal] 跳过 {fn}: {e}")

        palettes_out = {
            "character_id": manifest["character_id"],
            "palettes": pals,
        }
        with open(os.path.join(out_dir, "palettes.json"), "w", encoding="utf-8") as f:
            json.dump(palettes_out, f, ensure_ascii=False, indent=1)

        # 2. 精灵像素索引 → 各调色板颜色映射
        sprites_px = PalettesTool._sprite_pixel_indices(sff_path)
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


# ---------------------------------------------------------------------------
# build <- mugen_build.py
# ---------------------------------------------------------------------------
class BuildTool:
    """
    MUGEN 人物主清单合成 - P3

    用法:
        python tools/mugen/mugen_build.py <unpack.json>

    读取 unpack.json + anims.json + clsn.json + sprites_index.json + sff_report.json
    （P4 的 commands.json / cns.json / sounds 就位后自动并入），合成独立 MUGEN
    schema 的 {角色}.json 主清单。

    产物:
        {输出目录}/{角色名}.json

    纯标准库。
    """

    @staticmethod
    def _load(out_dir: str, name: str):
        path = os.path.join(out_dir, name)
        if not os.path.isfile(path):
            return None
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)

    @staticmethod
    def _parse_localcoord(raw: str):
        parts = [int(x) for x in raw.replace(" ", "").split(",") if x]
        return parts[:2] if len(parts) >= 2 else [320, 240]

    @staticmethod
    def build(out_dir: str, manifest: dict) -> dict:
        name = manifest["character_id"]
        info = manifest["info"]

        anims = BuildTool._load(out_dir, "anims.json") or {}
        clsn = BuildTool._load(out_dir, "clsn.json") or {}
        sprites = BuildTool._load(out_dir, "sprites_index.json") or []
        sff_report = BuildTool._load(out_dir, "sff_report.json") or {}
        commands = BuildTool._load(out_dir, "commands.json")
        cns = BuildTool._load(out_dir, "cns.json")
        skills = BuildTool._load(out_dir, "skills.json")

        # anim 引用检查：缺失精灵（AIR-SFF 数据不匹配）
        have = {(s["group"], s["image"]) for s in sprites if s.get("file")}
        need = set()
        for act in anims.values():
            for fr in act["frames"]:
                need.add(tuple(fr["sprite"]))
        missing_sprites = sorted(need - have)

        main = {
            "character_id": name,
            "displayname": manifest.get("displayname", name),
            "source_def": manifest.get("def_path", ""),
            "engine": info.get("engine", "unknown"),
            "mugenversion": info.get("mugenversion", ""),
            "author": info.get("author", ""),
            "versiondate": info.get("versiondate", ""),
            "localcoord": BuildTool._parse_localcoord(info.get("localcoord", "320,240")),
            "palette": manifest.get("default_palette", ""),
            "files": {
                "sprites_index": "sprites_index.json",
                "anims": "anims.json",
                "clsn": "clsn.json",
                "sounds": "sounds/",
            },
            "statistics": {
                "sprites": len(sprites),
                "sprites_decoded": sum(1 for s in sprites if s.get("file")),
                "anims": len(anims),
                "anim_frames": sum(len(a["frames"]) for a in anims.values()),
                "actions_with_clsn1": sum(
                    1 for a in anims.values() if any("clsn1" in fr for fr in a["frames"])),
                "sff": sff_report,
            },
            "warnings": [],
        }

        # 引用缺失
        if missing_sprites:
            main["warnings"].append({
                "type": "missing_sprites",
                "detail": f"AIR 引用了 {len(missing_sprites)} 个 SFF 中不存在的精灵",
                "items": missing_sprites[:50],
            })

        # P4 产物自动并入
        if commands is not None:
            main["files"]["commands"] = "commands.json"
            main["statistics"]["commands"] = len(commands)
        if cns is not None:
            main["files"]["cns"] = "cns.json"
            main["statistics"]["statedefs"] = len(cns.get("statedefs", []))
        if skills is not None:
            main["files"]["skills"] = "skills.json"
            main["statistics"]["skills"] = skills.get("statistics", {}).get("bound_skills", 0)
        sounds_dir = os.path.join(out_dir, "sounds")
        if os.path.isdir(sounds_dir):
            n_snd = len([f for f in os.listdir(sounds_dir) if f.lower().endswith(".wav")])
            if n_snd:
                main["statistics"]["sounds"] = n_snd

        out_path = os.path.join(out_dir, f"{name}.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(main, f, ensure_ascii=False, indent=2)
        return main, out_path

    @staticmethod
    def run(argv) -> int:
        ap = argparse.ArgumentParser(description="MUGEN 人物主清单合成")
        ap.add_argument("input", help="unpack.json")
        args = ap.parse_args(argv)

        with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        out_dir = manifest["output_dir"]
        main_json, out_path = BuildTool.build(out_dir, manifest)

        print(f"[build] {main_json['character_id']} "
              f"({main_json['engine']}, localcoord={main_json['localcoord']})")
        print(f"[build] 精灵 {main_json['statistics']['sprites']} / "
              f"动画 {main_json['statistics']['anims']} / "
              f"帧 {main_json['statistics']['anim_frames']} / "
              f"Clsn1动作 {main_json['statistics']['actions_with_clsn1']}")
        for w in main_json["warnings"]:
            print(f"[build] 警告: {w['detail']}")
        print(f"[build] -> {out_path}")
        return 0


# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

_TOOL_CLASSES = [
    ("unpack", UnpackTool),
    ("sff", SffTool),
    ("act", ActTool),
    ("air", AirTool),
    ("snd", SndTool),
    ("cmd", CmdTool),
    ("cns", CnsTool),
    ("skills", SkillsTool),
    ("atlas", AtlasTool),
    ("palettes", PalettesTool),
    ("build", BuildTool),
]


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(
        prog="python tools/mugen/mugen_tools.py",
        description="MUGEN 人物解包链单一入口（11 子命令；各子命令 -h 查看原参数）")
    sub = parser.add_subparsers(dest="tool", required=True)
    for name, cls in _TOOL_CLASSES:
        sp = sub.add_parser(name, help=(cls.__doc__ or "").strip().splitlines()[0],
                            add_help=False)
        sp.set_defaults(func=cls.run)
    args, rest = parser.parse_known_args()
    return args.func(rest)


if __name__ == "__main__":
    sys.exit(main())
