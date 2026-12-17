"""剑魂增益的地下城参数和原生轨道。只由 dnf_tools.py 调用。"""
from import_job_commands import apply_command


def import_buffs(archive, read, tree, skills, timeline, report, sound, tracks, adaptations):
    prefix = "skill/swordman/"
    base = "character/swordman/effect/animation/"
    common = "common/commoneffect/animation/"
    read("character/swordman/swordman.chr")
    read("common/commoneffect/particle/overdrive_part.ptl")
    read(prefix+"guard.skl")
    for slug, width in (("autoguard", 2), ("overdrive", 4), ("flowmindpowerup", 3)):
        key = prefix+slug+".skl"
        if tree["skills"][key]["professions"] != [1]:
            raise ValueError("剑魂技能归属变化 "+key)
        fields = {}
        for tag, values in archive.sections(read(key), "cp950"):
            if tag in ("pvp", "death tower", "warroom"):
                break
            fields.setdefault(tag, values)
        levels = fields["level info"]
        if levels[0] != width or len(levels) < width+1:
            raise ValueError("技能列变化 "+key)
        data = dict(level_one=levels[1:1+width], static_data=fields.get("static data", []),
                    casting_ms=fields.get("casting time", [0])[0], maintain_mp=fields.get("maintain MP", [0])[0])
        entry = skills[key]
        entry.update(mp_cost=fields["consume MP"][0], cooldown=fields["cool time"][0]/1000.0,
                     effect=dict(native_timeline="res://main/player/GhostKnight_male/native_skill_effects.json"))
        events = []
        if slug == "flowmindpowerup":
            # 狂只能从流心起手/架势进入，Space 不进入全局指令表。
            entry.pop("command_seq", None)
            entry.update(animation=["flowmindstay"], command="流心动作中按 Space")
            folder = base+"flowmindpowerup/"
            node = dict(animations={"flowmindstay": tracks(folder+"charge_dodge.ani")},
                        complete=tracks(folder+"flash_dodge.ani"),
                        contact_animations={"flow": tracks(folder+"flow_mind_power_up_hit_effect.ani")},
                        dungeon=data)
        else:
            apply_command(entry, fields["command"])
            entry.update(animation=["basic_summon1","basic_summon2"])
            first = tracks(common+"buffchargeglow.ani")+tracks(common+"buffchargeparticle.ani")
            second = tracks(common+"buffstartglow.ani")+tracks(common+"buffstartparticle.ani")
            if slug == "autoguard":
                second += tracks(base+"autoguard_ldodge.ani")+tracks(base+"autoguard_none.ani")
                events = sound("AUTO_GUARD")
            else:
                second += tracks(common+"overdrive_part.ani")
                events = sound("SM_OVERDRIVE")+sound("BUFF_OVERDRIVE")
            node = dict(animations={"basic_summon1":first,"basic_summon2":second},
                        basic_runtime=dict(handler="buff", source=data, sword_buff=slug,
                           frame_audio={"basic_summon2":[dict(id=e,frame=0) for e in events]}))
        timeline["skills"][key] = node
        report[key] = dict(animations=entry["animation"], audio=events, dungeon=data)
    adaptations.append(dict(kind="swordsoul_buffs", note="复用男鬼召唤动作与流心架势；声画挂点及粒子单轨为工程映射。自动格挡和流心狂未定位独立施放人声。"))
