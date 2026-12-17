"""女鬼剑地下城转职技能。只经 dnf_tools.py 调用，不复制 NPK，不改基础技能和其他转职。"""
import argparse
import hashlib
import json
import posixpath
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from functools import lru_cache

ROLE = "GhostKnight_female"
BODY = "character/swordman/atanimation/"
FX = "character/swordman/effect/animation/"
OBJ = "passiveobject/changqing_atswordman/animation/"
TRANSFORM = FX + "atragnarok/transformation/rtransformation_body.ani"

# 工程映射：由职业树选技能，按阶段排动作。分支不能按目录排序后全部串播。
# 帝国剑术保留运行时按武器筛选，已接三项的原有轨道和喊声仍按动画名保留。
PLANS = {
    1: {
        "overdrive": "overdrive_on_body",
        "jackcatch": "jackcatchcast jackcatch_light jackcatch_fire jackcatch_ice jackcatch_dark jackcatch_finish",
        "weaponcombo": None,
        "timeslash": "timeslashstart timeslashcharge timeslashslash timeslashexp",
        "atspeedslash": "speedslash",
        "upperslash": "upperslash1 upperslash2",
        "thunderslash": "thunderslash1 thunderslashdash2 thunderslashground3 thunderslashjump2 thunderslashair3 thunderslash_air_finish_body",
        "devilslash": "devilslashcharge1 devilslashcharge2 devilslashdash devilslashmultiattack devilslash3degree",
        "breaksworddance": "breaksworddance_cast " + " ".join("breaksworddance_attack%d" % i for i in range(1, 8)) + " breaksworddance_finishattack",
        "excalibur": "excalibur1 excalibur2 excalibur3",
        "illusionblade": "illusionblade illusionblade2",
        "autoguard": "autoguardcast1 autoguardcast2",
        "magicswordshoot": "magicswordshot_fire_start magicswordshot_fire_loop magicswordshot_fire_shoot",
        "changesword": "changesword changeswordfire",
        "halfmoon": "halfmoon1 halfmoon2 halfmoon3",
        "laevateinn": "atlaevateinn",
        "dragonupex": "dragonupexcasting dragonupexdash dragonupexcutting",
        "atflash": "flash1 flash2",
        "counterslash": "counterslash",
    },
    3: {
        "atfrenzy": "frenzycast frenzy",
        "gigablade": "gigabladecast gigabladeslash gigabladegate gigabladedash gigabladefinish gigabladereturnsword gigabladepowerslash",
        "splitdemonsword": "splitdemonsword_body",
        "snakedance": "snakedance1 snakedance2 snakedance3",
        "wildwhip": "wildwhip1 wildwhip2 wildwhip3",
        "phnom": "phnomcast phnomkelkus phnomdaimus phnomexplosion",
        "blooddemonsword": "blooddemonswordcast_body blooddemonswordhit_body",
        "whipswordbal": "whipswordbal1",
        "groupdance": "groupdance",
        "clawblade": "clawblade1 clawblade2 clawblade3 clawbladeendattack_body",
        "pikesword": "pikesword pikesworddrag",
        "blooddance": "blooddancestart blooddanceloop blooddancefinish",
        "ragnarok": "rtransformation_body",
        "ultimateblade": "ultimateblade_start_grab ultimateblade_start_pull ultimateblade_basic_attack01 ultimateblade_basic_attack02 ultimateblade_basic_attack03 ultimateblade_basic_attack04 ultimateblade_finish",
        "gigaslash": "gigaslashready gigaslashstart gigaslashblow",
        "darkstrike": "darkstrikejump darkstrikeflying darkstrikeattack darkstrikelandattak_body darkstrikelanding",
    },
    5: {
        "daybreak": "daybreakstartbody_body daybreakmovebody_body daybreakattack_body daybreakend_body",
        "lastorder": "lastordercast_body lastorderattack_body",
        "trace": "trace_body",
        "blackout": "blackoutstart_body blackoutjump_body blackoutattacka1_body blackoutattacka2_body",
        "shatteredglass": "shatteredglassready_body shatteredglassattack_body",
        "shakerblast": "shakerblast_ready_body shakerblast_attack1_body shakerblast_attack1endbody_body shakerblast_attack2_body",
        "hangover": "hangoverstart_body hangoverhang_body hangoverfall_body hangoverattack_body hangover_end_body",
        "overpace": "overpaceattack1_body overpaceattack2_body overpaceattack3_body",
        "bullseye": "bullseyeattack1_body bullseyeattack2_body",
        "doubleshot": "doubleshot_body",
        "deepdusk": "deepduskbody_body",
        "blendingpain": "blendingpainattack01_body blendingpainattack02_body",
        "nightfall": "nightfallreadybody_body nightfallattack_body",
        "rustynail": "rustynailready_body rustynailstart_body rustynaildash_body rustnailattack_body",
        "sliceimpact": "sliceimpactcast_body sliceimpactmove_body sliceimpactattack_body",
        "showdown": "showdown1st_body showdown2st_body showdown3st_body",
        "wildflower": "wildflowercast_body wildflowerstart_body wildflowerend_body wildflowerendb_body",
        "dangeroushook": "dangeroushookattack01_body dangeroushookattack02_body",
        "straightshot": "straightshotcast_body straightshotattack_body",
        "catharsis": "catharsisdashattack_body catharsisattack01_body catharsisjumpfly_body catharsisjumpflydown_body catharsisattack02_body",
    },
}
BUFFS = {"overdrive", "autoguard", "changesword", "atfrenzy", "trace"}

# ALS 以外由脚本添加的图层，挂接时刻为工程映射。每层继续展开自身 ALS。
LAYERS = {
    **{"jackcatch_" + element: f"atjackcatch/moveattack_{element}_move_{element}1"
       for element in ("light", "fire", "ice", "dark")},
    "autoguardcast2": "atautoguard/autoguard_eff",
    "trace_body": "attrace/tracebottom_02 attrace/tracefront_00",
    "shatteredglassattack_body": "atshatteredglass/shatteredglassattack_02 atshatteredglass/shatteredglassdust_01",
    "lastorderattack_body": "atlastorder/attackback_dust atlastorder/attackfront_01",
    "bullseyeattack1_body": "atbullseye/attack1/attack1bottom_00 atbullseye/attack1/attack1front_00",
    "bullseyeattack2_body": "atbullseye/attack2/attack2back_00 atbullseye/attack2/attack2bottom_00 atbullseye/attack2/attack2front_00",
    "straightshotattack_body": "atstraightshot/attack/straightshotattackbottom_00 atstraightshot/attack/straightshotattackfront_06",
    "sliceimpactcast_body": "atsliceimpact/castsmoke_00",
    "rustnailattack_body": "atrustynail/attack/attackfront_08 atrustynail/attack/attackfloor_00",
    "nightfallreadybody_body": "atnightfall/nightfallreadyline_00",
    "deepduskbody_body": "atdeepdusk/fronta_00 atdeepdusk/frontb_04",
    "wildflowerstart_body": "atwildflower/start_dustback_00",
    "shakerblast_attack1_body": "atshakerblast/attack1/attack1_back_00",
    "overpaceattack1_body": "atoverpace/attack1/attacksmoke_00",
    "overpaceattack2_body": "atoverpace/attack2/attackbottom_00",
    "overpaceattack3_body": "atoverpace/attack3/attackhitfront_00",
    "showdown1st_body": "atshowdown/1st/showdown1stwirefront_00",
    "showdown2st_body": "atshowdown/2st/showdown2stwirefront_00",
    "showdown3st_body": "atshowdown/3st/showdown3stfront_00 atshowdown/3st/showdown3stback_00",
    "catharsisdashattack_body": "atcatharsis/dashattack/catharsisdashattackeffect",
    "daybreakstartbody_body": "atdaybreak/daybreakstartfront_02",
    "daybreakattack_body": "atdaybreak/daybreakattackbottom_00",
    "blooddemonswordcast_body": "atblooddemonsword/daimus/daimuscast_body",
    "blooddemonswordhit_body": "atblooddemonsword/daimus/daimushit_body atblooddemonsword/hitfront_07",
}

# 对象使用自身 ANI 的命中窗和图层。出生帧、位置与分段间隔属工程映射。
OBJECTS = {
    "deepduskbody_body": [("atdeepdusk/frontb_02", 90)],
    "sliceimpactattack_body": [("atsliceimpact/attackhit_01", 0)],
    "hangoverattack_body": [("athangover/attack_mainslash_00", 0)],
    "blendingpainattack02_body": [("atblendingpain/tornado_01", 0)],
    "dangeroushookattack02_body": [("atdangeroushook/dangeroushookattack02front_02", 0)],
    "shakerblast_attack2_body": [("atshakerblast/attack2_front_00", 0)],
    "nightfallattack_body": [("atnightfall/slashloop_01", 0)],
    "catharsisattack02_body": [("atcatharsis/tonado/tonadofront_04", 0)],
    "wildflowerstart_body": [("atwildflower/attackslash_00", 0)],
    "overpaceattack3_body": [("overpaceattack3/overpaceattack3_06", 0)],
    "gigaslashblow": [("atgigaslash/atgigaslash_blow_ground_crack03", 0)],
    "phnomexplosion": [("atphnom/finish_phnomexplosion", 0)],
    "ultimateblade_finish": [("atultimateblade/finishdowneffect_dustf02", 0)],
    "illusionblade": [("atillusionblade/illusion_attack%d" % i, 140 * i) for i in range(1, 4)],
    "timeslashexp": [("attimeslash/attimeslashattackbox", 0)],
    "halfmoon2": [("body:halfmoon2_obj", 0)],
    "devilslashmultiattack": [("atdevilslash/devilslashmultiattack", 0)],
    "devilslash3degree": [("fx:atdevilslash/nothing/finish_normal", 0)],
    "atlaevateinn": [("atlaevateinn/slash_16", 1600)],
    "breaksworddance_finishattack": [("atbreaksworddance/finish/atbreaksworddance_finish_boom_7", 120)],
    "magicswordshot_fire_shoot": [("atmagicswordshoot/fire/magicswordshot_explosion_fire", 180)],
    **{"breaksworddance_attack%d" % i: [("atbreaksworddance/explosion/atbreaksworddance_boom_mu", 90)] for i in range(1, 8)},
}

