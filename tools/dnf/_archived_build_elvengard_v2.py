# == DISABLED (2026-08-29) ==
# 全量生成器已废弃：曾覆盖用户在编辑器的调整。
# 场景修改一律 surgical edit；本文件仅存档，禁止运行。
#!/usr/bin/env python3
"""Elvengard 主城 tscn 生成 v3: 修正背隙/路缝/左上对齐（相机 540,300；far/mid y=0；草带贴底；路面单帧连排）"""
import os

A = 'res://main/scene/Elvengard/assets'
lines = ['[gd_scene format=3]', '']
ext = [
    ('Script', 'res://main/scene/Elvengard/Elvengard.gd', '1'),
    ('Texture2D', A + '/01far1_png/0000.png', '2'),
    ('Texture2D', A + '/01mid1_png/0000.png', '3'),
    ('Texture2D', A + '/01tile03_png/0000.png', '4'),
    ('Texture2D', A + '/egseriahouse_png/0000.png', '5'),
    ('PackedScene', 'res://main/npc/Linus/Linus.tscn', '6'),
    ('PackedScene', 'res://main/npc/DJ/DJ.tscn', '7'),
    ('AudioStream', 'res://assets/dnf/elvengard/forest_town.ogg', '8'),
    ('SpriteFrames', A + '/blacksmith_frames.tres', '9'),
    ('SpriteFrames', A + '/flags_frames.tres', '10'),
    ('SpriteFrames', A + '/gate_new_glow_frames.tres', '11'),
    ('SpriteFrames', A + '/eventcircle_frames.tres', '13'),
    ('SpriteFrames', A + '/seriahousewave_frames.tres', '26'),
    ('SpriteFrames', A + '/seriahousewave01_frames.tres', '27'),
    ('Texture2D', A + '/elvenpath_png/0002.png', '14'),
    ('Texture2D', A + '/elvenpath_png/0003.png', '29'),
    ('Texture2D', A + '/01obj009_png/0000.png', '15'),
    ('Texture2D', A + '/01obj102_png/0000.png', '16'),
    ('Texture2D', A + '/elvenltw_png/0000.png', '17'),
    ('Texture2D', A + '/elvenrdg_png/0000.png', '18'),
    ('Texture2D', A + '/sign9_png/0000.png', '19'),
    ('Texture2D', A + '/block1_png/0000.png', '20'),
    ('Texture2D', A + '/flags_png/0000.png', '23'),
    ('Texture2D', A + '/01obj006_png/0000.png', '24'),
    ('Texture2D', A + '/elvengardobject02_png/0000.png', '25'),
]
for t, p, i in ext:
    lines.append('[ext_resource type="%s" path="%s" id="%s"]' % (t, p, i))
lines.append('')
lines.append('[sub_resource type="RectangleShape2D" id="RectEntrance"]')
lines.append('size = Vector2(68, 135)')
lines.append('')
lines.append('[node name="Elvengard" type="Node2D"]')
lines.append('script = ExtResource("1")')
lines.append('')
# 远山/密林（background pos 80 补偿 → y=0 起，左上对齐）
lines.append('[node name="FarLayer" type="Node2D" parent="."]')
lines.append('z_index = -10')
for i in range(4):
    lines.append('')
    lines.append('[node name="Far%d" type="Sprite2D" parent="FarLayer"]' % i)
    lines.append('position = Vector2(%d, 0)' % (i * 640))
    lines.append('texture = ExtResource("2")')
    lines.append('centered = false')
lines.append('')
lines.append('[node name="MidLayer" type="Node2D" parent="."]')
lines.append('z_index = -7')
for i in range(4):
    lines.append('')
    lines.append('[node name="Mid%d" type="Sprite2D" parent="MidLayer"]' % i)
    lines.append('position = Vector2(%d, 0)' % (i * 640))
    lines.append('texture = ExtResource("3")')
    lines.append('centered = false')
    if i % 2 == 1:
        lines.append('flip_h = true')
lines.append('')
# 地面：草带（顶=密林底 300 无缝）+ 底排翻转补缝 + 灰石路带（block1 单帧连排）
lines.append('[node name="GroundLayer" type="Node2D" parent="."]')
lines.append('z_index = -4')
for i in range(12):
    lines.append('')
    lines.append('[node name="G%d" type="Sprite2D" parent="GroundLayer"]' % i)
    lines.append('position = Vector2(%d, 300)' % (i * 224))
    lines.append('texture = ExtResource("4")')
    lines.append('centered = false')
for i in range(12):
    lines.append('')
    lines.append('[node name="Gf%d" type="Sprite2D" parent="GroundLayer"]' % i)
    lines.append('position = Vector2(%d, 690)' % (i * 224 + 112))
    lines.append('rotation = 3.14159')
    lines.append('texture = ExtResource("4")')
    lines.append('centered = false')
lines.append('')
lines.append('[node name="RoadLayer" type="Node2D" parent="."]')
lines.append('z_index = -3')
for i in range(12):
    lines.append('')
    lines.append('[node name="R%d" type="Sprite2D" parent="RoadLayer"]' % i)
    lines.append('position = Vector2(%d, 399)' % (i * 224))
    lines.append('texture = ExtResource("20")')
    lines.append('centered = false')


