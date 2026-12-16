"""万剑归宗。第 246 号状态与原 24370 对象的动作、帧事件和命中反馈。"""
from pathlib import Path

KEY = "skill/swordman/swordman_handlingsword.skl"
ROOT = "passiveobject/script_sqr_nut_qq506807329/swordman/"
ANI = ROOT + "animation/handlingsword/handlingsword_"


def import_handling(archive, read, skills, timeline, report, import_body, bind_attack, attached, tracks, attack):
    def sections(path):
        result = {}
        for tag, vals in archive.sections(read(path), "cp950"):
            if tag == "pvp":
                break
            if vals:
                result.setdefault(tag, vals)
        return result

    folder = "sqr/character/swordman/handlingsword/"
    state = read(folder + "handlingsword.nut")
    read(folder + "ap_handlingsword_buff.nut")
    read(folder + "ap_handlingsword_control.nut")
    read("sqr/common_object/share_obj/swordman/setcustomdata.nut")
    obj = sections(ROOT+"qq506807329new_swordman_24370.obj")
    if b"SetCurrentAnimation(168)" not in state or b"24370" not in state:
        raise ValueError("万剑归宗状态脚本变化")
    src = sections(KEY)
    name = Path(sections("character/swordman/swordman.chr")["etc motion"][168]).stem.lower()
    if name != "handlingsword_srart_body":
        raise ValueError(name)
    body = import_body(name)
    skills[KEY].update(animation=[name], mp_cost=src["consume MP"][0], cooldown=src["cool time"][0]/1000,
                       effect=dict(native_timeline="res://main/player/GhostKnight_male/native_skill_effects.json"))
    def effect(ani, names):
        spec = attack(ANI+ani+".ani",0)
        spec["attacks"] = []
        for stem in names:
            file = "attackinfo/handlingsword"+stem+".atk"
            if file not in [s.lower() for s in obj["etc attack info"]]:
                raise ValueError(file)
            bind_attack(ROOT+file)
            spec["attacks"].append(dict(source=ROOT+file))
        for frame in spec["frames"]:
            if 10 in frame["flags"] or 1 in frame["flags"]:
                frame["reset_hit"] = True
            if len(names) == 3:
                for flag,index in ((2,1),(3,2)):
                    if flag in frame["flags"]:
                        frame.update(attack_index=index,reset_hit=True)
        return spec

    native = dict(animations={name:attached(body)},level_one=src["level info"][1:8],
                  standby=[tracks(ANI+"stand_sword_normal_"+c+".ani") for c in "abcde"],
                  flying=effect("flyingsword_eff_b",["shoot"]),
                  first=effect("finish_a_swordnormal_p",["finishfirst"]),
                  second=effect("finish_b_atkeff_a",["finishsecondstuck","finishsecondcut","finishsecondexplosion"]))
    timeline["skills"][KEY] = native
    report[KEY] = dict(body=body, obj=24370, script=folder+"handlingsword.nut")
