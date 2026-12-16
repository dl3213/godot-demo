"""仅由 dnf_tools.py import-yasuo-audio 调用，按用户提供的剪辑版时间轴切分。"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import wave

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/league/Yasuo/audio"
SOURCE_HASH = "f21f24758617f95763b72b00e9581e89df8993d882dacec70f9965db70ad3a4b"
RATE = 44100
# 起止时间（秒）、最大 50 ms 窗口电平（dBFS）、淡入淡出毫秒。
# 不截取中间的 With Voice 混音段。不同步的技能声和喊声分轨触发。
CUTS = {
    "swing_1": (1.028, 1.171, -24, 5, 25),
    "swing_2": (3.568, 3.722, -24, 5, 25),
    "swing_3": (6.310, 6.475, -24, 5, 25),
    "swing_4": (8.973, 9.135, -24, 5, 25),
    "hit_1": (1.151, 1.790, -19, 4, 65),
    "hit_2": (3.702, 4.360, -19, 4, 65),
    "hit_3": (6.455, 7.160, -19, 4, 65),
    "hit_4": (9.115, 9.810, -19, 4, 65),
    "thrust": (23.002, 24.040, -21, 6, 75),
    "thrust_b": (33.052, 33.920, -21, 5, 70),
    "thrust_hit": (36.041, 37.146, -19, 6, 70),
    # 第二刺命中后的环境风声，6 秒内被消耗时立刻停播。到期尾音另切。
    "charged": (38.806, 44.806, -20, 9, 120),
    "wind_end": (44.978, 46.585, -25, 38, 95),
    "storm": (66.185, 68.265, -20, 23, 85),
    "storm_hit": (91.389, 93.587, -19, 8, 140),
    "wall": (118.503, 124.440, -20, 6, 100),
    "dash": (149.015, 149.294, -21, 5, 28),
    "dash_hit": (149.260, 150.471, -20, 6, 115),
    "spin": (206.520, 206.828, -21, 12, 30),
    "spin_hit": (206.798, 208.251, -20, 8, 130),
    "spin_storm_hit": (214.544, 216.507, -19, 12, 90),
    # 旋风的命中声在前，追击切入与最后下劈独立，按项目的实际落地帧接尾音。
    "finish": (176.746, 177.812, -20, 30, 26),
    "finish_end": (177.793, 179.612, -18, 9, 90),
    "joke": (252.864, 259.411, -25, 6, 45),
    "taunt": (272.939, 275.690, -25, 6, 55),
    "sheathe": (275.076, 275.634, -25, 7, 65),
    "laugh": (325.069, 328.987, -26, 7, 65),
    # 用相邻乐句互相关得到一个完整循环 387417 个采样点。
    "flute": (299.134, 299.134 + 387417 / RATE, -22, 10, 10),
    "death": (362.348, 365.057, -21, 6, 110),
}

# 以原皮声线为界。编号对应 source 表，秒数是原视频绝对位置。
# 战吼按听感音译，短促气声用拟声字。交互台词仅留档，场上没有对应英雄时不乱播。
VOICE_HASHES = {
    "multi": "ca52aa524a8de74099c46e4f8f2de4204479a5313cc12da30d0a2de7f8bf84bb",
    "cn": "a0285370a0e486cb98a90b3308ae3fb673a72cff1d23774bcb59b421068a8dda",
}
VOICE_LABELS = {
    "move": "移动", "line": "攻击", "attack": "普攻", "death": "阵亡",
    "q": "斩钢闪", "storm": "旋风", "wall": "风之障壁", "dash": "踏前斩",
    "finish": "狂风绝息斩", "joke": "玩笑", "taunt": "嘲讽", "laugh": "大笑",
    "riven": "对锐雯", "yi": "对易", "ninja": "对忍者",
}
VOICES = {
    "line": [
        (3719.37,3721.82,"人们一直在往我的剑上撞。"),
        (3722.15,3724.46,"我会给你个痛快的。"),
        (3724.83,3727.63,"蠢货是无药可治的。"),
        (3727.80,3731.26,"想杀我？你可以试试。"),
        (3731.65,3735.49,"死亡而已，没什么大不了的。"),
        (3735.91,3737.32,"速战速决。"),
        (3737.77,3741.20,"还是别出招了，反正是我赢。"),
        (3741.69,3746.32,"想独自平静一会儿吗？很快你就可以了。"),
        (3747.16,3750.04,"有些事绝对不会无趣。"),
        (3750.36,3753.04,"有些失误无法犯两次。"),
        (3753.57,3756.15,"我不会怀着耻辱而死。"),
        (3756.65,3758.07,"别再逃了。"),
        (3758.27,3761.26,"我命由我，不由天。"),
        (3761.43,3764.10,"一剑，一念。"),
        (3764.47,3767.03,"还没到死的时候。"),
    ],
    "death": [
        (3767.46,3770.40,"呃……啊……"), (3770.55,3773.65,"啊……"),
        (3773.94,3776.91,"呃啊……"), (3777.30,3780.29,"呃……"),
    ],
    "attack": [
        (3780.36,3780.85,"哼！"), (3780.93,3781.48,"喝！"),
        (3781.56,3782.15,"哈！"), (3782.21,3782.64,"嘿！"),
        (4007.99,4008.32,"哈！"), (4008.39,4008.77,"哈！"),
        (4008.84,4009.18,"嘿！"), (4009.26,4009.66,"哼！"),
    ],
    "joke": [
        (3795.55,3803.38,"我的剑比什么都重要，除了美酒。"),
        (3804.86,3812.54,"谁说我酒量不好的？"),
        (3814.13,3821.65,"生命中有三件必经之事，荣誉、死亡，还有宿醉。"),
    ],
    "laugh": [
        (3822.45,3827.31,"呵呵呵……哈哈哈哈！"),
        (3827.39,3833.16,"呵呵呵……哈哈哈哈！"),
        (3833.30,3838.42,"哈哈哈……"),
        (3838.55,3844.11,"呵呵呵……"),
    ],
    "move": [
        (3844.46,3848.97,"长路漫漫，唯剑作伴。"),
        (3849.32,3853.73,"吾之荣耀，离别已久。"),
        (3854.08,3857.93,"明日安在，无人能允。"),
        (3858.49,3863.76,"且随疾风前行，身后亦须留心。"),
        (3864.16,3867.36,"此剑之势，愈斩愈烈。"),
        (3867.79,3872.25,"仁义道德，也是一种奢侈。"),
        (3872.74,3876.68,"灭亡之路，短得超乎你的想象。"),
        (3876.96,3880.63,"无罪之人，方可安睡。"),
        (3881.17,3885.68,"正义？好个冠冕堂皇之词。"),
        (3885.87,3888.74,"回首往昔，更进一步。"),
        (3889.05,3893.21,"吾虽浪迹天涯，却未迷失本心。"),
        (3893.83,3897.41,"我还在寻找回家的路。"),
        (3897.71,3899.59,"不可久留于一处。"),
        (3899.95,3903.20,"我将遵循此道，直至终结。"),
        (3903.45,3907.76,"荣耀存于心，而非流于形。"),
        (3908.02,3911.08,"吾之初心，永世不忘。"),
        (3911.41,3913.97,"这个故事，还没有完结。"),
        (3914.48,3917.63,"树叶的一生，只是为了归根吗？"),
        (3917.90,3921.98,"哼，如欲赴死，易如反掌。"),
    ],
    "q": [(3927.57,3928.23,"哈塞！"), (3926.41,3927.16,"咚！"), (3929.76,3930.62,"嗦！")],
    "storm": [(3928.42,3929.48,"哈撒给！"), (3930.95,3932.21,"托里亚痛！")],
    "wall": [(3932.48,3933.98,"面对疾风吧！"), (3934.41,3936.06,"面对疾风吧！")],
    "dash": [
        (3936.55,3937.27,"喝！"), (3937.35,3937.83,"哈！"),
        (3937.90,3938.63,"切！"), (3938.69,3939.54,"喝！"),
    ],
    "finish": [
        (23.40,25.38,"索里亚给痛！","cn"),
        (4009.78,4011.12,"索里耶！"), (4011.27,4012.88,"耶给痛！"),
    ],
    "taunt": [
        (3939.71,3945.05,"不是你死，就是我亡！"),
        (3945.95,3953.10,"如果你要来杀我，希望你把朋友们也带上。"),
        (3953.44,3960.23,"杀人是种恶习，但我似乎戒不掉了。"),
    ],
    "riven": [
        (3782.73,3786.60,"等等，那招式……嗯。"), (3786.97,3788.69,"又一把疾风之剑？"),
        (71.88,73.8,"那一招是谁教你的？","cn"),
        (3790.88,3794.94,"啊，轻盈的三连斩。"),
        (3988.76,3994.81,"哪个更加沉重，锐雯？你的剑刃，还是你的过去？"),
        (3995.16,3998.21,"每个人都面临着清算，锐雯。"),
        (3998.53,4003.12,"你无法逃避自我，锐雯。我试过了。"),
        (106.46,110.86,"破损的剑刃，破损的意志。","cn"),
    ],
    "yi": [
        (3961.21,3965.35,"无极之道？哼，从来没听说过。"),
        (3965.94,3970.13,"无极之道？不，我才不要。"),
        (3970.79,3975.55,"剑很不错嘛，我是指你鞋上的。"),
    ],
    "ninja": [
        (3976.03,3979.22,"逃回你们的暗影吧，忍者。"),
        (3979.77,3983.61,"忍者，我讨厌那些家伙。"),
        (3984.37,3988.25,"面具真可爱，是令堂缝的吗？"),
    ],
}



def _source() -> Path:
    files = list((ROOT / "main/player/Yasuo").glob("*SPP8SaGoNGo*.mp4"))
    if len(files) != 1:
        raise SystemExit("请用 --source 指定本地无旁白音效合集 SPP8SaGoNGo")
    return files[0]


def _write(path: Path, data: bytes) -> None:
    if not path.is_file() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def _render(raw, key: str, spec: tuple) -> tuple[bytes, dict]:
    import numpy as np
    start, end, target, fade_in, fade_out = spec
    x = raw[round(start * RATE):round(end * RATE)].astype(np.float64) / 32768
    if key.startswith("vo_"):
        x = x.mean(axis=1, keepdims=True)
    if len(x) != round(end * RATE) - round(start * RATE):
        raise ValueError(f"{key} 越过源音轨末尾")
    x -= x.mean(axis=0)
    for amount, buf in ((fade_in, x), (fade_out, x[::-1])):
        n = round(RATE * amount / 1000)
        buf[:n] *= np.sin(np.linspace(0, np.pi / 2, n))[:, None] ** 2
    # 用短窗最高能量配平，保留原动态，按峰值限制增益而不硬削波。
    window = RATE // 20
    energy = np.cumsum(np.r_[0.0, (x*x).mean(axis=1)])
    rms = np.sqrt(np.max(energy[window:] - energy[:-window]) / window)
    if rms < 1e-5:
        raise ValueError(f"{key} 片段静音")
    gain = min(10**(target / 20) / rms, 0.63 / np.max(np.abs(x)))
    x *= gain
    pcm = np.rint(x * 32767).astype("<i2").tobytes()
    output = io.BytesIO()
    with wave.open(output, "wb") as w:
        w.setparams((x.shape[1], 2, RATE, len(x), "NONE", "NONE"))
        w.writeframes(pcm)
    blob = output.getvalue()
    return blob, {"start": start, "end": round(end, 7), "frames": len(x),
                  "gain_db": round(float(20*np.log10(gain)), 2),
                  "peak_db": round(float(20*np.log10(np.max(np.abs(x)))), 2),
                  "sha256": hashlib.sha256(blob).hexdigest()}


def _voice_source(name, path, pattern):
    files = [path] if path else list((ROOT / "main/player/Yasuo").rglob(pattern))
    for candidate in files:
        with candidate.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() == VOICE_HASHES[name]:
                return candidate
    raise SystemExit(f"缺少对应的中文视频或剪辑版本不符 {pattern}，未写入。")


def _decode(ffmpeg, path, start, duration):
    import numpy as np
    pcm = subprocess.check_output([ffmpeg, "-v", "error", "-nostdin", "-ss", str(start),
                                   "-i", str(path), "-t", str(duration), "-map", "0:a:0",
                                   "-ar", str(RATE), "-ac", "2", "-f", "s16le", "-"])
    return np.frombuffer(pcm, dtype="<i2").reshape(-1, 2)


def _render_cn(ffmpeg, inputs, rendered):
    groups = {}
    for source, path in inputs.items():
        offset, length = (3718, 297) if source == "multi" else (0, 112)
        data = _decode(ffmpeg, path, offset, length)
        for group, lines in VOICES.items():
            for index, (start, end, text, *override) in enumerate(lines, 1):
                if (override or ["multi"])[0] != source:
                    continue
                suffix = "" if index == 1 and group in {"death", "taunt", "laugh", "joke"} else f"_{index}"
                key = f"vo_{group}{suffix}"
                level = {"attack":-23, "dash":-22, "death":-21, "finish":-17, "storm":-18}.get(group, -20)
                spec = (start-offset, end-offset, level, 5, 40)
                audio, meta = _render(data, key, spec)
                meta.update(start=start, end=end, source=source, group=group, text=text,
                            label=VOICE_LABELS[group], language="zh_CN")
                if group in ("attack", "dash", "laugh", "death", "finish", "q", "storm"):
                    meta["transcription"] = "按听感音译或拟声"
                rendered[key] = audio, meta
                groups.setdefault(group, {})[index] = key
    return {k: [items[n] for n in sorted(items)] for k, items in groups.items()}


def _transcript(manifest):
    import csv
    lines = io.StringIO()
    writer = csv.writer(lines)
    writer.writerow(["文件", "场景", "文本", "来源", "开始秒", "结束秒", "说明"])
    for group, keys in manifest["voices"].items():
        for key in keys:
            meta = manifest["clips"][key]
            note = meta.get("transcription", "")
            if group in {"riven","yi","ninja"}:
                note = "专属互动，暂不触发"
            writer.writerow([key+".wav", meta["label"], meta["text"],
                             manifest["sources"][meta["source"]]["name"],meta["start"],meta["end"],note])
    return lines.getvalue().encode("utf-8-sig")


def run(argv) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--multi", type=Path, help="17 语种合集")
    parser.add_argument("--cn", type=Path, help="中文全部语音")
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args(argv)
    source = args.source or _source()
    with source.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if digest != SOURCE_HASH:
        parser.error("视频版本与切点清单不符，未写入。请核对本地文件或重新标定切点。")
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        from imageio_ffmpeg import get_ffmpeg_exe
        ffmpeg = get_ffmpeg_exe()
    inputs = {"multi": _voice_source("multi", args.multi, "*17 languages.mp4"),
              "cn": _voice_source("cn", args.cn, "*全部语音*.mp4")}
    raw = _decode(ffmpeg, source, 0, 366)
    rendered = {k: _render(raw, k, spec) for k, spec in CUTS.items()}
    groups = _render_cn(ffmpeg, inputs, rendered)
    manifest = {"voices": groups,
                "sources": {k: {"name": v.name, "sha256": VOICE_HASHES[k]} for k, v in inputs.items()},
                "source": source.name, "sha256": digest, "rate": RATE,
                "clips": {k: meta for k, (_, meta) in rendered.items()},
                "notes": {"shield": "官方讲解 74 秒处为旁白与游戏声单声道混音，沿用工程合成提示音。"}}
    if args.write:
        _write(OUT / ".gdignore", b"")
        for key, (data, _) in rendered.items():
            _write(OUT / (key + ".wav"), data)
        _write(OUT / "台词.csv", _transcript(manifest))
        _write(OUT / "audio.json", (json.dumps(manifest, ensure_ascii=False, indent=2)+"\n").encode("utf-8"))
    print("YASUO AUDIO", "WRITE" if args.write else "PREVIEW", len(rendered),
          "clips", sum(len(b) for b, _ in rendered.values()), "bytes", digest)