def sprite(name, parent, x, y, tex, z=None, flip=False):
    lines.append('')
    lines.append('[node name="%s" type="Sprite2D" parent="%s"]' % (name, parent))
    if z is not None:
        lines.append('z_index = %d' % z)
    lines.append('position = Vector2(%f, %f)' % (x, y))
    if flip:
        lines.append('flip_h = true')
    lines.append('texture = ExtResource("%s")' % tex)
    lines.append('centered = false')


def anim(name, parent, x, y, tres, z=None):
    lines.append('')
    lines.append('[node name="%s" type="AnimatedSprite2D" parent="%s"]' % (name, parent))
    if z is not None:
        lines.append('z_index = %d' % z)
    lines.append('position = Vector2(%f, %f)' % (x, y))
    lines.append('sprite_frames = ExtResource("%s")' % tres)
    lines.append('animation = &"idle"')


lines.append('')
lines.append('[node name="Decorations" type="Node2D" parent="."]')
lines.append('')
# 树门三件套组装为单一节点 TreeGate（整体移动只需改此处 position）
lines.append('')
lines.append('[node name="TreeGate" type="Node2D" parent="Decorations"]')
lines.append('position = Vector2(800, 215)')
lines.append('')
lines.append('[node name="SeriaGate" type="Sprite2D" parent="Decorations/TreeGate"]')
lines.append('z_index = -5')
lines.append('texture = ExtResource("5")')
# 门内蓝漩涡 = SeriaHouseWave00/01（主城表 SeriaLight00/01 权威素材）
lines.append('')
lines.append('[node name="WaveA" type="AnimatedSprite2D" parent="Decorations/TreeGate"]')
lines.append('z_index = 1')
lines.append('position = Vector2(-5, 75)')
lines.append('sprite_frames = ExtResource("26")')
lines.append('animation = &"idle"')
lines.append('')
lines.append('[node name="WaveB" type="AnimatedSprite2D" parent="Decorations/TreeGate"]')
lines.append('z_index = 1')
lines.append('position = Vector2(-5, 75)')
lines.append('sprite_frames = ExtResource("27")')
lines.append('animation = &"idle"')
# 进房碰撞区并入 TreeGate（TreeGate=SeriaHouse 一体）
lines.append('')
lines.append('[node name="EntranceArea" type="Area2D" parent="Decorations/TreeGate"]')
lines.append('position = Vector2(79, 83)')
lines.append('')
lines.append('[node name="EntranceCollision" type="CollisionShape2D" parent="Decorations/TreeGate/EntranceArea"]')
lines.append('position = Vector2(-2, -3)')
lines.append('shape = SubResource("RectEntrance")')
# 铁匠铺整组（320x168 中心 340,325, 装饰层顶）
anim('Blacksmith', 'Decorations', 340, 325, '9', z=-1)
# 蓝旗（flags.ani 单帧子0, 480,245）
sprite('Flag', 'Decorations', 480, 245, '23', z=1)
# 红框1：绿黄横幅+青苔石柱一体组（elvenltw 151x221, 左上 (30,170)）
sprite('Stele', 'Decorations', 30, 170, '17', z=-1)
# 路牌（表位 1061,300；初始屏边缘外，161049 无 → 移除）
# 副门白石拱（161049 无 → 移除）
# 树门右侧大树（1050,165）
sprite('BigTree', 'Decorations', 1050, 165, '16', z=-6)
# 石蘑菇（650,370 / 1030,370）
sprite('StoneMush', 'Decorations', 650, 370, '15', z=-1)
sprite('StoneMushB', 'Decorations', 1030, 370, '15', z=-1)
# 石碑（已并入 Stele 一体组）
# 塔红旗（900,300）
sprite('TowerFlag', 'Decorations', 900, 300, '25', z=-1)
# —— 用户手动调整组（基准=用户编辑器值，重建保留）——
sprite('RoadSign', 'Decorations', 1027, 131, '19', z=-1)
sprite('RdgHouse', 'Decorations', 2372, 114, '18', z=-2)
sprite('Sgate', 'Decorations', 1052, 470, '14', z=-1)
# Sgate 贴门光特效（elvenpath 0003, 相对拱门偏移 +14,+11 精确贴合）
sprite('SgateFx', 'Decorations', 1066, 481, '29', z=1)

lines.append('')
lines.append('[node name="Linus" parent="." instance=ExtResource("6")]')
lines.append('position = Vector2(445, 300)')
lines.append('')
lines.append('[node name="DJ" parent="." instance=ExtResource("7")]')
lines.append('position = Vector2(1335, 300)')
lines.append('')
lines.append('[node name="PlayerContainer" type="Node2D" parent="."]')
lines.append('')
lines.append('[node name="Camera2D" type="Camera2D" parent="."]')
lines.append('position = Vector2(559.5, 300)')
lines.append('position_smoothing_enabled = true')
lines.append('')
lines.append('[node name="BGM" type="AudioStreamPlayer" parent="."]')
lines.append('stream = ExtResource("8")')
lines.append('volume_db = -10.0')
lines.append('autoplay = true')

out = os.path.join(r'C:\Workspace\4dev\godot\godot-demo\main\scene\Elvengard', 'Elvengard.tscn')
with open(out, 'w', encoding='utf-8', newline='') as f:
    f.write('\n'.join(lines) + '\n')
print('tscn v3 written')
