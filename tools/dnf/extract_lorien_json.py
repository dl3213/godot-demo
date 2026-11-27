# -*- coding: utf-8 -*-
"""解析 map/lorien 16 个房间 .map → main/scene/Lorien/dungeon_lorien.json
提取: [animation](装饰+层级+坐标) / [monster](id+坐标+boss标记) / [pathgate pos](左右门)
房宽 = max(gate_r.x, 装饰x, 怪物x, passive x) + 50
池分组: s*=start, 数字=normal, b*/bn*=boss
"""
import io, os, re, json

SRC = r"C:\Workspace\4dev\godot\godot-demo\.tmp\pvf_town\dungeon_lorien"
DST = r"C:\Workspace\4dev\godot\godot-demo\main\scene\Lorien\dungeon_lorien.json"

# 与 Lorien.gd 的 ANI_DEFS 一致（ani名小写 → [贴图, offx, offy]）
ANI_DEFS = {
    "tree0": ["obj101.png", -98, -379],
    "tree1": ["obj102.png", -79, -406],
    "tree2": ["obj103.png", -79, -407],
    "tree3": ["obj102.png", -79, -406],
    "tree4": ["obj101.png", -98, -379],
    "smalltree0": ["obj300.png", -74, -173],
    "smalltree1": ["obj400.png", -74, -173],
    "burnttree0": ["obj105.png", -51, -93],
    "burnttree1": ["obj105.png", -51, -93],
    "burnttree2": ["obj109.png", -76, -160],
    "burnttree3": ["obj109.png", -76, -160],
    "burnttree4": ["obj111.png", -216, -223],
    "burnttree5": ["obj105.png", -51, -93],
    "burnttree6": ["obj111.png", -216, -223],
    "deadtree0": ["obj011.png", -104, -199],
    "deadtree1": ["obj011.png", -104, -199],
    "flower0": ["obj002.png", -33, -56],
    "flower1": ["obj002.png", -11, -50],
    "flower2": ["obj002.png", -11, -50],
    "grass0": ["obj201.png", -77, -50],
    "grass1": ["obj201.png", -77, -50],
    "grass2": ["obj202.png", -97, -66],
    "stone0": ["obj007.png", -21, -31],
    "stone1": ["obj007.png", -21, -31],
    "aniflower": ["obj002.png", -11, -50],
    "stonepillar0": ["obj006.png", -30, -103],
    "stonepillar1": ["obj008.png", -88, -110],
    "stonetower0": ["obj003.png", -22, -54],
    "stonetower1": ["obj004.png", -24, -40],
    "stonetower2": ["obj005.png", -23, -75],
    "stonehead": ["obj009.png", -59, -81],
}


def parse_map(path):
    t = io.open(path, encoding="utf-8", errors="replace").read()
    room = {"decor": [], "monsters": [], "gates": None, "start_area": None}

    # [pathgate pos] 8 个数字：左门x,y 右门x,y 上门x,y 下门x,y
    m = re.search(r"\[pathgate pos\]\s*\n\s*([^\n]+)", t)
    if m:
        v = [float(x) for x in m.group(1).split()]
        room["gates"] = {"left": [v[0], v[1]], "right": [v[2], v[3]],
                         "up": [v[4], v[5]], "down": [v[6], v[7]]}

    # [dungeon start area] x y w h
    m = re.search(r"\[dungeon start area\]\s*\n\s*([^\n]+)", t)
    if m:
        v = [float(x) for x in m.group(1).split()]
        room["start_area"] = v

    # [animation] 行：`Animation/Xxx.ani`	`[layer]`	x	y	z
    for m in re.finditer(r"`Animation/(\w+)\.ani`\s+`\[(\w+)\]`\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)", t):
        ani, layer, x, y, _z = m.group(1).lower(), m.group(2), float(m.group(3)), float(m.group(4)), m.group(5)
        if ani not in ANI_DEFS:
            print("  ! unknown ani:", ani)
            continue
        room["decor"].append([ani, layer, x, y])

    # [monster] 行：id ? 0 x y 0 a b `[fixed]` `[normal|boss]`
    for m in re.finditer(r"^\s(\d+)\t(\d+)\t(\d+)\t([-\d.]+)\t([-\d.]+)\t(\d+)\t(\d+)\t(\d+)\t`\[fixed\]`\t`\[(\w+)\]`", t, re.M):
        mid, x, y, tag = int(m.group(1)), float(m.group(4)), float(m.group(5)), m.group(9)
        room["monsters"].append({"id": mid, "x": x, "y": y, "tag": tag})

    return room


