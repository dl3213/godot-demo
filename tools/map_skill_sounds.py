#!/usr/bin/env python3
"""?????? v2?.skl ??? -> ?? effect ?? ogg ?????

v2 ??:
1. ?? [active] ???????????/??/cancel ???????
2. ????: ? swordman_/atswordman_/gunner_ ???? ex/exp/at/vs ??
3. ??? ogg ?????
4. ?????

??: ?? assets/skills/{??}_skills.json ? sound ??
"""
import json
import os
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")

PROJ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAYER_DIR = os.path.join(PROJ, "main", "player")
# 角色: 目录名 → 文件名前缀（直接读写运行时 _skills.json）
CHARS_DIR = {
    "swordman": ("GhostKnight_male", "GhostKnight_male"),
    "atswordman": ("GhostKnight_female", "GhostKnight_female"),
    "atgunner": ("Gunner_female", "Gunner_female"),
}

SOUND_SRC = {
    "swordman": "C:/Workspace/4dev/godot/godot-demo/main/player/GhostKnight_male/sound/effect",   # 86幻境 sounds_char_swordman_effect.npk（375 个）
    "atswordman": "C:/Workspace/4dev/godot/godot-demo/main/player/GhostKnight_female/sound/effect",  # sounds_char_swordman_f_effect.npk
    "atgunner": "C:/Workspace/4dev/godot/godot-demo/main/player/Gunner_female/sound/effect",          # sounds_char_gunner_f_effect.npk
}

NO_SOUND_KEYWORDS = [
    "cancel", "mastery", "powerup", "tolerance", "criticalhit", "backattack",
    "defence", "attackup", "defense", "maxup", "regenerate", "regenrate",
    "fastequip", "mysticequip", "equip", "throwmastery", "jump", "durability",
    "statusup", "experienceup", "conversion", "dollmaking", "disjoint",
    "alchemy", "compound", "latent", "backstep", "quickstanding",
    "opendisjointshop", "latentability", "superarmor", "weaponcombo",
    "enchant", "throwitem", "physical", "magical", "element", "stuckup",
    "flowmindpowerup", "bleedingmastery", "overpace", "fullbody", "status",
    "evolve", "professional", "trace", "greed", "vintage", "oldfashioned",
    "scaffold", "rapidstep", "budclimb", "nearblow", "drawsword", "backstepcutter",
]

ALIASES = {
    "guard": "guard", "tripleslash": "tripleslash", "ghoststep": "ghostgate",
    "ghostrelease": "ghostgate", "normalwave": "wave", "releasewave": "wave",
    "icewave": "icewave", "firewave": "firewave", "sacrifice": "sacri",
    "khazan": "khazan", "saya": "saya", "bremen": "bremen",
    "upperslash": "upper", "bloodblast": "bloodblast", "hardattack": "hardattack",
    "darkfriendship": "dark", "tombstonerain": "tombstone",
    "whiteghostslash": "whiteghost", "illusionslash": "illusionslash",
    "momentaryslash": "momentary", "bloodsword": "bloodsword",
    "gorecross": "gorecross", "hitback": "hitback", "outragebreak": "outrage",
    "frenzy": "frenzy", "rapidmoveslash": "rapidmove", "bloodyrave": "bloodyrave",
    "bloodyvigorous": "bloody", "kalla": "kalla", "mindflash": "mindflash",
    "chargecrash": "chargecrash", "hopsmash": "hopsmash", "vaneslash": "vaneslash",
    "grabblastblood": "grabblast", "hundredsword": "hundredsword",
    "hellbenter": "hellbenter", "keiga": "keiga", "burster": "burster",
    "blache": "blache", "defaneblood": "defaneblood", "ashenfork": "ashenfork",
    "epidemicrasa": "epidemic", "bloodboom": "bloodboom",
    "slashofboom": "slashofboom", "handlingsword": "handling",
    "grandwave": "grandwave", "wavespinarea": "wavespin",
    "standalonewave": "standalone", "tombstoneswamp": "tombstone",
    "gigablade": "gigablade", "shadowbinding": "shadow", "shadowharvest": "shadow",
    "shadowhiding": "shadow", "shadowpuppet": "shadow", "snakeshadow": "snake",
    "souldrain": "souldrain", "innerblade": "innerblade",
    "illusionblade": "illusion", "bladesoul": "bladesoul",
    "blendingpain": "blending", "buckshot": "buckshot", "darkstrike": "dark",
    "devilslash": "devil", "excalibur": "excalibur", "halfmoon": "halfmoon",
    "moonlightslash": "moonlight", "mountaincrash": "mountaincrash",
    "shatteredglass": "shattered", "spinslash": "spin", "starfall": "starfall",
    "thunderslash": "thunder", "wildflower": "wildflower",
    "liftslash": "liftslash", "changesword": "change", "clawblade": "claw",
    "deadlycape": "deadlycape", "destroyer": "destroyer", "doomsday": "doomsday",
    "earthpressure": "earthpressure", "fivecircle": "fivecircle",
    "flowerbladedance": "flower", "gigaslash": "giga", "groupdance": "groupdance",
    "hermittriplestep": "hermit", "immolation": "immolation", "jihad": "jihad",
    "laevateinn": "laevateinn", "magicswordshoot": "magicsword",
    "overblowslash": "overblow", "punishment": "punishment", "ragnarok": "ragnarok",
    "shadowlancer": "shadowlance", "showdown": "showdown", "soarcut": "soarcut",
    "splitdemonsword": "splitdemon", "ultimateblade": "ultimate",
    "vespers": "vespers", "weaponcombo": "weaponcombo", "whipswordbal": "whip",
    "wildwhip": "wildwhip", "drawsword": "drawsword",
}


