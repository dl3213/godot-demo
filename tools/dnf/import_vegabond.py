"""流浪武士。按 CHR 序号和 SQR 子状态选择实际分支。只由转职导入器调用。"""
import re
from pathlib import Path

# 选取地面默认路线。五种念力武器、花舞首击的武器分支留给运行时选择。
ROUTES = {
    "dualweapon": list(range(514, 529)),
    "revolvingsword": [530, 531, 529],
    "threeside": [535, 532, 533],
    "inhalation": [536, 537, 538],
    "fivecircle": [541, 540, 539],
    "rapidstep": [542],
    "soarcut": [552, 551, 544, 546, 549],
    "earthpressure": [553],
    "nearblow": [554, 555, 556, 557],
    "overblowslash": [564, 565, 566],
    "coalban": [558, 560, 562],
    "fistofexplosion": [573, 572, 574],
    "blastsword": [568, 567, 571, 570, 569],
    "cometblade": [581, 582, 583, 584, 585, 575, 576, 578, 577, 579, 580],
    # 原脚本 0 段结束即待机，1～5 是独立分身，不接在角色本体之后。
    "fatalflower": [586],
    "bigjang": [601],
    "zweivoltageex": [593, 594, 595],
    "flowerbladedance": [602, 603, 604, 608, 606],
    "hermittriplestep": [612, 609, 610, 611, 613, 615],
    "moonlightslash": [620, 616, 617, 623, 621, 622, 618, 619],
}

# 身体动作、ATK 为同一 CHR 的两张独立表。圆舞斩实际使用 157。
ATTACKS = {
    **{i: i - 380 for i in range(514, 529)},
    529: 149, 531: 150, 535: 151, 532: 151, 533: 151, 537: 152, 538: 153,
    552: 156, 544: 154, 546: 155, 549: 155, 554: 157, 556: 157, 557: 157,
    564: 159, 566: 161, 567: 162, 570: 162, 569: 163,
    **{i: 170 for i in range(581, 586)}, 575: 169, 576: 165, 578: 167, 577: 166, 580: 168,
    **{i: 172 for i in range(586, 592)}, 603: 175, 604: 176, 606: 173, 608: 174, 615: 177,
    620: 179, 616: 180, 617: 181, 623: 182, 621: 183, 622: 184, 619: 185,
}

# 24381 的动作和 ATK。出生时间、弹道、行走轴偏移按现有独立对象系统工程映射。
OBJECTS = {
    533: [(16, 37, 0, 0)],
    542: [(18 + i, 39, 45 * i, 60 * i) for i in range(9)],
    553: [(27, 40, 0, 140)],
    556: [(28, 41, 0, 150)], 557: [(28, 41, 0, -150)],
    560: [(29, 42, i * 60, 50) for i in range(3)],
    562: [(29, 42, i * 60, 50) for i in range(3)],
    566: [(33, 43, 0, 0)],
    567: [(34, 45, 150, 206)], 569: [(34, 45, 0, 206)],
    574: [(36, 46, 0, 20)],
    586: [(37, 47, 200, 0)],
    593: [(39, 50, 80, 119)], 595: [(43, 50, 0, 100), (38, 49, 360, 100)],
    601: [(47, 51, 230, 0), (48, 52, 390, 200)],
    606: [(53, 56, 0, 0)],
}

VOICES = {530: "SW_REVOLVING_SWORD", 535: "SW_THREE_SIDE", 541: "SW_FIVE_CIRCLE",
          542: "SW_1ATK_02", 553: "SW_EARTH_PRESSURE", 554: "SW_NEAR_BLOW",
          567: "SW_BLAST_SWORD", 575: "SW_COMET_BLADE"}


def configure(read, archive, body, attack, objects, object_atk, voices):
    def values(path):
        return dict(archive.sections(read(path), "cp950"))

    table = values("character/swordman/atswordman.chr")
    record = values("passiveobject/changqing_atswordman/changqing_751675335_atswordmanex.obj")
    read("sqr/character/atswordman/po_changqing_atswordmanex.nut")
    names = [Path(v).stem.lower() for v in table["etc motion"]]
    plans = {}
    for slug, route in ROUTES.items():
        source = read(f"sqr/character/atswordman/2_vegabond/{slug}/{slug}.nut").decode("cp950", "replace")
        selected = {int(i) for i in re.findall(r"SetCurrentAnimation\((\d+)\)", source)}
        for i in route:
            if i not in selected and not (514 <= i <= 528 or 581 <= i <= 585):
                raise ValueError(f"{slug} 缺少子状态 {i}")
            if body + names[i] + ".ani" not in archive.index:
                raise ValueError("缺少角色动作 " + names[i])
            if i in VOICES and VOICES[i] not in source:
                raise ValueError("喊声变化 " + names[i])
        plans[slug] = " ".join(names[i] for i in route)
    for i, idx in ATTACKS.items():
        attack[names[i]] = Path(table["etc attack info"][idx]).stem.lower()
    for i, rows in OBJECTS.items():
        objects[names[i]] = [(record["etc motion"][idx].lower()[10:-4], at) for idx, _, at, _ in rows]
        object_atk[names[i]] = [Path(record["etc attack info"][idx]).stem.lower() for _, idx, _, _ in rows]
    voices.update({names[i]: cue for i, cue in VOICES.items()})
    return plans, {names[i]: i for route in ROUTES.values() for i in route}


def adapt(index, order, part, native):
    motion, _, _, dx = OBJECTS[index][order]
    part["offset_x"] = dx
    if motion == 29:
        part.update(motion_velocity=[1200, 0])
    elif motion == 47:
        part.update(motion_velocity=[1250, 0])
    elif motion == 37:
        part.update(hit_interval_ms=int(native["static_data"][1]), max_pulses=int(native["level_one"][3]))
    elif motion == 33:
        part.update(hit_reset_ms=[sum(f["delay"] for f in part["frames"][:i]) for i in (15, 17)])


def extra(index, source, tracks, layers):
    # 樱花劫的残影由脚本创建，不能只查身体 ALS。
    if index in (612, 609, 610, 611, 613, 615):
        roots = re.findall(r'"(character/swordman/effect/animation/athermittriplestep/[^"]+\.ani)"', source)
        selection = {612: (0, 3), 609: (3, 6), 610: (6, 9), 611: (9, 12), 613: (12, 14), 615: (14, 15)}
        lo, hi = selection[index]
        for path in roots[lo:hi]:
            layers.extend(tracks(path))