def main():
    files = sorted(f for f in os.listdir(SRC) if f.endswith(".map") and f.startswith("map__lorien__"))
    rooms = {}
    for f in files:
        key = f.replace("map__lorien__", "").replace(".map", "")
        room = parse_map(os.path.join(SRC, f))
        # 房宽推定
        xs = [room["gates"]["right"][0]] if room["gates"] else []
        xs += [d[2] + 250 for d in room["decor"]]          # 装饰 x + 最宽贴图余量
        xs += [mo["x"] + 120 for mo in room["monsters"]]   # 怪物 x + 活动余量
        room["width"] = int(max(xs + [1200]) + 50)
        rooms[key] = room
        gates_str = str(room["gates"]["right"][0]) if room["gates"] else "-"
        print("%-6s w=%-5d decor=%-3d monsters=%d gate_r=%s" % (
            key, room["width"], len(room["decor"]), len(room["monsters"]), gates_str))

    pool = {"start": [], "normal": [], "boss_minor": [], "boss": []}
    for key in rooms:
        if key.startswith("s"):
            pool["start"].append(key)
        elif key[0].isdigit():
            pool["normal"].append(key)
        elif key.startswith("bn"):
            pool["boss_minor"].append(key)  # bn 房无 [boss] 怪（全 id1 普通），boss 区的伴生格
        else:
            pool["boss"].append(key)

    # ---- 迷宫网格：greed 每格 2 字符 = 门位掩码（value=ord-'A'，bit0=右 bit1=上 bit2=左 bit3=下）----
    dgn = io.open(r"C:\Workspace\4dev\godot\godot-demo\.tmp\pvf_town\dungeon_lorien\lorien.dgn",
                  encoding="utf-8", errors="replace").read() if os.path.exists(
        r"C:\Workspace\4dev\godot\godot-demo\.tmp\pvf_town\dungeon_lorien\lorien.dgn") else None
    # 直接从 API 拉过的缓存不存在则手工内嵌（lorien.dgn 已验证数据）
    MAZE_COLS, MAZE_ROWS = 2, 3
    GREED = ["JJ", "EE", "LL", "MM", "DD", "GG"]
    START_RECT = (0, 0, 1, 0)
    BOSS_RECT = (0, 2, 1, 2)

    def rect_cells(r, cols, rows):
        # [start map]/[boss map] = 坐标对列表（每 2 数一对），社区资料确认非矩形
        # （lorien 恰好两对，与矩形解结果一致）
        pts = [(r[i], r[i + 1]) for i in range(0, len(r), 2)]
        return [(x, y) for (x, y) in pts if 0 <= x < cols and 0 <= y < rows]

    start_cells = set(rect_cells(START_RECT, MAZE_COLS, MAZE_ROWS))
    boss_cells = set(rect_cells(BOSS_RECT, MAZE_COLS, MAZE_ROWS))
    grid = []
    for y in range(MAZE_ROWS):
        for x in range(MAZE_COLS):
            v = ord(GREED[y * MAZE_COLS + x][0]) - ord('A')
            grid.append({
                "x": x, "y": y,
                "doors": {"right": bool(v & 1), "up": bool(v & 2),
                          "left": bool(v & 4), "down": bool(v & 8)},
                "zone": "start" if (x, y) in start_cells else ("boss" if (x, y) in boss_cells else "normal"),
            })

    maze = {
        "cols": MAZE_COLS, "rows": MAZE_ROWS,
        "start_rect": list(START_RECT), "boss_rect": list(BOSS_RECT),
        "grid": grid,
    }

    data = {
        "id": 1,
        "name": "洛兰",
        "maze": maze,
        "chain": ["start", "normal", "normal", "normal", "boss_minor", "boss"],
        "ani_defs": ANI_DEFS,
        "object_defs": [
            {"tex": "obj101.png", "x": 150, "y": 505},
            {"tex": "obj102.png", "x": 330, "y": 500},
            {"tex": "obj101.png", "x": 650, "y": 505},
            {"tex": "obj102.png", "x": 830, "y": 500},
            {"tex": "obj101.png", "x": 1150, "y": 505},
            {"tex": "obj102.png", "x": 1330, "y": 500},
        ],
        "monster_types": {"1": "goblin", "2": "thrower"},
        "room_pool": pool,
        "rooms": rooms,
    }
    with io.open(DST, "w", encoding="utf-8") as fp:
        json.dump(data, fp, ensure_ascii=False, indent=1)
    print("== saved:", DST)
    print("pool:", pool)


main()
