"""从当前客户端核对觉醒触发、默认皮肤和逐帧演出。只通过 dnf_tools.py 运行。"""
import argparse
import hashlib
import json
import re
import struct
from pathlib import Path

# 转职顺序与职业树一致。二觉由脚本决定实际路径，一觉只选本职业的默认皮肤。
ROLES = {
    "GhostKnight_male": ("Swordman", [
        (86, "ghost_weapon", 246), (87, "ghost_soul", 241),
        (85, "ghost_berserker", 231), (88, "ghost_asura", 244)]),
    "GhostKnight_female": ("ATSwordman", [
        (142, "atghost_swordmaster", 141), (221, "atghost_vegabond", 226),
        (160, "atghost_demonslayer", 166), (74, "atghost_darktempler", 81),
        (246, "atghost_blade", 234)]),
    "Gunner_female": ("ATGunner", [
        (100, "atgunner_ranger", 239), (97, "atgunner_launcher", 235),
        (96, "atgunner_mecha", 249), (98, "atgunner_spitfire", 244)]),
}


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args(argv)
    root = Path(api["PROJ_ROOT"])
    cfg = json.loads((root / "config/skill_asset_source.json").read_text("utf-8-sig"))
    client = Path(cfg["client_root"]).resolve()
    if cfg["npk_source"] != "client" or client != Path("C:/Workspace/game/神迹新生/客户端20260316/DNF").resolve():
        raise ValueError("仅接受当前神迹新生客户端")
    archive = api["ImportChrAttributesTool"].Archive(client / "Script.pvf")
    outputs = {}

    def read(path):
        raw = archive.read(path)
        evidence[path] = hashlib.sha256(raw).hexdigest()
        return raw

    def script(path):
        return read("sqr/" + path + ".nut").decode("cp950", "replace")

    try:
        for role, (job, entries) in ROLES.items():
            folder = root / "main/player" / role
            tree = json.loads((folder / (role + "_skill_tree.json")).read_text("utf-8-sig"))["skills"]
            evidence, skills, table = {}, {}, {}
            raw = read("skill/" + job.lower() + "skill.lst")
            for i in range(2, len(raw) - 9, 10):
                number, idx = struct.unpack_from("<ixi", raw, i + 1)
                start, end = struct.unpack_from("<II", archive.strings, 4 + 4 * idx)
                name = archive.strings[4 + start:4 + end].decode("cp950", "replace").lower()
                table[number] = "skill/" + name.replace("\\", "/")
            trigger = script("apjh/useskill_before").split("function useSkill_before_" + job + "(")[1].split("function ")[0]
            cut = script("ui/cutscene/cutin_function").split("function draw" + job + "CutinUI(")[1].split("function ")[0]
            offset = int(re.search(r"CFG_UI_AWAKE2_CUTIN_OFFSETX\s*<-\s*(\d+)", script("dnf_enum_header"))[1])
            skin = script("ui/skinstorage/skinstorage_header")
            if "sq_SetFrameDelayTime(ani, 0, 1000)" not in script("ui/cutscene/ultimate_function"):
                raise ValueError("一觉时长变化")
            reverse = re.findall(r"AWAKE_SKILL_ID == (\d+)", cut.partition("CFG_UI_AWAKE2_CUTIN_OFFSETX > 0")[2])
            for growth, (first, default, second) in enumerate(entries, 1):
                for number, event in ((first, "ULTIMATE"), (second, "AWAKE")):
                    key = table[number]
                    if tree.get(key, {}).get("professions") != [growth]:
                        raise ValueError("转职映射变化 " + key)
                    if not re.search(r"skillIndex == %d\b[^{}]*\{[^{}]*%s_SKILL_ID = skillIndex" % (number, event), trigger):
                        raise ValueError("觉醒触发变化 " + key)
                    if number == first:
                        path = "common/cutscene/ultimateskillani/" + default + ".ani"
                        if path not in skin:
                            raise ValueError("一觉皮肤变化 " + key)
                        info = dict(slide_ms=100, slide_px=400)
                    else:
                        path = re.search(r'AWAKE_SKILL_ID == %d\)\s*\{?[^{}]*?"([^"]+\.ani)"' % number, cut)[1]
                        info = dict(offset_x=offset, reverse_offset=str(number) in reverse)
                    raw = read(path)
                    source = api["ParseAniTool"].parse_ani(raw)[1]
                    if not source or len(source) != int.from_bytes(raw[:2], "little") or path[:-4] + ".als" in archive.index:
                        raise ValueError("立绘帧或附加层变化 " + path)
                    frames = []
                    for f in source:
                        if f["sound"]:
                            raise ValueError("立绘声画变化 " + path)
                        frames.append(dict(img="" if f["path"] in ("", "?") else "sprite/" + f["path"].lower().replace("\\", "/"),
                                           index=f["param"], delay=1000 if number == first else max(1, f["delay"]),
                                           pos=[f["x"], f["y"]], rate=[f["rx"], f["ry"]], rgba=f["rgba"],
                                           rotation=f["rotation"], blend=f["graphic_effect"], flip=f["flip_type"], sounds=[]))
                    track = dict(ani=path, start_ms=0, layer=10000, frames=frames)
                    skills[key] = dict(skill_no=number, tracks=[track], **info)
            outputs[folder / "native_awakening.json"] = dict(skills=skills, files_sha256=evidence)
    finally:
        archive.file.close()
    for path, data in outputs.items():
        if path.exists() and json.loads(path.read_text("utf-8-sig")) == data:
            continue
        print("写入" if args.write else "预览", path.parent.name, len(data["skills"]))
        if args.write:
            path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", "utf-8", newline="\n")