# 未在身体 ANI 内触发的专属语音。保留原随机组，禁止用普通喊声填缺。
VOICES = {
    "darkstrikejump": "R_SW_LIFTSLASH", "dragonupexcasting": "SW_SPOUT",
    "nightfallattack_body": "SW_NIGHTFALL_02_A", "lastordercast_body": "SW_LASTORDER_01_A", "lastorderattack_body": "SW_LASTORDER_02_A",
    "shatteredglassready_body": "RG_SW_SHATTEREDGLASS_01", "deepduskbody_body": "R_SW_DEEPDUSK",
    "hangoverstart_body": "SW_HANGOVER_01", "hangoverattack_body": "R_SW_HANGOVER_02",
    "dangeroushookattack01_body": "R_SW_DANGEROUSHOOK", "blendingpainattack01_body": "RG_SW_BLENDING_PAIN",
    "wildflowercast_body": "SW_WILDFLOWER_02_A", "wildflowerend_body": "R_SW_WILDFLOWER_TP",
    "catharsisdashattack_body": "SW_CATHARSIS_01_A", "catharsisattack01_body": "SW_CATHARSIS_02_B", "nightfallreadybody_body": "SW_NIGHTFALL_01_A",
    "snakedance1": "SW_SNAKEDANCE_01", "snakedance2": "SW_SNAKEDANCE_02", "snakedance3": "SW_SNAKEDANCE_03",
    "clawblade1": "SW_CLAWBLADE", "pikesword": "SW_PIKESWORD", "blooddancestart": "SW_BLOODDANCE_01",
    "whipswordbal1": "SW_WHIPSWORDBAL", "gigaslashstart": "SW_GIGASLASH", "rtransformation_body": "SW_RAGNAROK_01",
    "excalibur1": "SW_EXCALIBUR", "thunderslash1": "SW_THUNDERSLASH", "atlaevateinn": "SW_LAEVATEINN",
    "changeswordfire": "R_SW_CHANGESWORD", "magicswordshot_fire_start": "SW_SWORDSHOOT_01",
    "magicswordshot_fire_shoot": "SW_SWORDSHOOT_02",
}

STAGE_SOUNDS = {
    "gigabladeslash": "GIGA_SWORD",
    "shakerblast_attack1_body": "SHAKER_BLAST_SWIRL", "shakerblast_attack2_body": "SHAKER_BLAST_SLASH",
    "doubleshot_body": "DOUBLESHOT", "showdown1st_body": "SHOWDOWN",
    "showdown2st_body": "SHOWDOWN_SWISH_01", "showdown3st_body": "SHOWDOWN_SWISH_02",
    "frenzycast": "FRENZY_CAST", "dragonupexcasting": "SPOUT_CAST", "dragonupexcutting": "SPOUT_ATK",
    "autoguardcast2": "GUARD_SWD", "counterslash": "GUARD_SWD",
}


# 身体阶段与攻击定义常常不同名，按 CHR 表中的原名关联。阶段挂接为工程映射。
ATK = "character/swordman/atattackinfo/"
PO_ATK = "passiveobject/changqing_atswordman/attackinfo/"
BODY_ATK = {
    "clawblade2": "clawblade1", "blooddanceloop": "blooddance1_1",
    "flash2": "flash1", "thunderslash1": "thrunderslash1", "thunderslashair3": "thrunderslash2",
    "thunderslash_air_finish_body": "thrunderslash2", "thunderslashground3": "thrunderslash2",
    "magicswordshot_fire_loop": "magicswordshootchargefire", "splitdemonsword_body": "splitdemonsword_pull",
    "phnomkelkus": "phnom1kelkus", "phnomdaimus": "phnom2daimus", "phnomexplosion": "phnom3explosion",
    "blooddancefinish": "blooddance2",
    "ultimateblade_start_grab": "ultimatebladestart", "clawbladeendattack_body": "clawblade4",
    "wildwhip2": "wildwhip2", "darkstrikelandattak_body": "darkstrike", "darkstrikeattack": "darkstrikeair",
    "doubleshot_body": "bladedoubleshot", "rustnailattack_body": "rustynailslash",
    "blendingpainattack01_body": "blendingpain1", "blendingpainattack02_body": "blendingpain2",
    "nightfallattack_body": "nightfall_knockback", "showdown1st_body": "showdownwireattack",
    "showdown3st_body": "showdownfinish", "catharsisattack02_body": "catharsisslashattack",
    "blackoutjump_body": "blackout_trygrab", "shakerblast_attack1_body": "shakerblastturnattack",
    "daybreakend_body": "daybreakattack", "wildflowerstart_body": "wildflowerslashattack",
    "wildflowerstart2_body": "wildflowerslashattack", "wildflowerend_body": "wildflowerfinishattack",
    "bullseyeattack1_body": "bullseye_leap", "bullseyeattack2_body": "bullseye_land",
}
for group, model, suffix, count in (("shortsword", "short", "", 4), ("heavy", "heavy", "_body", 2),
                                     ("katana", "blade", "_body", 3), ("club", "blunt", "_body", 3)):
    for index in range(1, count + 1):
        BODY_ATK[f"weaponcombo{group}{index}{suffix}"] = f"weaponcombo{model}0{index}"
        BODY_ATK[f"weaponcombo{group}{index}{suffix}_magic"] = f"weaponcombo{model}0{index}"

# 对象同一时刻锁定原始 ATK、武器和命中音，不能在收招后读取下一招的反馈。
OBJECT_ATK = {
    "illusionblade": ["atillusionblade1", "atillusionblade2", "atillusionblade3"],
    "magicswordshot_fire_shoot": ["atmagicswordshootfireexp"],
    "timeslashslash": ["attimeslash"] * 3, "timeslashexp": ["attimeslashexplosion"],
    "devilslashmultiattack": ["atsiryun"], "devilslash3degree": ["atdevilslashsub"],
    "halfmoon2": ["body:halfmoon"], "atlaevateinn": ["body:laevateinn"],
    "breaksworddance_finishattack": ["atbreaksworddancefinishexplosion"],
    **{"breaksworddance_attack%d" % i: ["atbreaksworddanceexplosionnone"] for i in range(1, 8)},
    "ultimateblade_finish": ["atultimatebladefinishexp"], "gigaslashblow": ["atgigaslash"],
    "phnomexplosion": ["atphnomexplosion"],
    "blendingpainattack02_body": ["atblendingpaintornado"], "nightfallattack_body": ["atwildflowerslash"],
    "shakerblast_attack2_body": ["shakerblastfinish"], "catharsisattack02_body": ["atcatharsistornadoattack"],
    "wildflowerstart_body": ["atwildflowerslash"], "overpaceattack3_body": ["overpaceattack3"],
    "deepduskbody_body": ["atdeepdusk"], "sliceimpactattack_body": ["atsliceimpactattack"],
    "hangoverattack_body": ["athangoversubattack"], "dangeroushookattack02_body": ["dangerousslashdownattack"],
}

# 魔剑降临和飓风魔剑的属性由运行时择一。各属性的变体必须通过同一批素材校验。
for element, label in (("ice", "frozen"), ("light", "light"), ("dark", "shadow")):
    PLANS[1]["changesword"] += " changesword" + element
    prefix = "magicswordshot_" + element
    PLANS[1]["magicswordshoot"] += " " + " ".join(prefix + suffix for suffix in ("_start", "_loop", "_shoot"))
    BODY_ATK[prefix + "_loop"] = "magicswordshootcharge" + element
    OBJECTS[prefix + "_shoot"] = [(f"atmagicswordshoot/{element}/magicswordshot_explosion_{label}", 180)]
    OBJECT_ATK[prefix + "_shoot"] = ["atmagicswordshoot" + element + "exp"]
    VOICES["changesword" + element] = VOICES["changeswordfire"]
    VOICES[prefix + "_start"] = VOICES["magicswordshot_fire_start"]
    VOICES[prefix + "_shoot"] = VOICES["magicswordshot_fire_shoot"]


# 逐条试听神迹新生原包确认的召唤角色台词。只改混音通道，不换包、帧号或说话人。
SUMMON_VOICE_SHA256 = {
    "DAIMUS_FRENZY": "8ef90bfc2b8090c19c472dace4ddcb35396d529fe463572f911f0c16becf7632",
    "PHNOM_CALL": "96191dd4aa490d0f3934352f1ced700fac7c4ffe9b2a4521c7e436e92621f7a6",
    "DAIMUS_RAGNAROK_01": "6732792f75c37c836ca5706af3e24193b97d745c16d7589d45633ce4aee6f902",
    "DAIMUS_RAGNAROK_02": "244380a7bec8d93d15724be6c7e1576b139580d9253f4f50b37324e44b8b0764",
    "DAIMUS_RAGNAROK_03": "290b4c1cb59176f32265bbab51a64f39db505b4323e3b90ee4d11dabb6a82559",
    "DAIMUS_RAGNAROK_04": "760fd2919128b7832615f4243782bfe3f8fdcde5e55e163700d1a69503e9138f",
}
PINNED_EVENTS = {"BLOODDANCE_LOOP", "WILDWHIP_SPIRAL_LOOP", "R_WHIPSWORD_HIT", *SUMMON_VOICE_SHA256}


def pack_entries(path):
    key = (b'puchikon@neople dungeon and fighter ' + b'DNF' * 100)[:256]
    with path.open("rb") as stream:
        header = stream.read(20)
        if header[:16] != b"NeoplePack_Bill\0":
            return
        for _ in range(int.from_bytes(header[16:], "little")):
            entry = stream.read(264)
            if len(entry) < 264:
                break
            name = bytes(a ^ b for a, b in zip(entry[8:], key)).split(b"\0")[0].decode("cp949", "replace").lower()
            yield name, int.from_bytes(entry[:4], "little"), int.from_bytes(entry[4:8], "little")


def pack_files(path):
    return (name for name, _, _ in pack_entries(path))


