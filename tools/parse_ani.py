#!/usr/bin/env python3
"""解析 DNF 二进制 .ani 文件，输出每帧的 IMG 路径 / imgParam / delay。

格式参考:
- dnf-like/src/tool/pvf/PvfAnimation.cpp（C++ 参考，SPECTRUM 未消费）
- NeroBlackstone/dfo-npk-extractor-bun/src/pvf/decoders/ani-binary.ts（TS 参考，SPECTRUM=15B）
用法: python tools/parse_ani.py <file.ani>
"""
import struct
import sys

# AnimationNodeType (PvfAnimation.h)
LOOP = 0; SHADOW = 1; COORD = 3; IMAGE_RATE = 7; IMAGE_ROTATE = 8; RGBA = 9
INTERPOLATION = 10; GRAPHIC_EFFECT = 11; DELAY = 12; DAMAGE_TYPE = 13
DAMAGE_BOX = 14; ATTACK_BOX = 15; PLAY_SOUND = 16; PRELOAD = 17; SPECTRUM = 18
SET_FLAG = 23; FLIP_TYPE = 24; LOOP_START = 25; LOOP_END = 26; CLIP = 27; OPERATION = 28

# 全局参数区数据长度（TS 版 ani-binary.ts 确认）
# LOOP/SHADOW=1B; COORD=2B; OPERATION=2B; SPECTRUM=15B(1+4+4+1+1+1+1+2); 其它=0B
GLOBAL_PARAM_LEN = {LOOP: 1, SHADOW: 1, COORD: 2, OPERATION: 2, SPECTRUM: 15}

NO_DATA_TYPES = {2, 4, 5, 6, DAMAGE_BOX, ATTACK_BOX, SPECTRUM, 19, 20, 21, 22, PRELOAD, LOOP_START}


def parse_ani(data: bytes):
    pos = 0
    total = len(data)
    def r8():
        nonlocal pos;
        if pos >= total: raise EOFError("r8 oob")
        v = data[pos]; pos += 1; return v
    def r16():
        nonlocal pos
        if pos + 2 > total: raise EOFError("r16 oob")
        v = struct.unpack_from('<H', data, pos)[0]; pos += 2; return v
    def r32():
        nonlocal pos
        if pos + 4 > total: raise EOFError("r32 oob")
        v = struct.unpack_from('<i', data, pos)[0]; pos += 4; return v
    def r16s():
        nonlocal pos
        if pos + 2 > total: raise EOFError("r16s oob")
        v = struct.unpack_from('<h', data, pos)[0]; pos += 2; return v
    def rfloat():
        nonlocal pos
        if pos + 4 > total: raise EOFError("rfloat oob")
        v = struct.unpack_from('<f', data, pos)[0]; pos += 4; return v
    def rstr():
        nonlocal pos; n = r32(); s = data[pos:pos+n].decode('ascii', errors='replace'); pos += n; return s

    frames_count = r16()
    res_count = r16()
    sprites = []
    for _ in range(res_count):
        sprites.append(rstr().lower())
    params = r16()
    for _ in range(params):
        t = r16()
        pos += GLOBAL_PARAM_LEN.get(t, 0)

    frames = []
    for i in range(frames_count):
        try:
            boxes = r16()
            for _ in range(boxes):
                bt = r16()
                for _ in range(6):
                    r32()
            img_id = r16s()
            img_param = r16() if img_id >= 0 else 0
            x = r32()
            y = r32()
            delay = None
            sound = None
            prop_count = r16()
            for _ in range(prop_count):
                pt = r16()
                if pt in NO_DATA_TYPES:
                    continue
                if pt == LOOP or pt == SHADOW or pt == INTERPOLATION:
                    r8()
                elif pt == COORD:
                    r16()
                elif pt == IMAGE_RATE:
                    rfloat(); rfloat()
                elif pt == IMAGE_ROTATE:
                    r32()
                elif pt == RGBA:
                    r32()
                elif pt == GRAPHIC_EFFECT:
                    item = r16()
                    # EffectItem: MONOCHROME=5: 3×uint8; SPACEDISTORT=6: 2×uint16; 其余(0~4)不消费数据
                    if item == 5:
                        r8(); r8(); r8()
                    elif item == 6:
                        r16(); r16()
                elif pt == DELAY:
                    delay = r32()
                elif pt == DAMAGE_TYPE or pt == FLIP_TYPE:
                    r16()
                elif pt == PLAY_SOUND:
                    n = r32()
                    if n > 0 and pos + n <= total:
                        sound = data[pos:pos + n].decode('ascii', errors='replace')
                    else:
                        sound = None
                    pos += n
                    sounds.append(sound)
                elif pt == SET_FLAG:
                    r32()
                elif pt == LOOP_END:
                    r32()
                elif pt == CLIP:
                    r16(); r16(); r16(); r16()
                else:
                    print(f"  !! 未知属性类型 {pt} @ 帧 {i}", file=sys.stderr)
                    return sprites, frames
            frames.append({
                'path': sprites[img_id] if 0 <= img_id < len(sprites) else '?',
                'param': img_param, 'x': x, 'y': y, 'delay': delay, 'sound': sound,
            })
        except EOFError:
            break  # 文件比声明略短，返回已解析帧
    return sprites, frames


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print("用法: python tools/parse_ani.py <file.ani>"); sys.exit(1)
    data = open(sys.argv[1], 'rb').read()
    sprites, frames = parse_ani(data)
    print(f"资源路径({len(sprites)}): {sprites}")
    print(f"帧数: {len(frames)}")
    for i, f in enumerate(frames[:40]):
        extra: str = f" sound={f['sound']!r}" if f.get('sound') else ""
        print(f"  [{i:3d}] {f['path']} param={f['param']} delay={f['delay']}ms ({1000/f['delay'] if f['delay'] else '?'}fps){extra}")
