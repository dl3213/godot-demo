"""Blender 后台专用。只接受本地 GLB，按原骨架采样，输出正交图集和脚底锚点。"""
import bpy
import bmesh
import hashlib
import json
import math
import sys
from pathlib import Path

import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/league/Yasuo"
SCALE = 66
# 名称、源动作、采样数、起止帧。普通攻击压短源动作的长保持段。
CLIPS = {
    "idle": ("Idle1_raw", 100, 0, 400),
    "idle_b": ("Idle2_raw", 64, 0, 253),
    "ready": ("Idle_Out", 62, 0, 123),
    "sheathe": ("sheath_idle", 24, 0, 45),
    "walk_drawn": ("Run_Out_Loop", 27, 0, 27),
    "walk_sheathe": ("Sheath_Run", 53, 0, 53),
    "run_sheathed": ("Run_Fast_raw", 35, 0, 35),
    "run_sheathe": ("Sheath_Run_Haste", 58, 0, 58),
    "joke": ("Joke", 78, 0, 232),
    "taunt": ("Taunt", 74, 0, 221),
    "laugh": ("Laugh", 48, 0, 120),
    "walk": ("run1_raw", 27, 0, 27),
    "run": ("Run_Fast_Loop", 30, 0, 30),
    "cut": ("Attack_First", 16, 0, 24),
    "rise": ("Attack2", 16, 0, 24),
    "cleave": ("Attack3", 18, 0, 24),
    "chop": ("Attack4", 18, 0, 26),
    "thrust": ("Spell1A", 20, 0, 25),
    "thrust_b": ("Spell1B", 20, 0, 25),
    "storm": ("Spell1C", 20, 0, 27),
    "spin": ("Spell1_Dash", 24, 0, 30),
    "wall": ("Spell2_BASE", 20, 0, 21),
    "dash": ("Spell3", 16, 0, 19),
    "finish": ("Spell4", 42, 0, 41),
    # GLB 没有 DNF 的起跳、后跳、空中普攻、受击，取本模型动作片段映射。
    "jump": ("Spell4", 18, 3, 14),
    "fall": ("Run_Fast_Loop", 14, 19, 5),
    "air": ("Attack4", 16, 2, 24),
    "hurt": ("Death", 10, 0, 12),
    "down": ("Death", 44, 0, 89),
}
# 吹笛的过渡和循环必须在剔除乐器网格之前采样。
FLUTE = {
    "flute_in": ("Dance_IN_RAW", 57, 0, 114),
    "flute": ("Dance_LOOP_Raw", 91, 0, 272),
}
LOOPS = {"idle", "idle_b", "walk", "walk_drawn", "run", "run_sheathed", "flute"}


def orientation(angle, tilt=8, mirror=True):
    flip = Matrix.Diagonal(Vector((-1 if mirror else 1, 1, 1, 1)))
    return flip @ Matrix.Rotation(math.radians(tilt), 4, "X") @ Matrix.Rotation(math.radians(angle), 4, "Z")


def render(path, width, height, scale, samples):
    camera.data.ortho_scale = max(width, height) / scale
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.cycles.samples = samples
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def sample(name, frame):
    rig.animation_data.action = bpy.data.actions[name]
    scene.frame_set(int(frame), subframe=frame - int(frame))
    evaluated = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
    geo = bpy.data.meshes.new_from_object(evaluated)
    ob = bpy.data.objects.new(name, geo)
    scene.collection.objects.link(ob)
    return ob


def dispose(ob):
    geo = ob.data
    bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.meshes.remove(geo)


def portrait():
    # 选角立绘面向左侧标题，头像以头部骨骼为构图中心。
    ob = sample("Idle1_raw", 0)
    matrix = orientation(305, 4, False)
    ob.matrix_world = Matrix.Translation((-0.28, 0, -0.86)) @ matrix
    render(OUT / "standing.png", 850, 860, 420, 24)
    head = matrix @ rig.pose.bones["Head"].head
    ob.matrix_world = Matrix.Translation((-head.x, 0, -head.z-0.02)) @ matrix
    render(OUT / "face.png", 60, 54, 78, 24)
    dispose(ob)


