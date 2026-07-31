#!/usr/bin/env python3
"""构建女枪手游戏配置：Gunner_female.json + equip/*.json。

- anim_clips 从 atanimation/*.ani 解析（gg_body 装备版）
- body_coords 从提取的 body_coords.json
- equipment 引用默认套装（0000）
用法: python tools/build_gunner_config.py
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from build_gunner_anims import STATE_MAP, LOOP_ANIMS
from parse_ani import parse_ani

CHAR = "Gunner_female"
ANI_DIR = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/character/gunner/atanimation"
PROJ = r"C:/Workspace/4dev/godot/godot-demo"
ASSET_DIR = f"res://assets/dnf/{CHAR}/"

# 套装 → 层 → layer_variation（z 序，低=底层）
LAYER_VARIATION = {"a": 1800, "b": 900, "c": 2300, "d": 2500}


def build_anim_clips():
    clips = {}
    for state, ani_name in STATE_MAP.items():
        if not ani_name:
            continue
        p = os.path.join(ANI_DIR, ani_name + ".ani")
        if not os.path.exists(p):
            print(f"  [缺] {state} <- {ani_name}.ani")
            continue
        _, frames = parse_ani(open(p, 'rb').read())
        if not frames:
            continue
        params = [f['param'] for f in frames]
        delays = [f['delay'] for f in frames if f['delay']]
        start, end = min(params), max(params)
        count = end - start + 1
        real = [d for d in delays if d < 1000]
        fps = round(1000 / (sum(real) / len(real)), 2) if real and count > 1 else 8.0
        clips[state] = {
            "dir": "basic/" + ani_name,
            "start": start, "count": count, "fps": fps,
            "loop": state in LOOP_ANIMS,
        }
    return clips


def build_equip_json():
    """从提取的目录结构生成 equip/{part}.json（包含 base + 全部觉醒套装）"""
    for part in ["coat", "cap", "hair", "face", "neck", "pants", "belt", "shoes"]:
        part_root = os.path.join(PROJ, f"assets/dnf/{CHAR}/equipment/{part}")
        if not os.path.isdir(part_root):
            continue
        data = {}
        for set_id in sorted(os.listdir(part_root)):
            set_dir = os.path.join(part_root, set_id)
            if not os.path.isdir(set_dir):
                continue
            layers = {}
            for layer in sorted(os.listdir(set_dir)):
                coords = os.path.join(set_dir, f"{layer}_coords.json")
                frames = os.path.join(set_dir, layer)
                if not os.path.isdir(frames) or not os.path.isfile(coords):
                    continue
                layers[layer] = {
                    "frames_dir": f"{ASSET_DIR}equipment/{part}/{set_id}/{layer}/",
                    "coords_path": f"{ASSET_DIR}equipment/{part}/{set_id}/{layer}_coords.json",
                    "layer_variation": LAYER_VARIATION.get(layer, 1000),
                }
            if layers:
                data[set_id] = {"id": set_id, "name": set_id, "equ_path": "", "layers": layers}
        if not data:
            continue
        out = os.path.join(PROJ, f"main/player/{CHAR}/equip/{part}.json")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        print(f"  equip/{part}.json: {list(data)}")


def main():
    print("=== 1. anim_clips ===")
    clips = build_anim_clips()
    for k, v in clips.items():
        print(f"  {k}: start={v['start']} count={v['count']} fps={v['fps']}")

    print("=== 2. body_coords ===")
    body_coords = json.load(open(os.path.join(
        PROJ, f"assets/dnf/{CHAR}/equipment/skin/body/body_coords.json"), encoding='utf-8'))['frames']
    print(f"  body_coords: {len(body_coords)} 帧")

    print("=== 3. equip JSON ===")
    build_equip_json()

    print("=== 4. Gunner_female.json ===")
    config = {
        "character_id": "f_gunner",
        "label": "女枪手",
        "config": {
            "character_id": "f_gunner",
            "stats_path": f"res://main/player/{CHAR}/{CHAR}_base.tres",
            "asset_dir": ASSET_DIR,
            "attack_frame_config_path": "res://config/gunner_attack_frames.json",
            "params": {
                "speed": 320.0, "dash_speed": 560.0, "jump_height": 80.0,
                "jump_duration": 0.55, "attack_combo_window": 0.3, "combo_count": 2,
            },
            "collision": {
                "size": [28, 64], "hitbox_size": [55, 38], "hitbox_offset": [40, -30],
            },
            "visual": {
                "body_dir": f"{ASSET_DIR}equipment/skin/body/",
                "shadow_scale": [0.55, 0.25], "shadow_modulate": [0, 0, 0, 0.3],
                "animated_sprite_offset": [0, -40], "shadow_position": [0, 16],
            },
            "state_animations": {
                "IDLE": "Stay", "MOVE": "Move", "MOVE_RUNNING": "Dash", "DASH": "Dash",
                "ATTACK_1": "Attack1", "ATTACK_2": "Attack2",
                "JUMP": "Jump", "JUMP_ATTACK": "JumpAttack",
                "DAMAGE": "Damage1", "DOWN": "Down", "DEAD": "Down",
                "GUARD": "Guard", "REST": "Rest", "SIT": "Sit",
            },
            "state_audio": {},
            "use_equip": True,
            "equipment": {
                "skin": "body",
                "coat": "gg_coat0000", "cap": "gg_cap0000", "hair": "gg_hair0000",
                "face": "", "neck": "", "pants": "gg_pants0000", "belt": "",
                "shoes": "gg_shoes0000", "weapon": "", "growtype": "",
            },
            # 外观预置（default + 4 子职业觉醒套），像男女鬼剑士那样供切换
            "枪手": {
                "coat": "gg_coat0000", "cap": "gg_cap0000", "hair": "gg_hair0000",
                "face": "", "neck": "", "pants": "gg_pants0000", "belt": "",
                "shoes": "gg_shoes0000", "weapon": "", "growtype": "",
            },
            "戰爭女神": {  # 漫游枪手
                "coat": "gg_coat8800", "cap": "gg_cap9900", "hair": "gg_hair8400",
                "face": "gg_face7700", "neck": "gg_neck8600", "pants": "gg_pants8600",
                "belt": "gg_belt7200", "shoes": "gg_shoes8000", "weapon": "", "growtype": "",
            },
            "機械之心": {  # 机械师
                "coat": "gg_coat8500", "cap": "gg_cap9600", "hair": "gg_hair8100",
                "face": "gg_face7400", "neck": "gg_neck8300", "pants": "gg_pants8300",
                "belt": "gg_belt6900", "shoes": "gg_shoes7700", "weapon": "", "growtype": "",
            },
            "沾血薔薇": {  # 弹药专家
                "coat": "gg_coat8900", "cap": "gg_cap10000", "hair": "gg_hair8500",
                "face": "gg_face7800", "neck": "gg_neck8700", "pants": "gg_pants8700",
                "belt": "gg_belt7300", "shoes": "gg_shoes8100", "weapon": "", "growtype": "",
            },
            "重炮掌控者": {  # 枪炮师
                "coat": "gg_coat8600", "cap": "gg_cap9700", "hair": "gg_hair8200",
                "face": "gg_face7500", "neck": "gg_neck8400", "pants": "gg_pants8400",
                "belt": "gg_belt7000", "shoes": "gg_shoes7800", "weapon": "", "growtype": "",
            },
        },
        "anim_clips": clips,
        "body_coords": body_coords,
        "attack_frames": {},
    }
    out = os.path.join(PROJ, f"main/player/{CHAR}/{CHAR}.json")
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(config, f, ensure_ascii=False, indent=1)
    print(f"  已写 {out}")


if __name__ == "__main__":
    main()
