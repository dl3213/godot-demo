"""暗殿骑士。按当前职业状态脚本、CHR 和 24381 的地下城分支构建轨道。"""
from pathlib import Path
import re

ROUTES = {
    "shadowlancer": [500, 501], "shadowbinding": [502], "shadowharvest": [498],
    "shadowhiding": [503, 504, 505], "scaffold": [497], "souldrain": [507], "buckshot": [],
    "shadowpuppet": [493, 494, 495, 496], "blackmirror": [492], "madness": [506],
    "congest": [472], "deadlycape": list(range(484, 492)), "destroyer": [481, 482, 483],
    "doomsday": list(range(473, 481)), "starfall": [471], "immolation": [468, 469, 470],
    "deusexray": [458, 459, 460], "jihad": [461, 462, 463, 464], "punishment": [466, 467],
}

# 对象相对施法者的位置、触发和计时是工程映射，攻击帧只读源 ANI。
OBJECTS = {
    501: [("atshadowlancer/05_shadow_sword", 0, 0, 0)],
    502: [("atshadowbinding/loop_shadowbinding_shadow", 2, 100, 0),
          ("atshadowbinding/drill_eff_03", 3, 580, 120)],
    498: [("atshadowharvest/startcircle_shadowharvest_magiccircle_normal", 4, 60, 100)],
    497: [("atscaffold/up_00", 11, 160, 110), ("atscaffold/boom_11", 12, 790, 110)],
    496: [("atshadowpuppet/puppetdash_shadowpuppet_puppet", 14, 0, 0),
          ("atshadowpuppet/object_shadowpuppet_finish_normal", 15, 160, 165)],
    492: [("atblackmirror/mirror%02d_start_09" % i, 17, 260 + i * 20, 250) for i in range(12)]
        + [("atblackmirror/mirror%02d_attack_05" % i, 18, 840 + i * 20, 250) for i in range(12)],
    506: [("atmadness/madness_explo_a", 16, 670, 150)],
    491: [("atdeadlycape/ex_exp_normal_0", 20, 0, 130)],
    483: [("atdestroyer/boom/boom_00_07", 22, 90 * i, x) for i, x in enumerate((400, 250, 100))],
    473: [("atdoomsday/beginningup_01", 25, 0, 200)],
    474: [("atdoomsday/domeloopup_01", 25, 0, 200)],
    480: [("atdoomsday/domeboom_06", 24, 0, 200)],
    471: [("atstarfall/rush_01", 26, 250, 0), ("atstarfall/floor", 27, 540, 200)],
    469: [("fx:atimmolation/cast222_05", 28, 0, 0)],
    470: [("atimmolation/boom_06", 30, 0, 0)],
    460: [("atdeusexray/finishfront_23", 32, 0, 150)],
    461: [("atjihad/jihad_magiccircleloop_a", 33, 240, 240)],
    464: [("atjihad/jihad_attack_sword", 34, 0, 240)],
    466: [("atpunishment/attack/atpunishment_attack_eff1", 35, 340, 250),
          ("atpunishment/attack/atpunishment_attack_eff2_1", 35, 1650, 250)],
    467: [("atpunishment/finish/atpunishment_finish_top_eff2_dodge", 36, 0, 250)],
}
VOICES = {500: "SW_SHADOW_LANCER", 502: "SW_SHADOW_BINDING", 493: "SW_SHADOW_PUPPET",
          492: "SW_BLACK_MIRROR", 506: "SW_MADNESS", 484: "SW_DEDLY_CAPE", 473: "SW_DOOMSDAY",
          458: "SW_EXRAY_01", 461: "SW_JIHAD", 467: "SW_PUNISHMENT_FIN"}
# 动作没有给出挥砍时点时，按本技能 audio.xml 事件关联动作段。
AUDIO = {501: "SHADOW_LANCER", 502: "SHADOW_BINDING", 498: "SHADOW_HARVEST",
         496: "SHADOW_PUPPET_DISAPPEAR", 507: "SOULDRAIN_CAST", 472: "BUFF_CONGESTION"}


def configure(read, archive, body, attack, objects, object_atk, voices, sounds):
    def values(path):
        return dict(archive.sections(read(path), "cp950"))

    table = values("character/swordman/atswordman.chr")
    record = values("passiveobject/changqing_atswordman/changqing_751675335_atswordmanex.obj")
    names = [Path(v).stem.lower() for v in table["etc motion"]]
    plans = {}
    for slug, route in ROUTES.items():
        source = read(f"sqr/character/atswordman/4_darktempler/{slug}/{slug}.nut").decode("cp950", "replace")
        selected = {int(i) for i in re.findall(r"SetCurrentAnimation\((\d+)\)", source)}
        for i in route:
            if i not in selected or body + names[i] + ".ani" not in archive.index:
                raise ValueError(f"{slug} 缺少子状态 {i}")
            if i in VOICES and VOICES[i] not in source:
                raise ValueError("喊声变化 " + names[i])
        plans[slug] = " ".join(names[i] for i in route)
    for i, idx in {473: 119, 474: 120, 475: 120, 476: 120, 480: 123, 484: 125, 507: 8,
                   **{i: 126 for i in range(485, 490)}}.items():
        attack[names[i]] = Path(table["etc attack info"][idx]).stem.lower()
    for i, rows in OBJECTS.items():
        objects[names[i]] = [(path, at) for path, _, at, _ in rows]
        object_atk[names[i]] = [Path(record["etc attack info"][idx]).stem.lower() for _, idx, _, _ in rows]
    voices.update({names[i]: v for i, v in VOICES.items()})
    sounds.update({names[i]: v for i, v in AUDIO.items()})
    return plans, {names[i]: i for route in ROUTES.values() for i in route}, record["etc attack info"]


def adapt(index, order, part, native):
    _, _, _, dx = OBJECTS[index][order]
    part["offset_x"] = dx
    if index == 501:
        part.update(motion_velocity=[400, 0], motion_ms=400)
    elif index == 496 and order == 0:
        part.update(motion_velocity=[1000, 0])
    elif index == 471 and order == 0:
        part.update(motion_velocity=[800, 0], motion_ms=250)
    elif index == 492:
        # 十二面镜构成同一阵，原点相同的重叠轨道只由一面镜驱动生成攻击。
        if 0 < order < 12:
            part["visual_only"] = True
    elif index == 466 and order == 1:
        part.update(hit_interval_ms=250, max_pulses=int(native["static_data"][2]))


def extra(index, root, tracks, layers):
    # 按 SQR 创建的附加层。持久对象的结束时点按阶段时钟映射。
    for path, at, dx in {
        507: [("atsouldrain/start_03", 0, 120), ("atsouldrain/loop_02", 780, 120),
              ("atsouldrain/end_03", 1380, 120)],
        502: [("atshadowbinding/casting_shadowbinding_shadow", 0, 0)],
        498: [("atshadowharvest/startcircle_shadowharvestrenewal_sword", 0, 100)],
        506: [("atmadness/madness_magiccircle", 0, 150)],
        458: [("atdeusexray/spherestart_06", 0, 220)],
        459: [("atdeusexray/sphereloop2_09", 0, 220)],
        461: [("atjihad/jihad_startmagiccircle_a", 0, 240)],
        463: [("atjihad/jihad_summon_a", 0, 240)],
    }.get(index, []):
        for track in tracks(root + path + ".ani", at):
            x, y = track.get("offset", [0, 0])
            track["offset"] = [x + dx, y]
            layers.append(track)