def bake(key, action, count, start, end):
    objects, bones = [], []
    limits = []
    loop = key in LOOPS
    for i in range(count):
        t = i / (count if loop else count - 1)
        frame = start + (end - start) * t
        ob = sample(action, frame)
        # 跳跃、追击高度交给游戏。去掉同一高度的二次抬升，保留模型弯腰和腾空姿态。
        rise = max(0, rig.pose.bones["Root"].head.z - 1.0) if key in ("jump", "finish") else 0
        # 取笛转身时缓慢绕至面向观众的一侧，循环中保持机位并将坐姿移回脚底锚点。
        turn = 0.0
        if key in FLUTE:
            turn = 1.0 if key == "flute" else min(1.0, frame / 61)
            turn = turn*turn*(3-2*turn)
        matrix = Matrix.Translation((-0.56*turn, 0, -rise)) @ orientation(292-64*turn)
        ob.matrix_world = matrix
        objects.append(ob)
        verts = np.empty(len(ob.data.vertices)*3, dtype=np.float32)
        ob.data.vertices.foreach_get("co", verts)
        v = verts.reshape(-1, 3) @ np.array(matrix)[:3, :3].T + np.array(matrix)[:3, 3]
        limits.append((v[:, 0].min(), v[:, 0].max(), v[:, 2].min(), v[:, 2].max()))
        points = [matrix @ rig.pose.bones[name].head for name in ("R_Hand","Cstm_Buffbone_Weapon_Tip")]
        bones.append([round(value*SCALE) for p in points for value in (p.x, -p.z)])
    # 宽度关于原点对称，面朝左翻转不需要重算偏移。每张图集固定一个脚底基线。
    left, right, low, high = np.array(limits).T
    radius = math.ceil(max(-left.min(), right.max())*SCALE)+4
    top = math.ceil(high.max()*SCALE)+4
    bottom = math.ceil(max(0, -low.min())*SCALE)+4
    w, h = 2*radius, top+bottom
    cols = min(10, math.ceil(math.sqrt(count*h/w)))
    rows = math.ceil(count/cols)
    for i, ob in enumerate(objects):
        x = (i % cols + 0.5 - cols/2)*w
        z = (rows/2 - i//cols)*h - top
        ob.location += Vector((x/SCALE, 0, z/SCALE))
    render(OUT / (key+".png"), cols*w, rows*h, SCALE, 10)
    for ob in objects:
        dispose(ob)
    return {"source":action, "span":[start, end], "loop":loop, "count":count, "columns":cols,
            "cell":[w,h], "baseline":top, "sword":bones}


if not bpy.app.background or "--" not in sys.argv:
    raise RuntimeError("请在 Blender 后台指定本地 GLB")
source = Path(sys.argv[sys.argv.index("--")+1]).resolve(strict=True)
if "--preview" in sys.argv:
    OUT = ROOT / ".tmp/yasuo_preview"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30
bpy.ops.import_scene.gltf(filepath=str(source))
rig = bpy.data.objects["Skeleton"]
mesh = bpy.data.objects["Meshes"]
rig.animation_data.use_nla = False
rig.animation_data.action = bpy.data.actions["Idle1_raw"]
scene.frame_set(0)
scene.frame_start, scene.frame_end = 0, 400
scene.render.engine = "CYCLES"
scene.render.film_transparent = True
scene.cycles.max_bounces = 0
scene.cycles.use_denoising = False
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.resolution_percentage = 100
scene.render.dither_intensity = 0
scene.view_settings.view_transform = "Standard"
scene.view_settings.exposure = 0.8
bpy.ops.object.camera_add(location=(0,-12,0), rotation=(math.pi/2,0,0))
camera = bpy.context.object
camera.data.type = "ORTHO"
scene.camera = camera
OUT.mkdir(parents=True, exist_ok=True)
(OUT / ".gdignore").touch()
# 先存完整源工程，保留笛子、所有备用动作和贴图。烘焙副本只画战斗时可见的网格。
camera.matrix_world = orientation(292,8,False).inverted() @ Matrix.Translation((0,0,0.9)) @ camera.matrix_world
camera.data.ortho_scale = 4.5
scene.cycles.samples = 12
bpy.ops.file.pack_all()
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "Yasuo.blend"), compress=True)
camera.location = (0,-12,0)
camera.rotation_euler = (math.pi/2,0,0)
mesh.hide_render = True
flute = {k:bake(k,*spec) for k,spec in FLUTE.items()}
bm = bmesh.new()
bm.from_mesh(mesh.data)
hidden = [f for f in bm.faces if "Instrument" in mesh.material_slots[f.material_index].name]
bmesh.ops.delete(bm, geom=hidden, context="FACES")
bm.to_mesh(mesh.data)
bm.free()
portrait()
data = {"file":source.name, "sha256":hashlib.sha256(source.read_bytes()).hexdigest(),
        "actions":[a.name for a in bpy.data.actions], "scale":SCALE,
        "audio":[], "vfx":[], "mapping":{"jump":"Spell4","fall":"Run_Fast_Loop","hurt":"Death","air":"Attack4"},
        "clips":{**{k:bake(k,*spec) for k,spec in CLIPS.items()}, **flute}}
(OUT / "atlas.json").write_text(json.dumps(data,ensure_ascii=False, separators=(",",":"))+"\n",encoding="utf8")
print("YASUO BAKE", len(data["clips"]), sum(a["count"] for a in data["clips"].values()))

