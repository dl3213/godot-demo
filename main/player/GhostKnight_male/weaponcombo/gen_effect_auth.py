# -*- coding: utf-8 -*-
"""weaponcombo「其余武器特效」权威生成器（2026-10-02）。

背景：旧扁平 57 条来自 effect-anims 对 **_整个** effect/animation/weaponcombo/ 目录的枚举，
与「哪一段真的用哪条特效」无关；重建时按名字硬连（devlog 记过教训）。

本脚本只按**权威源**取每段的特效 .ani：
  · ssword ：attack.nut `case 0`（getWeaponSubType）→ 段0/1/2 = short_new_01/02/03.ani
  · club   ：character/swordman/animation/weaponcomboblunt{1..4}.ani.als → reslash_blunt*（.als 是唯一层声明）
  · hsword ：被动对象 24370（attack.nut `case 3` 发出）播放 weaponcomboheavywind/ura_ls_wind；
             段1 = ura_ls_wind.ani；段0 = heavy.ani（该段唯一候选 .ani，未见他处绑定，标注 soft）
  · beamsword：**留白**——PVF 全库（character/swordman + passiveobject）无任何脚本/.als 引用 light 特效，
             用户 2026-10-02 决定不接（待查客户端硬编码）。

输出：逐段 {anims, offsets, frame_picks}（与已落地太刀块同构；不含 delays/frame_delays，保持口径一致）。
"""
import os
import json
import importlib.util

spec = importlib.util.spec_from_file_location("m", "tools/dnf/dnf_tools.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

EFF = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/swordman/effect/animation/weaponcombo"
ATLAS = "main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json"
OUT = "main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_auth.json"

# 段 → 权威源 .ani 列表（顺序 = 层顺序）
SEG_FILES = {
    "ssword": [
        ["short_new_01.ani"],
        ["short_new_02.ani"],
        ["short_new_03.ani"],
    ],
    "club": [
        ["reslash_blunt00_wind_front.ani"],
        ["reslash_blunt01_wind_back.ani", "reslash_blunt01_wind_front.ani"],
        ["reslash_blunt02_wind_back.ani", "reslash_blunt02_wind_front.ani",
         "reslash_blunt02_slash03.ani", "reslash_blunt02_slash02.ani", "reslash_blunt02_slash01.ani"],
        ["reslash_blunt03_wind_front.ani"],
    ],
    "hsword": [
        ["heavy.ani"],
        ["ura_ls_wind.ani"],
    ],
}

atlas = json.load(open(ATLAS, encoding="utf-8"))


def parse(fn):
    """→ (img, x, y, frame_picks, frame_delays)。frame_picks = IMG 组内相对帧号（只收 atlas 内 >1px 的实帧）。"""
    data = open(os.path.join(EFF, fn), "rb").read()
    _sprites, frames = m.ParseAniTool.parse_ani(data)
    img = None
    picks = []
    fds = []
    for f in frames:
        nm = (f.get("path") or "").replace("\\", "/").split("/")[-1]
        if nm.endswith(".img"):
            nm = nm[:-4]
        if img is None and nm and nm != "?":
            img = nm
        if nm in atlas["anims"]:
            a = atlas["anims"][nm]
            fd = atlas["frames"][a["start"] + f["param"]]
            # 保留完整帧序（含重复帧，如 ura_ls_wind 的 0,1,2,3,0,1,2,3；loader 会跳过 ≤1px 占位帧）
            if fd["w"] > 1 and fd["h"] > 1:
                picks.append(f["param"])
                fds.append(int(f["delay"]) if f["delay"] is not None else 60)
    return img, int(frames[0].get("x") or 0), int(frames[0].get("y") or 0), picks, fds


out = {}
for w, segs in SEG_FILES.items():
    out[w] = []
    for files in segs:
        e = {"anims": [], "offsets": [], "frame_picks": []}
        for fn in files:
            img, x, y, picks, _fds = parse(fn)
            if img is None or not picks:
                print("  [警告] %s 解析空：%s" % (w, fn))
                continue
            e["anims"].append(img)
            e["offsets"].append([x, y])
            e["frame_picks"].append(picks)
        out[w].append(e)

json.dump(out, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent="\t")
for w, segs in out.items():
    print("=== %s (%d 段)" % (w, len(segs)))
    for i, s in enumerate(segs):
        print("  seg%d anims=%s picks=%s off=%s" % (i, s["anims"], s["frame_picks"], s["offsets"]))
print("\n[saved]", OUT)