def run(argv, api, role=ROLE, sword_buffs=False):
    # 两个女职业共用 PVF/ALS、NPK 校验和回写，职业分支只提供动作、对象与事件。
    gunner = role == "Gunner_female"
    handling = role == "GhostKnight_male"
    character = "gunner" if gunner else "swordman"
    body_dir = f"character/{character}/atanimation/"
    if handling:
        body_dir = "character/swordman/animation/"
    voice_dir = "sounds/char/" + character + ("_m" if handling else "_f")
    if sword_buffs:
        voice_dir = "sounds/char/swordman"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args(argv)
    root = Path(api["PROJ_ROOT"])
    folder = root / "main/player" / role
    config = root / "config/skill_asset_source.json"
    audio = root / "config/dnf_audio_map.json"
    body = folder / (role + ".json")
    catalog = folder / (role + "_skills.json")
    effects = folder / "native_skill_effects.json"
    weapon = folder / (role + "_weapon_attack_boxes.json")
    manifest = folder / "native_job_skills.manifest.json"
    if handling:
        manifest = folder / "native_handling_sword.manifest.json"
    if sword_buffs:
        manifest = folder / "native_swordsoul_buffs.manifest.json"
    feedback = root / "config/dnf_hit_feedback.json"
    feedback_text = feedback.read_text(encoding="utf-8-sig")
    feedback_data = json.loads(feedback_text)
    bindings = feedback_data["roles"][role]["aliases"]
    from import_hit_feedback import read_attack_feedback
    files = (body, catalog, effects, weapon, audio, config)
    original = {f: f.read_text(encoding="utf-8-sig") for f in files}
    char, skills, timeline, weapons, sounds, cfg = (json.loads(original[f]) for f in files)
    tree = json.loads((folder / (role + "_skill_tree.json")).read_text(encoding="utf-8-sig"))
    client = Path(cfg["client_root"]).resolve()
    if cfg["npk_source"] != "client" or client != Path("C:/Workspace/game/神迹新生/客户端20260316/DNF").resolve():
        raise ValueError("仅接受当前神迹新生客户端")
    importer = api["ImportChrAttributesTool"]
    archive = importer.Archive(client / "Script.pvf")
    xml = ET.parse(client / "audio.xml").getroot()
    nodes = {e.get("ID"): e for e in xml.iter() if e.get("ID")}
    sound_files = {name for pack in (client / "SoundPacks").glob(f"sounds_char_{character}_f*.npk")
                   for name in pack_files(pack)}
    ids, images, hashes, issues, report = set(), set(), {}, set(), {}
    confirmed_voices = {}
    adaptations = []
    # 仅去除 XML ID 首尾空白。拼写不同、同名歧义都不合并。
    for ident, node in list(nodes.items()):
        key = ident.strip()
        if key != ident and key not in nodes and sum(n.strip() == key for n in nodes) == 1:
            nodes[key] = node
    # 这条 ANI 丢失了全部目录分隔符，仅在本客户端指定补丁里核对完整路径。
    dust_ani = FX + "atdarkstrike/slash_floor_dust.ani"
    dust_img = "sprite/character/swordman/effect/atdarkstrike/floor_dust.img"
    dust_pack = "! 女鬼剑士技能补丁.NPK"
    dust_file = client / "ImagePacks2" / dust_pack
    dust_available = (dust_pack in cfg["img_packs"].get(role, []) and dust_file.is_file()
                      and dust_img in pack_files(dust_file))
    final_ani = OBJ + "atragnarok/fianl/ratkc_00.ani"
    final_life = 0
    models = weapons["normal_collision"]["weapon_item"]
    equipped_models = [] if handling else sorted({m for group in models.values() for m in group})
    weapon_index, weapon_audit = {}, {}
    for path in archive.index:
        if path.startswith(f"equipment/character/{character}/weapon/") and path.endswith(".ani"):
            model, clip = path.split("/")[-2:]
            if model in equipped_models:
                weapon_index.setdefault((model, clip), []).append(path)
    clips = char["anim_clips"]
    aliases = []
    parse = api["ParseAniTool"].parse_ani

    def read(path):
        data = archive.read(path)
        hashes[path] = hashlib.sha256(data).hexdigest()
        return data

    @lru_cache(maxsize=512)
    def frames(path):
        data = read(path)
        fs = parse(data)[1]
        if len(fs) != int.from_bytes(data[:2], "little"):
            raise ValueError("ANI 帧不完整 " + path)
        return fs

    def audio_events(ident, weight=1.0, seen=()):
        if ident in seen:
            raise ValueError("循环声音 " + ident)
        node = nodes.get(ident)
        if node is None:
            issues.add("audio.xml:" + ident)
            return []
        if node.get("ID") != ident:
            record = dict(kind="audio_id", source=node.get("ID"), resolved=ident)
            if record not in adaptations:
                adaptations.append(record)
        if node.tag == "RANDOM":
            result = []
            for item in node:
                w = weight * float(item.get("PROB", 1))
                if item.get("TAG"):
                    result.extend(audio_events(item.get("TAG"), w, seen + (ident,)))
                else:
                    result.append(dict(file="", weight=w, silent=True, channel="voice"))
            return result
        path = node.get("FILE", "").replace("\\", "/").lower()
        if not path:
            issues.add("无声音路径:" + ident)
            return []
        event = dict(file=posixpath.basename(path), weight=weight,
                     channel="voice" if posixpath.dirname(path) == voice_dir else "sfx")
        if ident in SUMMON_VOICE_SHA256:
            pack = "sounds_char_swordman_f_effect.npk"
            source = client / "SoundPacks" / pack
            matches = [(offset, size) for name, offset, size in pack_entries(source) if name == path]
            if len(matches) != 1:
                raise ValueError("需复核召唤角色语音来源 " + path)
            offset, size = matches[0]
            with source.open("rb") as stream:
                stream.seek(offset)
                digest = hashlib.sha256(stream.read(size)).hexdigest()
            if digest != SUMMON_VOICE_SHA256[ident]:
                raise ValueError("台词内容已变化，需重新试听 " + path)
            confirmed_voices[ident] = dict(pack=pack, path=path, sha256=digest)
            event.update(channel="voice", npk=pack)
        elif not sword_buffs and path.startswith(voice_dir + "/") and ident not in PINNED_EVENTS and not PINNED_EVENTS.intersection(seen):
            if path not in sound_files:
                issues.add("声音包:" + path)
                return []
        else:
            pack = posixpath.dirname(path).replace("/", "_") + ".npk"
            if not (client / "SoundPacks" / pack).is_file() or path not in pack_files(client / "SoundPacks" / pack):
                issues.add("声音包:" + path)
                return []
            event["npk"] = pack
        return [event]

    @lru_cache(None)
    def sound(ident):
        if not ident:
            return []
        events = audio_events(ident)
        if not events:
            return []
        ids.add(ident)
        if sounds["events"].get(ident, events) != events and ident in sounds["events"]:
            # 同名共享 ID 不覆盖现有职业的映射。
            if {e.get("file", "") for e in sounds["events"][ident]} != {e.get("file", "") for e in events}:
                issues.add("共享声音差异:" + ident)
        if ident in PINNED_EVENTS:
            # 循环声、已核对的命中声和召唤台词按完整包名取流。
            sounds["events"][ident] = events
        sounds["events"].setdefault(ident, events)
        sounds["sounds"].setdefault(ident, [x["file"] for x in events if x["file"]])
        return [ident]

    def attached(path, start=0, stack=(), clock=None):
        als = path + ".als"
        if als not in archive.index:
            return []
        sections = archive.sections(read(als), "cp950")
        names = {v[1].lower(): posixpath.normpath(posixpath.join(posixpath.dirname(path), v[0].lower().replace("\\", "/")))
                 for tag, v in sections if tag == "use animation"}
        fs = frames(clock or path)
        result = []
        for tag, values in sections:
            if tag not in ("add", "none effect add", "create draw only object", "create draw only object follow parent"):
                continue
            dx = dy = dz = 0
            if tag.startswith("create draw"):
                frame, ref, dx, dy, dz = values[:5]
                layer = 10000
            else:
                frame, layer, ref = values[:3]
            if frame < 0:
                continue
            if frame < len(fs):
                at = start + sum(delay(f) for f in fs[:frame])
            elif path == final_ani and [f["delay"] for f in fs] == [48, 48] and frame * 48 < final_life:
                # 工程映射：终结的 2 帧攻击盒只维持 96ms，8 条越界 ALS 按原帧间隔投影到独立特效时钟。
                at = start + frame * 48
            else:
                issues.add("ALS:" + als + ":" + str(values))
                continue
            if ref.lower() not in names:
                issues.add("ALS:" + als + ":" + str(values))
                continue
            if frame >= len(fs):
                adaptations.append(dict(kind="als_clock", source=als, add=values, start_ms=at - start,
                                        child=names[ref.lower()], life_ms=final_life))
            for child in tracks(names[ref.lower()], at, layer, stack + (path,)):
                x, y = child.get("offset", [0, 0])
                if dx or dy or dz:
                    child["offset"] = [x + dx, y + dy - dz]
                child.setdefault("binding", dict(file=als, frame=frame, tag=tag))
                result.append(child)
        return result

    def delay(f):
        # 控制帧等状态切换，普通连播放映射为有限停留。源 DELAY 仍在身体数据中保留。
        value = max(1, int(f["delay"] or 1))
        return 180 if value >= 3000 else value

    def tracks(path, at=0, layer=10000, stack=()):
        if path == FX + "effect/animation/athermittriplestep/cast_effect.ani" and path not in archive.index:
            # 此处原 ALS 多拼了一层 effect/animation。SQR 中有同一特效的完整引用。
            resolved = FX + "athermittriplestep/cast_effect.ani"
            if resolved in archive.index and resolved.encode() in read("sqr/character/atswordman/2_vegabond/hermittriplestep/hermittriplestep.nut"):
                adaptations.append(dict(kind="als_root", source=path, resolved=resolved))
                path = resolved
        if path not in archive.index or path in stack:
            issues.add("ANI:" + path)
            return []
        result = []
        try:
            visual_frames = frames(path)
        except ValueError as exc:
            issues.add(str(exc))
            return []
        if not visual_frames:
            issues.add("零帧 ANI:" + path)
            return []
        for f in visual_frames:
            img = f["path"].lower().replace("\\", "/")
            if "/athermittriplestep/" in path and img == "character/swordman/atequipment/avatar/skin/sg_body%04d.img":
                # 残影只带皮肤模板。按女鬼默认 body 皮肤解析，不借用其他技能贴图。
                img = img % 0
            if "%" in img:
                issues.add("图像模板:" + path + ":" + img)
                img = ""
            img = "sprite/" + img if img not in ("", "?") else ""
            if path == dust_ani and dust_available and img == "sprite/" + dust_img[7:].replace("/", ""):
                record = dict(kind="img_separators", source=img, resolved=dust_img, pack=dust_pack, ani=path)
                if record not in adaptations:
                    adaptations.append(record)
                img = dust_img
            if img:
                images.add(img)
            result.append(dict(img=img, index=f["param"], delay=delay(f), pos=[f["x"], f["y"]],
                               rate=[f["rx"], f["ry"]], rgba=f["rgba"], rotation=f["rotation"],
                               blend=f["graphic_effect"], flip=f["flip_type"], sounds=sound(f["sound"])))
        return [dict(ani=path, start_ms=at, layer=layer, frames=result)] + attached(path, at, stack)

    def attack(path, start, render=True):
        fs = frames(path)
        if not any(f["attack_box"] for f in fs):
            raise ValueError("攻击对象无盒 " + path)
        return dict(source_ani=path, start_ms=start, frames=[
            dict(delay=delay(f), attack_box=f["attack_box"], flags=f["flags"],
                 sounds=sound(f["sound"]) if render else []) for f in fs],
            # 出生点取玩家原点，判定处于同一行走轴，不再次添加脚底偏移。
            tracks=tracks(path) if render else [], independent=True, attack_origin_y=0)

    def import_body(name, source_name=None):
        path = TRANSFORM if name == "rtransformation_body" else body_dir + (source_name or name) + ".ani"
        fs = frames(path)
        if not fs:
            raise ValueError("身体无帧 " + path)
        values = [f["param"] for f in fs]
        clip = dict(dir="skill/" + name, pvf_path=path, source_sha256=hashes[path], start=min(values),
                    count=len(fs), fps=1.0, loop=False, frames=values, delay=[f["delay"] or 1 for f in fs],
                    image_pos=[fs[0]["x"], fs[0]["y"]], image_pos_frames=[[f["x"], f["y"]] for f in fs],
                    damage_box={str(i): f["damage_box"] for i, f in enumerate(fs)},
                    attack_box={str(i): f["attack_box"] for i, f in enumerate(fs)})
        if any(f["rotation"] for f in fs):
            clip["image_rotation_frames"] = [f["rotation"] for f in fs]
        if any(f["rx"] != 1 or f["ry"] != 1 for f in fs):
            clip["image_rate_frames"] = [[f["rx"], f["ry"]] for f in fs]
        if any(delay(f) != d for f, d in zip(fs, clip["delay"])):
            clip["playback_delay"] = [delay(f) for f in fs]
        frame_ids = {str(i): sound(f["sound"]) for i, f in enumerate(fs) if sound(f["sound"])}
        if frame_ids:
            clip["sounds"] = frame_ids
        clip["native_job_collision"] = True
        if path == TRANSFORM:
            # 原脚本清空身体，攻击阶段由离体对象播放。这里用变身 ANI 的空白帧驱动时钟。
            clip["frames"] = [0] * len(fs)
            clip["playback_delay"] = [delay(f) for f in fs]
            clip.pop("sounds", None)  # 变身特效自身播放 ANI 帧音，身体时钟不再重复派发。
        clips[name] = clip
        aliases.append(name)
        audit = dict(missing=0, ambiguous=0, different_frames=0, empty=0, with_boxes=0)
        weapon_audit[name] = audit
        for model in equipped_models:
            if not model.startswith("at_"):
                raise ValueError("非女鬼武器模型 " + model)
            target = weapons["weapon_dir"].setdefault(model, {})
            target.pop(name, None)
            candidates = weapon_index.get((model, (source_name or name) + ".ani"), [])
            if len(candidates) != 1:
                audit["ambiguous" if candidates else "missing"] += 1
                continue
            src = candidates[0]
            wf = frames(src)
            if [f["param"] for f in wf] != values:
                audit["different_frames"] += 1
                continue
            if not any(f["attack_box"] for f in wf):
                audit["empty"] += 1
                continue
            audit["with_boxes"] += 1
            target[name] = dict(frames={str(i): f["attack_box"] for i, f in enumerate(wf)},
                                pvf_path=src, source_sha256=hashes[src])
        return path


    @lru_cache(None)
    def bind_attack(path):
        data = read_attack_feedback(archive, path)
        feedback_data["attacks"][path] = data
        hashes[path] = data["source_sha256"]
        sound(data.get("hit_audio"))
        return data

    if not gunner and not handling:
        # 当前 SQR 的回旋勾斩显式使用 CHR 攻击表 180，不按英文字面推断。
        chr_atk = next(v for tag, v in archive.sections(read("character/swordman/atswordman.chr"), "cp950")
                       if tag == "etc attack info")
        BODY_ATK["dangeroushookattack01_body"] = Path(chr_atk[180]).stem.lower()

    def demons(native):
        # 24383 的 157 分支。分身出现后先待机，900ms 后冲刺，再按分身序号施放对应招式。
        table = dict(archive.sections(read("passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"), "cp950"))
        read("sqr/character/atswordman/po_changqing_atswordman.nut")
        plans = [[(173,102),(174,None),(175,None)], [(170,99),(171,100),(172,101)],
                 [(168,97),(169,98)], [(176,None),(177,103),(178,None)], [(165,None),(166,94),(167,95)]]
        result = []
        def phase(owner, index, atk, at, life=None):
            path = OBJ + table["etc motion"][index].lower()[10:] if isinstance(index, int) else OBJ + "atgroupdance/" + index + ".ani"
            duration = sum(delay(f) for f in frames(path))
            if atk is None:
                part = dict(source_ani=path, start_ms=at, frames=[], tracks=tracks(path), independent=True)
            else:
                part = attack(path, at)
                src = PO_ATK + table["etc attack info"][atk].lower()[11:]
                bind_attack(src)
                part["attacks"] = [dict(source=src)]
                for frame in part["frames"]:
                    if any(flag in (1,2,3,4) for flag in frame["flags"]):
                        frame["reset_hit"] = True
            part.update(clone=owner, life_ms=life or duration, detached=True)
            if life and life > duration:
                base = part["tracks"].copy()
                for start in range(duration, life, duration):
                    part["tracks"].extend(dict(t, start_ms=t["start_ms"]+start) for t in base)
                if part["frames"]:
                    part["frames"] *= (life + duration - 1) // duration
            result.append(part)
            return part
        native["summon"] = dict(radius=native["static_data"][0], count=len(plans), offset=100)
        for owner, seq in enumerate(plans):
            phase(owner, "appear_dance_fog", None, 0)
            phase(owner, 163, None, 0, 900)
            dash = phase(owner, 164, None, 900)
            dash["tracks"].extend(dict(t, offset=[-100,-60]) for t in tracks(OBJ + "atgroupdance/dance_move_dodge.ani"))
            at = 900 + dash["life_ms"]
            for index, atk in seq:
                if index == 173:
                    for x in (100,150,200):
                        phase(owner, 155, 86, at)["offset_x"] = x
                part = phase(owner, index, atk, at, 1000 if index == 166 else None)
                if index == 166:
                    part["hit_interval_ms"] = 150
                    if sound("BLOODDANCE_LOOP"):
                        part["loop_audio"] = "BLOODDANCE_LOOP"
                at += part["life_ms"]
            phase(owner, "disappear_dance_fog", None, at)
        return result

    def jackcatch(native, name, base):
        # JackCatch 的 5 个法阵对象共用起手位置。原逻辑在各个属性段开始时逐柄收剑。
        obj_root = "passiveobject/changqing_atswordman/"
        obj_motion = dict(archive.sections(read(obj_root + "changqing_751675335_atswordman.obj"), "cp950"))["etc motion"]
        get_path = lambda index: obj_root + obj_motion[index].lower()
        if base == "jackcatch_finish":
            anim = tracks(get_path(106), sum(clips[name]["delay"][:2]))
            for layer in anim:
                layer.update(detached=True, group="jackcatch_finish")
            return anim
        if base != "jackcatchcast":
            return []
        field = []
        end = sum(clips[name]["delay"])
        suffix = "_magic" if name.endswith("_magic") else ""
        ends = []
        for element in ("light", "fire", "ice", "dark"):
            ends.append(end)
            end += sum(delay(f) for f in frames(BODY + "jackcatch_" + element + suffix + ".ani"))
        plans = [(103, 104, 105, 350, -30, end), (122, 124, 126, 350, -30, ends[0]),
                 (112, 114, 116, 350, -30, ends[1]), (117, 119, 121, 300, -60, ends[2]),
                 (107, 109, 111, 350, -30, ends[3])]
        for first, loop, last, x, y, stop in plans:
            path = get_path(first)
            duration = round(sum(delay(f) for f in frames(path)) / 3)
            group = tracks(path)
            for layer in group:
                layer["start_ms"] = round(layer["start_ms"] / 3)
                for frame in layer["frames"]:
                    frame["delay"] = max(1, round(frame["delay"] / 3))
            for layer in tracks(get_path(loop), duration):
                if layer["start_ms"] < stop:
                    layer["lifetime_ms"] = stop - layer["start_ms"]
                    group.append(layer)
            group.extend(tracks(get_path(last), stop))
            for layer in group:
                dx, dy = layer.get("offset", [0, 0])
                layer.update(detached=True, group="jackcatch_field", offset=[dx+x, dy+y])
                field.append(layer)
        native["field"] = dict(center=[350, -30], radius=250, lift=120, lift_ms=500, timeout_ms=5800,
                               path=[[584, -40, 150], [-451, 30, 150], [274, 40, 150], [-120, -120, 150], [50, 63, 0]])
        return field

    def devilslash(native, name, base, body_path):
        # 连斩的 ALS 挂在空壳 slash_body 下，帧号取角色时钟。特效和攻击对象同一帧出生。
        plain = []
        variants = ("fire", "ice", "dark", "light") if name.endswith("_magic") else ("nothing",)
        for element in variants:
            folder = FX + "atdevilslash/" + element + "/"
            root_name = {"devilslashcharge1": "charge_body_1", "devilslashcharge2": "charge_body_2",
                         "devilslashdash": "dash_body", "devilslashmultiattack": "slash_body",
                         "devilslash3degree": "napdo_body_mu"}[base]
            parts = attached(folder + root_name + ".ani", clock=body_path)
            if base == "devilslashmultiattack":
                native.setdefault("slash_tracks", {})[element] = parts
                parts = []
            if base == "devilslash3degree":
                path = folder + "finish_normal.ani"
                src = FX + "atdevilslash/nothing/finish_normal.ani"
                if [(f["delay"], f["attack_box"]) for f in frames(src)] != [(f["delay"], f["attack_box"]) for f in frames(path)]:
                    raise ValueError("恶即斩终结判定不一致 " + element)
                parts.extend(tracks(path, sum(clips[name]["delay"][:10])))
            if element == "nothing":
                plain = parts
            else:
                native.setdefault("variant_animations", {}).setdefault(element, {})[name] = parts
        return plain

    def ragnarok(native, clip):
        # 24383 的 166 分支。10→11→12→13 在上一段结束时切换，最后一段 140% 速，
        # 进入后 500ms 另建地面终结。屏幕坐标在项目里按角色出生点映射。
        read("sqr/character/atswordman/2_demonslayer/ragnarok/ragnarok.nut")
        script = read("sqr/character/atswordman/po_changqing_atswordman.nut").decode("cp950", "replace")
        root = "passiveobject/changqing_atswordman/"
        table = dict(archive.sections(read(root + "changqing_751675335_atswordman.obj"), "cp950"))
        motion = [root + table["etc motion"][i].lower() for i in range(199, 203)]
        if not all("setCurrentAnimationFromCutomIndex(obj, %d)" % i in script for i in range(199, 203)):
            raise ValueError("诸神献祭对象索引改变")
        nonlocal final_life
        # 166 子状态 20 将终结对象的销毁安排在定时器 1，非攻击帧结束时。
        timer = re.search(re.escape(final_ani) + r'".{0,240}?setTimeEvent\(1,\s*(\d+),\s*1,\s*false\)', script, re.S)
        if not timer:
            raise ValueError("诸神献祭终结对象的定时器变化")
        final_life = int(timer[1])
        durations = [sum(delay(f) for f in frames(k)) for k in motion]
        first, second, floor = (sum(durations[:i]) for i in (1, 2, 3))
        end = floor + round(durations[3] / 1.4)
        clip["playback_delay"][-1] += end - sum(clip["playback_delay"])
        parts = tracks(TRANSFORM) + tracks(motion[0])
        for layer in tracks(motion[3]):
            layer["start_ms"] = floor + round(layer["start_ms"] / 1.4)
            for f in layer["frames"]:
                f["delay"] = max(1, round(f["delay"] / 1.4))
            parts.append(layer)
        objects = [attack(motion[1], first), attack(motion[2], second),
                   attack(final_ani, floor + 500)]
        objects[-1]["life_ms"] = final_life
        # object.nut 的两次定时器清空已命中对象。与血饮狂舞一样，首击单独计数。
        count_a, count_b = int(native["level_one"][1]), int(native["static_data"][1]) + 5
        for obj, duration, count, subtract in zip(objects, durations[1:3], (count_a, count_b), (4, 3)):
            obj["hit_interval_ms"] = duration // count
            obj["max_pulses"] = 1 + count - subtract
        # 当前 SQR 明确使用 105、105、119，保留源索引，不能按 ATK 英文名猜测。
        OBJECT_ATK["rtransformation_body"] = [Path(table["etc attack info"][i]).stem.lower() for i in (105, 105, 119)]
        native["audio"] = {"rtransformation_body": [
            dict(time_ms=at, id=ident) for at, ident in zip((first, second, floor),
                ("SW_RAGNAROK_02", "SW_RAGNAROK_03", "SW_RAGNAROK_04")) if sound(ident)]}
        return parts, objects

    if not gunner and not handling:
        motions = next(v for tag, v in archive.sections(read("character/swordman/atswordman.chr"), "cp950")
                       if tag == "etc motion")
        import import_vegabond as vegabond
        PLANS[2], v_index = vegabond.configure(read, archive, BODY, BODY_ATK, OBJECTS, OBJECT_ATK, VOICES)
        BUFFS.update(("dualweapon", "fivecircle"))
        # 本客户端三连斩与圆舞斩的脚本仅发人声。取 audio.xml 本招事件，劈砍和穿刺帧为工程映射。
        for idx, cue in ((535, "THREE_SIDE"), (533, "THREE_SIDE_BURST"),
                         (554, "NEAR_BLOW_INDENT"), (556, "NEAR_BLOW_SWISH"), (557, "NEAR_BLOW_SWISH")):
            STAGE_SOUNDS[Path(motions[idx]).stem.lower()] = cue
        import import_darktempler as darktempler
        PLANS[4], d_index, d_attack = darktempler.configure(read, archive, BODY, BODY_ATK, OBJECTS, OBJECT_ATK, VOICES, STAGE_SOUNDS)
        BUFFS.add("congest")
        scripts = {Path(k).stem: k for k in archive.index if k.startswith("sqr/character/atswordman/")
                   and k.endswith(".nut") and Path(k).stem in {s for p in PLANS.values() for s in p}}

    def import_skill(job, slug, plan):
        key = "skill/atswordman/" + slug + ".skl"
        if tree["skills"][key]["professions"] != [job] or skills[key]["type"] != "[active]":
            raise ValueError("职业树不符 " + key)
        entry = skills[key]
        previous_issues = issues.copy()
        phases = plan.split() if plan is not None else entry["animation"]
        source = read(scripts[slug]).decode("cp950", errors="replace") if slug in scripts else ""
        # 用 SQR 内的动作索引交叉核对，换源后不能沿用失效的编号。
        if slug in ("gigablade", "jackcatch", "phnom", "atfrenzy"):
            indices = {"gigablade": [414, 420, 417, 415, 416, 419, 418], "jackcatch": [133, 128, 129, 130, 131, 132],
                       "phnom": [425, 429, 426, 427], "atfrenzy": [413, 412]}[slug]
            if [Path(motions[i]).stem.lower() for i in indices] != phases or not all(
                    "SetCurrentAnimation(%d)" % i in source for i in indices):
                raise ValueError("SQR 与 CHR 阶段不匹配 " + slug)
        blade = {"rustynail": (13, [0,2,1,3]), "sliceimpact": (17, [0,1,2]), "wildflower": (20, [0,2,3,4]), "blendingpain": (2, [1,2]), "shakerblast": (14, [0,1,2,3]),
                 "nightfall": (11, [0,1]), "overpace": (12, [0,1,2]), "catharsis": (4, [0,1,2,3,6])}
        if slug in blade:
            # 常规地面施放，动作表顺序并不等同于 SQR 实际子状态顺序。
            number, route = blade[slug]
            table = read("sqr/character/atswordman_load_state.nut").decode("cp950", "replace")
            read("sqr/character/atswordman/atswordman_new.nut")
            read("sqr/character/atswordman/po_changqing_atswordmanexo.nut")
            read("passiveobject/changqing_atswordman/changqing_751675335_atswordmanexo.obj")
            seq = re.search(r"\[CHANGQING_BLADE_SKILL%d\]\s*=\s*\[([0-9, ]+)\]" % number, table)
            if not seq or [Path(motions[int(seq[1].split(",")[i])]).stem.lower() for i in route] != phases:
                raise ValueError("夜皇技能动作映射变化 " + slug)
        if slug == "hangover":
            # 238 号白牙落斩。横向距离取 SKL 前两项，抬升和落地时长取实际身体动作。
            table = read("sqr/character/atswordman_load_state.nut").decode("cp950", "replace")
            states = read("sqr/character/atswordman/atswordman_new.nut")
            po = read("sqr/character/atswordman/po_changqing_atswordmanexo.nut")
            seq = re.search(r"\[CHANGQING_BLADE_SKILL9\]\s*=\s*\[([0-9, ]+)\]", table)
            if not seq or [Path(motions[int(i)]).stem.lower() for i in seq[1].split(",")] != phases:
                raise ValueError("白牙落斩动作映射变化")
            obj = "passiveobject/changqing_atswordman/changqing_751675335_atswordmanexo.obj"
            records = dict(archive.sections(read(obj), "cp950"))
            if ([Path(r).stem.lower() for r in records["etc motion"][8:10]] != ["attack_mainslash_00", "hang_wire_00"]
                    or Path(records["etc attack info"][7]).stem.lower() != "athangoversubattack"
                    or b"sq_SendCreatePassiveObjectPacket(24387, 0, 0, 1, 420)" not in states
                    or b"case 238:" not in po or "obj.getZPos(), 180" not in source):
                raise ValueError("白牙落斩离体对象或升空参数变化")
        old = timeline["skills"].get(key, {})
        native = dict(animations={}, objects={}, frame_audio={})
        if slug in ("weaponcombo", "halfmoon"):
            for field in ("audio", "weapon_audio", "frame_audio"):
                if field in old:
                    native[field] = old[field]
        if slug == "weaponcombo":
            # onSetState_Weaponcombo 在切动作前按子状态喊声，工程映射到对应动作第 0 帧。
            # 短剑和钝器第三段由 ANI 自带。巨剑子状态 2 是蓄力，播放顺序早于子状态 1。
            calls = re.search(r'\[\s*"(R_SW_1ATK)"\s*,\s*"(R_SW_2ATK)"\s*,\s*"(R_SW_3ATK)"\s*\]', source)
            if not calls or source.count("sq_PlaySound(") != 2:
                raise ValueError("帝国剑术子状态喊声变化")
            native["frame_audio"] = {}
            for indices, ident in zip(((39, 42, 37), (40, 43, 38), (41, 45)), calls.groups()):
                if not sound(ident):
                    continue
                for index in indices:
                    action = Path(motions[index]).stem.lower()
                    if action not in phases or action + "_magic" not in phases:
                        raise ValueError("帝国剑术动作映射变化 " + action)
                    native["frame_audio"][action] = [dict(frame=0, id=ident)]
        dungeon = {}
        for tag, values in archive.sections(read(key), "cp950"):
            if tag in ("pvp", "death tower", "warroom"):
                break
            if values:
                dungeon.setdefault(tag, values)
        native["source"] = dict(pvf=key, sha256=hashes[key])
        if job in (2, 4):
            from import_job_commands import apply_command
            apply_command(entry, dungeon.get("command"))
        if slug == "revolvingsword":
            # 轮回剑读取的是 103 的静态表，不是自己的 227。
            spin = next(v for tag, v in archive.sections(read("skill/atswordman/vagabondswordmanship.skl"), "cp950")
                        if tag == "static data")
            if "103, 0)" not in source or "103, 5)" not in source or "resetHitObjectList" not in source:
                raise ValueError("轮回剑计时表变化")
            native["spin"] = dict(count=int(spin[0]), interval_ms=int(spin[5]))
        native["static_data"] = dungeon.get("static data", [])
        levels = dungeon.get("level info", [0])
        native["level_one"] = levels[1:1+int(levels[0])]
        if slug == "buckshot":
            shared = read("sqr/character/atswordman/atswordman_newex.nut")
            read("sqr/character/atswordman/4_darktempler/evolve/ap_evolve.nut")
            if b"sq_GetSkillLoad(65)" not in shared or b"AtSwordmanAddEvolve" not in shared:
                raise ValueError("汲魂之力脚本已变化")
            for passive in ("evolve", "vespers"):
                values = next(v for k,v in archive.sections(read("skill/atswordman/"+passive+".skl"),"cp950") if k == "level info")
                native[passive] = values[1:1+int(values[0])]
        if slug == "counterslash":
            guard = read("sqr/character/atswordman/guard/guard.nut").decode("cp950", "replace")
            read("sqr/character/atswordman/guard/ap_guard.nut")
            after = guard.split("function onAfterDamage_Guard", 1)[1].split("function ", 1)[0]
            window = re.search(r"sq_SetValidTime\((\d+)\)", after)
            push = re.search(r"sq_SetStaticMoveInfo\(0, (\d+), (\d+), false\)", after)
            if not window or not push or "IsFrontOf" not in after or "ap_counterslash.nut" not in after:
                raise ValueError("招架反击窗口或后退条件变化")
            # 普通和魔剑持防姿态一致，复用同一份单帧身体和受击盒。
            if (Path(motions[16]).stem.lower() != "guard_ex" or "SetCurrentAnimation(16)" not in guard
                    or frames(BODY + "guard_ex.ani") != frames(BODY + "guard_ex_magic.ani")):
                raise ValueError("招架持防动作变化")
            import_body("guard_ex")
            timeline["skills"]["skill/atswordman/guard.skl"]["animations"]["guard_ex"] = []
            levels = next(v for tag, v in archive.sections(read("skill/atswordman/guard.skl"), "cp950")
                          if tag == "level info")
            native["guard"] = dict(window_ms=int(window[1]), physical=levels[1], magical=levels[2],
                                   push_speed=int(push[1]))
        if "cool time" in dungeon:
            entry["cooldown"] = dungeon["cool time"][0] / 1000.0
        if "consume MP" in dungeon:
            entry["mp_cost"] = dungeon["consume MP"][0]
        # 只为脚本明确选择的魔剑动作建立变体。不把同名前缀的被动和特殊派生加入普通连段。
        if job == 1 and slug not in ("weaponcombo", "magicswordshoot"):
            indices = re.findall(r"SetCurrentAnimation\(\s*(\d+)\s*\)", source)
            names = {Path(motions[int(i)]).stem.lower() for i in indices}
            if not all(name + "_magic" in names for name in phases):
                raise ValueError("魔剑分支缺少脚本依据 " + slug)
            phases = phases + [name + "_magic" for name in phases]
        if slug == "magicswordshoot":
            # 原脚本只有附魔状态可出招。冰属性终结引用了火起手 306，此处依 CHR 的同属性收招 308 做工程映射。
            phases += [name + "_magic" for name in phases]
            read("sqr/character/atswordman/po_changqing_atswordman.nut")
            tables = dict(archive.sections(read("passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"), "cp950"))
            for element, idx, atk in [("fire", 97, 69), ("ice", 99, 71), ("dark", 95, 67), ("light", 101, 73)]:
                loop = "magicswordshot_" + element + "_loop"
                shoot = "magicswordshot_" + element + "_shoot"
                OBJECTS[loop] = [(tables["etc motion"][idx].lower()[10:-4], 0)]
                OBJECT_ATK[loop] = [Path(tables["etc attack info"][atk]).stem.lower()]
                OBJECTS[shoot] = [(tables["etc motion"][idx+1].lower()[10:-4], 0)]
                OBJECT_ATK[shoot] = [Path(tables["etc attack info"][atk+1]).stem.lower()]
            native["projectile"] = dict(speed=800, contact_speed=80, travel_ms=1000, interval_ms=native["static_data"][4])
        entry["animation"] = phases
        entry["effect"] = {"native_timeline": "res://main/player/" + role + "/native_skill_effects.json"}
        entry["native_job"] = job
        if slug == "buckshot":
            # 释魂飞弹是直接发射的独立对象，职业状态没有切换身体动作。
            entry["instant_job"] = True
            part = attack(OBJ + "atbuckshot/buckshot_expl_b_eff_02.ani", 140)
            atk_path = PO_ATK + Path(d_attack[13]).stem.lower() + ".atk"
            bind_attack(atk_path)
            part["attacks"] = [dict(source=atk_path)]
            native["objects"]["instant"] = [part]
            native["animations"]["instant"] = tracks(OBJ + "atbuckshot/buckshot_bulletshooter.ani")
        if slug == "souldrain":
            native["drain_atk"] = [PO_ATK + Path(d_attack[idx]).stem.lower() + ".atk" for idx in (8, 9, 10)]
            for path in native["drain_atk"]:
                bind_attack(path)
            native["drain_sound"] = sound("R_SOULDRAIN") + sound("SOULDRAIN_END")
        entry.setdefault("speed_type", "attack speed")
        if slug in BUFFS:
            entry["speed_type"] = "cast speed"
        if slug in ("blooddance", "wildwhip"):
            loop = "BLOODDANCE_LOOP" if slug == "blooddance" else "WILDWHIP_SPIRAL_LOOP"
            if sound(loop):
                native["loop_audio"] = loop
        if slug == "devilslash":
            # 原脚本 136/1 仅在进入连斩时创建一次，独立 ANI 播完即销毁。核对 24383 的 ATK 索引。
            obj = "passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"
            records = dict(archive.sections(read(obj), "cp950"))["etc attack info"]
            po = read("sqr/character/atswordman/po_changqing_atswordman.nut").decode("cp950", "replace")
            section = po.split("case 136:", 1)[1].split("case 142:", 1)[0]
            if ([Path(records[i]).stem.lower() for i in (2, 58)] != ["atsiryun", "atdevilslashsub"]
                    or "obj.setTimeEvent(0, 100, 999, true)" not in section or "sq_SetStaticMoveInfo(0, 600, 450, false)" not in source):
                raise ValueError("恶即斩离体攻击、计时或冲刺参数变化")
            native["dash"] = dict(velocity=600, acceleration=450)
            # 原脚本在连斩段开头只喊一次，旧目录又在终结段重复派发。
            native["slash_voice"] = sound("SW_DEVILSLASH_FIN")
            native["swing"] = sound("R_DSWD")
            if sound("DEVILSLASH_EXP"):
                native["frame_audio"]["devilslash3degree"] = [dict(frame=10, id="DEVILSLASH_EXP")]
        if slug in ("atflash", "dragonupex", "thunderslash", "excalibur"):
            read("sqr/character/atswordman/po_changqing_atswordman.nut")
            obj_path = "passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"
            records = dict(archive.sections(read(obj_path), "cp950"))
            if slug == "excalibur":
                # 135/10 每 100ms 在三个区间轮流落剑。普通武器走 10→11→12，两次 74 号盒分别独立结算。
                motion = [v.lower() for v in records["etc motion"]]
                rain_start, rain_glow, rain_end = (OBJ + motion[i][10:] for i in (75, 76, 77))
                at = sum(delay(f) for f in frames(rain_start))
                expire = at + round(sum(delay(f) for f in frames(rain_glow)) / 3)
                native["rain"] = dict(offset=250, interval=100, bands=[-140, -60, 60, 140], depth=80,
                                      spin_ms=at, explode_ms=expire, sound=sound("R_SHOCKWAVE_HIT"))
                native["rain_elements"] = {
                    element: tracks(OBJ + f"atexcalibur/excalibur_sword_end_{element}_ex_saberboom_{element}.ani")
                    for element in ("fire", "ice", "dark", "light")}
                OBJECTS["excalibur3"] = [(motion[74][10:-4], t) for t in (0, expire)]
                OBJECT_ATK["excalibur3"] = [Path(records["etc attack info"][57]).stem.lower()] * 2
                for i in range(3):
                    BODY_ATK["excalibur" + str(i + 1)] = Path(chr_atk[i + 66]).stem.lower()
            if slug == "atflash":
                # 134 在 0、1、2 帧各出一道剑气，第 6 帧太刀精通再出第三式。
                read("skill/atswordman/blademastery.skl")
                OBJECTS["flash2"] = [(records["etc motion"][i].lower()[10:-4], 0) for i in (68, 69, 70, 70)]
                OBJECT_ATK["flash2"] = [Path(records["etc attack info"][55]).stem.lower()] * 4
            if slug == "dragonupex":
                # 137 的常规状态仅走 0→1→2。收刀第 3 帧创建剑阵，独立一秒后切爆炸。
                OBJECTS["dragonupexcutting"] = [(records["etc motion"][i].lower()[10:-4], at)
                                                 for i, at in ((87, 0), (88, 1000))]
                OBJECT_ATK["dragonupexcutting"] = [Path(records["etc attack info"][i]).stem.lower() for i in (61, 65)]
                native["dash"] = dict(velocity=800, forward=3800, acceleration=-1000, offset_x=105)
            if slug == "thunderslash":
                native["pursuit"] = dict(dash_ms=150, hold_ms=200, distance=150, lift=160,
                                          ground_ms=150, air_ms=160, strikes=4)
                OBJECTS["thunderslashair3"] = [("fx:atthunderslash/thunderslash_shockwave", 0)]
                OBJECT_ATK["thunderslashair3"] = [Path(records["etc attack info"][36]).stem.lower()]
        if slug == "jackcatch":
            read("sqr/character/atswordman/po_changqing_atswordman.nut")
            for phase in phases:
                base = phase.removesuffix("_magic")
                BODY_ATK[base] = Path(chr_atk[76 if base == "jackcatch_finish" else 75]).stem.lower()
        if slug == "whipswordbal":
            # 149 从子状态 0 直接收招，第 4 帧生成三根地刺，采用已掌握唤魔的女鬼剑分支。
            read("sqr/character/atswordman/po_changqing_atswordman.nut")
            table = dict(archive.sections(read("passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"), "cp950"))
            count = int(native["static_data"][0])
            OBJECTS["whipswordbal1"] = [(table["etc motion"][156].lower()[10:-4], 0)] * count
            OBJECT_ATK["whipswordbal1"] = [Path(table["etc attack info"][86]).stem.lower()] * count
            BODY_ATK["whipswordbal1"] = Path(chr_atk[86]).stem.lower()
        if slug == "phnom":
            read("sqr/character/atswordman/po_changqing_atswordman.nut")
            obj_path = "passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"
            tables = dict(archive.sections(read(obj_path), "cp950"))
            # onTimeEvent_Phnom 每 160ms 创建一次 24383，按次数 mod 4 轮换 188～191。
            count = int(native["static_data"][0])
            OBJECTS["phnomdaimus"] = [(tables["etc motion"][188 + i % 4].lower()[10:-4], i * 160)
                                      for i in range(1, count + 1)]
            OBJECT_ATK["phnomdaimus"] = [Path(tables["etc attack info"][112]).stem.lower()] * count
        attack_info = {}
        for name in phases:
            path = import_body(name)
            if name == "moonlightslash_cut":
                # 原脚本 616 的完整时长分成 18 段，在最近的可采样身体帧重开账本。
                if "/ 18, 18, true)" not in source or "resetHitObjectList" not in source:
                    raise ValueError("飞花逐月连斩时序变化")
                ds = clips[name]["delay"]
                resets = {str(j): True for j in range(1,len(ds))
                          if round(sum(ds[:j])*18/sum(ds)) > round(sum(ds[:j-1])*18/sum(ds))}
                if len(resets) != 17:
                    raise ValueError("连斩采样帧不足")
                clips[name]["hit_resets"] = resets
            if name == "revolvingswordspin":
                # 工程映射：将一轮旋转均分到脚本的一次攻击间隔内。
                clip = clips[name]
                clip["playback_delay"] = [native["spin"]["interval_ms"] / clip["count"]] * clip["count"]
            base = name.removesuffix("_magic")
            if name != base:
                for field in ("frame_audio", "audio"):
                    if base in native.get(field, {}):
                        native[field][name] = list(native[field][base])
            # onEnterFrame 中重开已命中名单。持续攻击盒必须分段，避免重叠采样造成额外伤害。
            explicit = {"wildwhip2": (3, 6, 9, 12), "clawblade2": (5, 7),
                        "splitdemonsword_body": (7,), "doubleshot_body": (2,)}
            if base == "counterslash":
                # 技能说明和原机均为两斩。工程映射：以唯一的 FLAG 1 重开连续攻击盒的命中名单。
                split = [i for i, frame in enumerate(frames(path)) if 1 in frame["flags"]]
                if len(split) != 1 or not clips[name]["attack_box"][str(split[0])]:
                    raise ValueError("招架反击分段标记变化 " + name)
                clips[name]["hit_resets"] = {str(split[0]): True}
            if base in explicit:
                clips[name]["hit_resets"] = {str(i): True for i in explicit[base]}
            if base in ("thunderslashjump2", "thunderslashdash2"):
                playback = clips[name]["delay"].copy()
                playback[-1] = native["pursuit"]["hold_ms"] - sum(playback[:-1])
                clips[name]["playback_delay"] = playback
            if base == "dragonupexdash":
                native["dash"]["duration_ms"] = sum(clips[name]["delay"])
            if base == "upperslash1":
                ds = clips[name]["delay"]
                interval = sum(ds) // (int(native["static_data"][3]) + 1)
                clips[name]["hit_resets"] = {str(i): True for i in range(1, len(ds))
                                              if sum(ds[:i]) // interval > sum(ds[:i-1]) // interval}
            if base == "daybreakend_body":
                ds = clips[name]["delay"]
                interval = 360 // (int(native["static_data"][3]) - 1)
                clips[name]["hit_resets"] = {str(i): True for i in range(17, len(ds))
                                              if sum(ds[16:i]) // interval > sum(ds[16:i-1]) // interval}
            if name in ("shakerblast_attack1_body", "overpaceattack2_body"):
                # 将定时重置投影到身体 ANI 帧边界，连续重叠时每一段仍只命中一次。
                ds = clips[name]["delay"]
                count = int(native["static_data"][3] if slug == "shakerblast" else native["static_data"][2] + 1)
                # 回旋十字斩最后一帧已无攻击盒，按有效攻击时长投影，防止最后一次落到空帧。
                limit = max(int(i) for i, boxes in clips[name]["attack_box"].items() if boxes) + 1
                interval = sum(ds[:limit]) // count if slug == "shakerblast" else sum(ds) // count
                clips[name]["hit_resets"] = {str(i): True for i in range(1, limit)
                                              if sum(ds[:i]) // interval > sum(ds[:i-1]) // interval}
            if name == "blooddanceloop":
                clips[name]["hit_resets"] = {str(i): True for i in range(4, clips[name]["count"], 4)}
            if name in ("phnomkelkus", "gigabladeslash", "gigabladegate"):
                # 工程映射：把定时清空命中名单换算为攻击窗内的 ANI 帧。首击已占一段。
                data = native["static_data"]
                interval, limit = (data[2], data[1]) if name == "phnomkelkus" else (data[1], 8 if name == "gigabladeslash" else 99)
                clip = clips[name]
                active = [int(i) for i, boxes in clip["attack_box"].items() if boxes]
                elapsed, total = 0, 1
                clip["hit_resets"] = {}
                for i in active:
                    if elapsed >= interval and total < limit:
                        clip["hit_resets"][str(i)] = True
                        elapsed -= interval
                        total += 1
                    elapsed += clip["delay"][i]
            if name == "rustynaildash_body":
                # onProc_Rustynail 到 300-50ms 进入双斩，最后的 50ms 不再保持。
                clips[name]["playback_delay"] = [250]
            if name == "phnomdaimus":
                # 维持到最后一次定时攻击。身体末帧保持为工程映射。
                delays = clips[name]["delay"].copy()
                delays[-1] += max(0, count * 160 - sum(delays))
                clips[name]["playback_delay"] = delays
            parts = attached(path)
            if job == 4:
                darktempler.extra(d_index[name], OBJ, tracks, parts)
                if name == "congest_on_body":
                    parts.extend(tracks(FX + "congest_on_eff.ani"))
                if name == "shadowhidingmove":
                    total = int(native["level_one"][0])
                    count = clips[name]["count"]
                    clips[name]["playback_delay"] = [total * (i + 1) // count - total * i // count for i in range(count)]
            if job == 2:
                vegabond.extra(v_index[name], source, tracks, parts)
            if name == "rustynailstart_body":
                # 24387/243 使用同表第 5 项 wire_loop，目标锚点单独渲染。
                native["wire"] = tracks(OBJ + "atcatharsis/wire_loop.ani")
                native["anchor"] = tracks(FX + "atrustynail/wire/anchorhit_00.ani")
                for layer in native["wire"] + native["anchor"]:
                    layer.update(object_space=True, flip_h_override=False)
                for layer in tracks(FX + "atrustynail/wire/cast.ani", clips[name]["delay"][0]):
                    layer["offset"] = [0,-54]
                    parts.append(layer)
            if slug == "jackcatch":
                parts.extend(jackcatch(native, name, base))
            if slug == "devilslash":
                parts = devilslash(native, name, base, path)
            if slug in ("weaponcombo", "halfmoon") and old.get("animations", {}).get(name):
                parts = old["animations"][name]
            if name == "gigabladepowerslash":
                # 160 子状态 6 第 5 帧创建 24383 的 186 号动作，首级偏移 180。
                # 动作本身无攻击盒，沿用同帧身体判定。门阶段的额外爆炸要求技能等级大于 5。
                obj_path = "passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj"
                motion = dict(archive.sections(read(obj_path), "cp950"))["etc motion"][186].lower()
                start = sum(clips[name]["delay"][:5])
                for layer in tracks("passiveobject/changqing_atswordman/" + motion, start):
                    x, y = layer.get("offset", [0, 0])
                    layer["offset"] = [x + 180, y]
                    parts.append(layer)
                if sound("GIGASLASH_SMASH"):
                    native["frame_audio"][name] = [dict(frame=5, id="GIGASLASH_SMASH")]
            if name == "phnomdaimus":
                for i in range(1, count + 1):
                    parts.extend(tracks(FX + f"atphnom/daimus{1 + i % 2}_phnom_daimus.ani", i * 160, 10000))
            if name == "phnomexplosion":
                parts.extend(tracks(FX + "atphnom/finish_phnom_daimus.ani", 0, 10000))
            objects = []
            if path == TRANSFORM:
                entry["speed_type"] = "constant"
                parts, objects = ragnarok(native, clips[name])
            for extra in LAYERS.get(base, "").split():
                src = FX + extra + ".ani"
                if not any(t["ani"] == src for t in parts):
                    parts.extend(tracks(src, 0, -1 if "back" in extra or "bottom" in extra else 10000))
            if name in ("hangoverhang_body", "hangoverfall_body") and clips[name]["count"] != 1:
                raise ValueError("白牙落斩升降动作已不是单帧，需重审帧进度映射")
            if name == "hangoverhang_body":
                for layer in tracks(FX + "athangover/hang/hang_tophit_00.ani"):
                    layer["offset"] = [0, -500]
                    layer["detached"] = True
                    parts.append(layer)
                for layer in tracks(OBJ + "athangover/hang_wire_00.ani"):
                    layer["offset"] = [0, -420]
                    for frame in layer["frames"]:
                        frame["rate"][1] *= 1.5
                    parts.append(layer)
                native["lift_ms"] = sum(clips[name]["delay"])
            if name == "hangoverfall_body":
                native["fall_ms"] = sum(clips[name]["delay"])
            native["animations"][name] = parts
            if name in VOICES and sound(VOICES[name]):
                native["frame_audio"][name] = [dict(frame=0, id=VOICES[name])]
            if name in STAGE_SOUNDS and sound(STAGE_SOUNDS[name]):
                native["frame_audio"].setdefault(name, []).append(dict(frame=0, id=STAGE_SOUNDS[name]))
            if base == "timeslashslash":
                # 142 的子状态 2 在 1、6、11 帧发出对象，子状态 3 在第 0 帧单独终结。
                objects.extend(attack(OBJ + "attimeslash/attimeslashattackbox.ani", sum(clips[name]["delay"][:i]))
                               for i in (1, 6, 11))
            for obj, at in OBJECTS.get(base, []):
                src = (BODY + obj[5:] if obj.startswith("body:") else FX + obj[3:] if obj.startswith("fx:") else OBJ + obj) + ".ani"
                part = attack(src, at, slug != "devilslash" and not obj.startswith("body:") and not any(t["ani"] == src for t in parts))
                if job == 4:
                    darktempler.adapt(d_index[name], len(objects), part, native)
                    if part.pop("visual_only", False):
                        for frame in part["frames"]:
                            frame["attack_box"] = []
                if job == 2:
                    vegabond.adapt(v_index[name], len(objects), part, native)
                if base == "sliceimpactattack_body":
                    # 收刀已转身，在移动距离的一半位置产生 247/0 冲击波。Z 只抬表现层。
                    part["offset_x"] = int(native["static_data"][0]) // 2
                    for layer in part["tracks"]:
                        x, y = layer.get("offset", [0, 0])
                        layer["offset"] = [x, y-70]
                if base == "blendingpainattack02_body":
                    count = int(native["static_data"][1])
                    part.update(offset_x=210, hit_interval_ms=420 // count, max_pulses=count)
                elif base == "wildflowerstart_body":
                    # 249/0 第 6 帧在前方 200、离地 89 处创建剑气，Z 只作用于显示和攻击盒。
                    count = int(native["static_data"][1])
                    part.update(body_frame=6, offset_x=200, hit_interval_ms=500 // count, max_pulses=count)
                    for layer in part["tracks"]:
                        x, y = layer.get("offset", [0, 0])
                        layer["offset"] = [x, y-89]
                    for frame in part["frames"]:
                        for box in frame["attack_box"]:
                            box[2] += 89
                elif base == "shakerblast_attack2_body":
                    part["body_frame"] = 1
                elif base == "catharsisattack02_body":
                    # 232/0 终结段第 1 帧召出旋风，90ms 后才启动 760ms 的重复命中计时。
                    count = int(native["static_data"][22])
                    part.update(body_frame=1, hit_reset_ms=[90+i*(760//count) for i in range(count)])
                elif base == "nightfallattack_body":
                    # 240/0 的攻击表确实复用 11 号，原粒子平移映射到水平匀速。
                    count = int(native["static_data"][13])
                    duration = max(500, int(native["static_data"][0]))
                    period = sum(f["delay"] for f in part["frames"])
                    layers = part["tracks"].copy()
                    for at_ms in range(period, duration, period):
                        part["tracks"].extend(dict(t, start_ms=t["start_ms"]+at_ms) for t in layers)
                    part["frames"] *= (duration + period - 1) // period
                    part.update(life_ms=duration, motion_velocity=[1800,0], hit_interval_ms=500 // count, max_pulses=count)
                if base == "whipswordbal1":
                    part.update(body_frame=4, offset_x=180 + int(native["static_data"][1]) * len(objects))
                if base == "excalibur3":
                    if not objects:
                        part["tracks"].extend(tracks(rain_start))
                        spin = tracks(rain_glow)
                        for layer in spin:
                            layer["start_ms"] = native["rain"]["spin_ms"] + round(layer["start_ms"] / 3)
                            elapsed = 0
                            for frame in layer["frames"]:
                                elapsed += frame["delay"]
                                frame["delay"] = max(1, round(elapsed / 3) - round((elapsed - frame["delay"]) / 3))
                        part["tracks"].extend(spin)
                        part["life_ms"] = native["rain"]["explode_ms"]
                    else:
                        part["tracks"].extend(tracks(rain_end))
                        # sound() 按事件共享查询结果，禁止修改缓存里的空音轨。
                        part["frames"][0]["sounds"] = part["frames"][0]["sounds"] + native["rain"]["sound"]
                        part["life_ms"] = sum(delay(f) for f in frames(rain_end))
                if slug == "magicswordshoot" and base.endswith("_loop"):
                    part["hit_interval_ms"] = native["projectile"]["interval_ms"]
                if base == "flash2":
                    # sq_GetAccel 以动作全长为时限。工程映射成对象匀加速，保留逐帧原生盒。
                    clips[name]["single_hit"] = True
                    part["body_frame"] = (0, 1, 2, 6)[len(objects)]
                    if len(objects) == 3:
                        part["requires_mastery"] = "blademastery"
                    part["motion_ms"] = sum(f["delay"] for f in part["frames"])
                    part["accelerate_x"] = native["static_data"][1]
                    part["motion_velocity"] = [0, 0]
                    part["attack_origin_y"] = 0 if len(objects) == 2 else 10
                if base == "dragonupexcutting":
                    part["body_frame"] = 3
                    part["offset_x"] = native["dash"]["offset_x"]
                    if not objects:
                        count = int(native["static_data"][0])
                        interval = sum(f["delay"] for f in part["frames"]) // 2 // count
                        part.update(life_ms=1000, hit_interval_ms=interval, max_pulses=count)
                    elif sound("SPOUT_EXP") and not any("SPOUT_EXP" in f["sounds"] for t in part["tracks"] for f in t["frames"]):
                        part["frames"][0]["sounds"].append("SPOUT_EXP")
                if base == "thunderslashair3":
                    part["body_frame"] = 11
                    part["at_target"] = True
                if name == "hangoverattack_body":
                    # po_ChangQing_751675335_ATSwordmanexo 的 238/1 同步缩放斩击和三轴攻击盒，前景独立。
                    for layer in part["tracks"]:
                        for frame in layer["frames"]:
                            frame["rate"] = [value * 0.8 for value in frame["rate"]]
                    for frame in part["frames"]:
                        frame["attack_box"] = [[round(v * 0.8) for v in box] for box in frame["attack_box"]]
                    part["tracks"].extend(tracks(OBJ + "athangover/attack_front_00.ani"))
                if slug == "devilslash":
                    part["trigger_frame"] = 10 if base == "devilslash3degree" else 0
                    if base == "devilslashmultiattack":
                        part["hit_interval_ms"] = 100
                        native["dash"]["duration_ms"] = sum(clips["devilslashdash"]["delay"])
                objects.append(part)
            if name == "groupdance":
                objects = demons(native)
            # 飞花逐月蓄力只有表现。实际攻击在下一段 619，不能再把特效的盒当攻击。
            if not any(clips[name]["attack_box"].values()) and not objects and name != "moonlightslash_finish":
                for part in parts:
                    src = part["ani"]
                    if src in archive.index and any(f["attack_box"] for f in frames(src)):
                        objects.append(attack(src, part["start_ms"], False))
                        break
            if objects:
                native["objects"][name] = objects
            for stem in dict.fromkeys([BODY_ATK.get(base, base), base.removesuffix("_body"), slug]):
                src = "character/swordman/atattackinfo/" + stem + ".atk"
                if src in archive.index:
                    atk = {t: v[0] if len(v) == 1 else v for t, v in archive.sections(read(src), "cp950") if v and not t.startswith("/")}
                    if isinstance(atk.get("hit wav"), str):
                        sound(atk["hit wav"])
                    attack_info[name] = dict(atk, source=src)
                    bindings[name] = src
                    bind_attack(src)
                    break
            for i, part in enumerate(objects):
                if "clone" in part:
                    continue
                if base in OBJECT_ATK:
                    stem = OBJECT_ATK[base][i]
                    atk_path = (ATK + stem[5:] if stem.startswith("body:") else PO_ATK + stem) + ".atk"
                else:
                    atk_path = bindings.get(name)
                if not atk_path:
                    issues.add("对象无 ATK:" + name)
                    continue
                bind_attack(atk_path)
                part["attacks"] = [dict(source=atk_path)]
            if any(clips[name]["attack_box"].values()) and name not in bindings:
                issues.add("身体无 ATK:" + name)
        if attack_info:
            entry["atk"] = attack_info
        missing_animations = sorted(i[4:] for i in issues - previous_issues if i.startswith("ANI:"))
        if missing_animations:
            native["missing_source_animations"] = missing_animations
        timeline["skills"][key] = native
        objects = [obj for group in native["objects"].values() for obj in group]
        visual = [p for group in native["animations"].values() for p in group] + [t for obj in objects for t in obj["tracks"]]
        visual.extend(t for phase_map in native.get("variant_animations", {}).values() for arr in phase_map.values() for t in arr)
        visual.extend(t for arr in native.get("slash_tracks", {}).values() for t in arr)
        visual.extend(t for arr in native.get("rain_elements", {}).values() for t in arr)
        visual.extend(native.get("wire", []) + native.get("anchor", []))
        events = {i for n in phases for group in clips[n].get("sounds", {}).values() for i in group}
        events.update(i for t in visual for f in t["frames"] for i in f.get("sounds", []))
        events.update(e["id"] for field in ("frame_audio", "audio") for group in native.get(field, {}).values() for e in group)
        events.update(native.get("slash_voice", []))
        events.update(native.get("swing", []))
        events.update(native.get("drain_sound", []))
        events.update(native.get("rain", {}).get("sound", []))
        events.update(obj["loop_audio"] for obj in objects if "loop_audio" in obj)
        if native.get("loop_audio"):
            events.add(native["loop_audio"])
        images.update(f["img"] for t in visual for f in t["frames"] if f.get("img"))
        channels = {event["channel"] for ident in events for event in sounds["events"].get(ident, []) if event.get("file")}
        if "voice" not in channels:
            native["missing_cast_voice"] = True
            issues.add("未找到独立施放人声:" + slug)
        body_hits = sum(sum(bool(b) for b in clips[n]["attack_box"].values()) for n in phases)
        report[slug] = dict(job=job, body_frames=sum(clips[n]["count"] for n in phases), tracks=len(visual),
                            audio=sorted(events), channels=sorted(channels), body_attack_frames=body_hits,
                            objects=[o["source_ani"] for o in objects], buff=slug in BUFFS)
        print(slug, entry["name"], len(visual), body_hits, len(objects), ",".join(sorted(channels)), " ".join(sorted(events)))

    try:
        if sword_buffs:
            from import_swordsoul_buffs import import_buffs
            import_buffs(archive, read, tree, skills, timeline, report, sound, tracks, adaptations)
        elif handling:
            from import_handling_sword import import_handling
            import_handling(archive, read, skills, timeline, report, import_body, bind_attack, attached, tracks, attack)
        elif gunner:
            from import_gunner_jobs import import_jobs
            import_jobs(archive, read, tree, skills, timeline, clips, bindings, report, issues, sounds,
                        import_body, bind_attack, sound, frames, attached, tracks, attack)
        else:
            for job, plans in PLANS.items():
                expected = {Path(k).stem for k, v in tree["skills"].items()
                            if v["professions"] == [job] and skills[k]["type"] == "[active]"}
                if expected != plans.keys():
                    raise ValueError("转职范围变化 " + str(expected ^ plans.keys()))
                for slug, plan in plans.items():
                    import_skill(job, slug, plan)
    finally:
        archive.file.close()
    # 回收导入器已废弃的单段转职动作，保留未标记的手调、基础和普攻数据。
    previous = {k for k, clip in clips.items() if clip.get("native_job_collision")}
    for name in previous - set(aliases) if not handling else ():
        if clips.get(name, {}).get("native_job_collision"):
            clips.pop(name)
            bindings.pop(name, None)
            for model in weapons["weapon_dir"].values():
                model.pop(name, None)
    weapons["job_collision"] = dict(aliases=aliases)
    # 必须查完当前客户端所有包。只在确无完整 IMG 路径时声明源缺层，不使用 basename 匹配。
    unresolved = images.copy()
    for pack in sorted((client / "ImagePacks2").glob("*.npk")):
        unresolved.difference_update(pack_files(pack))
    for img in sorted(unresolved):
        issues.add("缺图:" + img)
    manifest_data = dict(client=str(client), skills=report, issues=sorted(issues),
                         missing_source_imgs=sorted(unresolved), adaptations=adaptations,
                         weapon_models=equipped_models, weapon_audit=weapon_audit,
                         summon_voices=confirmed_voices,
                         evidence="身体/武器/对象逐帧 ANI 与 ALS，职业阶段、额外挂接和离体出生时序为工程映射",
                         files_sha256=dict(sorted(hashes.items())))
    print("装备武器模型", len(equipped_models), {k: sum(item[k] for item in weapon_audit.values())
                                            for k in next(iter(weapon_audit.values()), {})})
    print("范围", len(report), "动作", len(aliases), "音频 ID", len(ids), "问题", len(issues))
    for issue in sorted(issues):
        print("WARN", issue)
    updated = {
        body: importer.replace_field(original[body], [], "anim_clips", clips),
        catalog: json.dumps(skills, ensure_ascii=False, indent=1),
        effects: json.dumps(timeline, ensure_ascii=False, indent=1),
        weapon: json.dumps(weapons, ensure_ascii=False, separators=(",", ":")),
        manifest: json.dumps(manifest_data, ensure_ascii=False, indent=1),
    }
    if sword_buffs:
        updated.pop(body)
        updated.pop(weapon)
        updated[effects] = original[effects]
        for key in report:
            updated[effects] = importer.replace_field(updated[effects], ["skills"], key, timeline["skills"][key])
    elif handling:
        # 只写剑魂二觉，不动其他转职的旧时间线、武器表或用户摆位。
        key = "skill/swordman/swordman_handlingsword.skl"
        updated.pop(weapon)
        updated[body] = importer.replace_field(original[body], ["anim_clips"], aliases[0], clips[aliases[0]])
        updated[catalog] = importer.replace_field(original[catalog], [], key, skills[key])
        updated[effects] = importer.replace_field(original[effects], ["skills"], key, timeline["skills"][key])
    text = original[audio]
    for field in ("sounds", "events"):
        before = json.loads(original[audio])[field]
        items = {key: sounds[field][key] for key in sorted(ids) if key not in before}
        if field == "events":
            for ident in sorted(PINNED_EVENTS & before.keys() & ids):
                if before[ident] != sounds[field][ident]:
                    text = importer.replace_field(text, [field], ident, sounds[field][ident])
        if items:
            start = text.index("{", text.index('"' + field + '"')) + 1
            extra = json.dumps(items, ensure_ascii=False, indent=2)[1:-2].replace("\n", "\n  ")
            text = text[:start] + extra + "," + text[start:]
    updated[audio] = text
    old_attacks = json.loads(feedback_text)["attacks"]
    for key, value in feedback_data["attacks"].items():
        if old_attacks.get(key) != value:
            feedback_text = importer.replace_field(feedback_text, ["attacks"], key, value)
    feedback_text = importer.replace_field(feedback_text, ["roles", role], "aliases", bindings)
    original[feedback] = feedback.read_text(encoding="utf-8-sig")
    updated[feedback] = feedback_text
    for path, text in updated.items():
        if path in original and original[path].endswith("\n") and not text.endswith("\n"):
            text += "\n"
        result = json.loads(text)
        if path == audio and result != sounds:
            raise ValueError("声音表校验失败")
        if path in original and json.loads(original[path]) == result:
            continue
        if path == manifest and path.exists() and path.read_text(encoding="utf-8") == text:
            continue
        print("写入" if args.write else "预览", path.name, len(text))
        if args.write:
            path.write_text(text, encoding="utf-8", newline="\n")