def norm(name: str) -> str:
    n = name.lower()
    for pfx in ["swordman_", "atswordman_", "atgunner_", "gunner_"]:
        if n.startswith(pfx):
            n = n[len(pfx):]
            break
    n = re.sub(r"(ex|exp|vs)\d*$", "", n)
    n = re.sub(r"[\s_\-.]", "", n)
    return n


def match_sound(skl_name: str, ogg_names: list, aliases: dict):
    base = os.path.basename(skl_name).replace(".skl", "")
    n = norm(base)
    if not n:
        return None
    for ogg in ogg_names:
        on = norm(ogg.split("/")[-1])
        if on.startswith(n) and len(on) > len(n):
            return ogg.split("/")[-1]
    if n in aliases:
        alias = aliases[n]
        for ogg in ogg_names:
            on = norm(ogg.split("/")[-1])
            if on.startswith(alias) and len(on) > len(alias):
                return ogg.split("/")[-1]
    for ogg in ogg_names:
        on = norm(ogg.split("/")[-1])
        if n and n in on and len(on) > len(n):
            return ogg.split("/")[-1]
    return None


def main():
    for char, (char_dir, char_name) in CHARS_DIR.items():
        json_path = os.path.join(PLAYER_DIR, char_dir, char_name + "_skills.json")
        d = json.load(open(json_path, encoding="utf-8"))
        src = SOUND_SRC[char]
        if not os.path.isdir(src):
            print("?? %s ???????: %s" % (char, src))
            continue
        ogg_names = sorted(f for f in os.listdir(src) if f.endswith(".ogg"))
        print("=== %s: %d ? effect ogg ===" % (char, len(ogg_names)))

        active_total = 0
        matched = 0
        nomatch = []
        for k, v in d.items():
            v["sound"] = None
            if v.get("type") != "[active]":
                continue
            active_total += 1
            base = os.path.basename(k).lower()
            if any(kw in base for kw in NO_SOUND_KEYWORDS):
                continue
            sound = match_sound(k, ogg_names, ALIASES)
            v["sound"] = sound
            if sound:
                matched += 1
            else:
                nomatch.append(k)

        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False, indent=1)
        print("  active %d ?, ?? %d, ??? %d" % (active_total, matched, len(nomatch)))
        if nomatch:
            print("  ?????: %s" % nomatch[:15])


if __name__ == "__main__":
    main()
