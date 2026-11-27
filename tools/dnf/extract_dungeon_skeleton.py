# -*- coding: utf-8 -*-
"""Extract dungeon skeleton JSON from PVF .dgn (via pvfUtility HTTP).

Extracts: name/explain/levels/pvf asset paths (title/cutscene/minimap/slot) /
maze topology (size/greed -> grid cells with door masks/start-boss zones) /
map specification list / seal door info.

Usage: python extract_dungeon_skeleton.py <pvfDgnPath> <outJson> <id>
  pvfDgnPath : PVF-internal path, e.g. dungeon/act1/lorieninside.dgn
  outJson    : output config json path
  id         : dungeon id (aligns main/scene/Elvengard/dungeons.json entry)

greed mask (value = ord(ch) - ord('A'), bit0=right bit1=up bit2=left bit3=down):
  A=none B=right C=up D=right+up E=left F=left+right G=left+up H=left+up+right
  I=down J=right+down K=up+down L=up+right+down M=left+down N=right+left+down
  O=up+left+down P=cross(all)
NOTE: greed rows are 2 chars per cell (e.g. size 6x1 -> 12 chars per row).
"""
import json
import re
import sys
import urllib.parse
import urllib.request

PVF_API = "http://localhost:27000/Api/PvfUtiltiy/GetFileContent?filePath="

DOORS = {
    "A": (False, False, False, False), "B": (True, False, False, False),
    "C": (False, True, False, False), "D": (True, True, False, False),
    "E": (False, False, True, False), "F": (True, False, True, False),
    "G": (False, True, True, False), "H": (True, True, True, False),
    "I": (False, False, False, True), "J": (True, False, False, True),
    "K": (False, True, False, True), "L": (True, True, False, True),
    "M": (False, False, True, True), "N": (True, False, True, True),
    "O": (False, True, True, True), "P": (True, True, True, True),
}


def fetch_dgn(pvf_path):
    url = PVF_API + urllib.parse.quote(pvf_path)
    with urllib.request.urlopen(url, timeout=20) as r:
        payload = json.loads(r.read().decode("utf-8"))
    if payload.get("IsError"):
        raise RuntimeError(f"pvfUtility error: {payload.get('Msg')}")
    return payload["Data"]


def parse_sections(text):
    """Parse dgn text into {tag: [block, ...]} — block = list of stripped lines."""
    sections = {}
    tag = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#PVF_File"):
            continue
        m = re.match(r"^\[([/\w ]+)\]$", line)
        if m:
            tag_name = m.group(1)
            if tag_name.startswith("/"):
                tag = None
            else:
                tag = tag_name
                sections.setdefault(tag, []).append([])
            continue
        if tag is not None and sections[tag]:
            sections[tag][-1].append(line)
    return sections


def first_token(tok):
    """Strip backticks, keep first whitespace-separated token."""
    parts = tok.strip("`").split()
    return parts[0] if parts else ""


def parse_ints(blocks):
    vals = []
    for block in blocks:
        for line in block:
            vals.extend(int(t) for t in line.replace("`", " ").split() if re.fullmatch(r"-?\d+", t))
    return vals


MAZE_SUB_TAGS = {"size", "greed", "start map", "/start map", "boss map", "/boss map",
                 "quest connection", "map specification", "/map specification"}


def parse_maze_blocks(text):
    """Collect stripped lines of each [maze info] block.

    [maze info] has NO closing tag in dgn text — block ends at the next
    top-level tag that is not a maze sub-tag (size/greed/start/boss).
    """
    maze_blocks = []
    in_maze = False
    block = []
    for raw in text.splitlines():
        line = raw.strip()
        m = re.match(r"^\[([/\w ]+)\]$", line)
        if m:
            tag = m.group(1)
            if tag == "maze info":
                in_maze = True
                block = []
                continue
            if in_maze and tag not in MAZE_SUB_TAGS:
                in_maze = False
                maze_blocks.append(block)
                continue
            if in_maze:
                block.append(line)
        elif in_maze and line:
            block.append(line)
    if in_maze and block:
        maze_blocks.append(block)
    return maze_blocks


def parse_one_maze(lines):
    size = None
    greed = ""
    start_cells = []
    boss_cells = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if line == "[size]" and i + 1 < len(lines):
            nums = [int(t) for t in lines[i + 1].split()]
            size = {"cols": nums[0], "rows": nums[1]}
            i += 1
        elif line == "[greed]":
            # greed value spans multiple physical lines until next sub-tag
            j = i + 1
            rows = []
            while j < len(lines) and not lines[j].startswith("["):
                rows.append(lines[j].strip("`"))
                j += 1
            greed = "\n".join(rows)
            i = j - 1
        elif line in ("[start map]", "[boss map]"):
            close_tag = "[/start map]" if line == "[start map]" else "[/boss map]"
            j = i + 1
            vals = []
            while j < len(lines) and lines[j] != close_tag:
                vals.extend(int(t) for t in lines[j].split())
                j += 1
            cells = [[vals[k], vals[k + 1]] for k in range(0, len(vals) - 1, 2)]
            if line == "[start map]":
                start_cells = cells
            else:
                boss_cells = cells
            i = j
        i += 1
    if size is None or not greed:
        return None
    rows_txt = [r for r in greed.split("\n") if r.strip()]
    grid = []
    for y, row in enumerate(rows_txt):
        for x in range(size["cols"]):
            ch = row[x * 2] if x * 2 < len(row) else "A"
            right, up, left, down = DOORS.get(ch, DOORS["A"])
            zone = "normal"
            if [x, y] in start_cells:
                zone = "start"
            elif [x, y] in boss_cells:
                zone = "boss"
            grid.append({
                "x": x, "y": y,
                "doors": {"right": right, "up": up, "left": left, "down": down},
                "zone": zone,
            })
    return {"cols": size["cols"], "rows": size["rows"], "greed": greed.replace("\n", "\\n"),
            "start_cells": start_cells, "boss_cells": boss_cells, "grid": grid}


def extract(pvf_path, out_path, dungeon_id):
    text = fetch_dgn(pvf_path)
    sec = parse_sections(text)

    name = first_token(sec["name"][0][0]) if "name" in sec else ""
    explain = " ".join(sec["explain"][0]) if "explain" in sec else ""
    explain = explain.strip("`").strip()
    min_level = parse_ints(sec["minimum required level"])[0] if "minimum required level" in sec else 0
    basis_level = parse_ints(sec["basis level"])[0] if "basis level" in sec else 0

    title_ani = first_token(sec["entering title"][0][0]) if "entering title" in sec else ""
    cutscene = first_token(sec["cutscene image"][0][0]) if "cutscene image" in sec else ""
    minimap = first_token(sec["minimap image"][0][0]) if "minimap image" in sec else ""
    slot = ""
    if "worldmap pattern info" in sec and sec["worldmap pattern info"][0]:
        slot = first_token(sec["worldmap pattern info"][0][1])

    mazes = []
    for block in parse_maze_blocks(text):
        m = parse_one_maze(block)
        if m:
            mazes.append(m)

    rooms_spec = []
    for lines in sec.get("map specification", []):
        nums = parse_ints([lines])
        if len(nums) >= 3:
            rooms_spec.append({"x": nums[0], "y": nums[1], "map_id": nums[2]})

    seal_door = None
    if "seal door map index" in sec and "seal door pos" in sec:
        idx = parse_ints(sec["seal door map index"])
        pos = parse_ints(sec["seal door pos"])
        seal_door = {"map_index": idx[0] if idx else 0,
                     "cell": [pos[0], pos[1]] if len(pos) >= 2 else None}

    skeleton = {
        "id": int(dungeon_id),
        "name": name,
        "explain": explain,
        "min_level": min_level,
        "basis_level": basis_level,
        "pvf": {
            "dgn": pvf_path,
            "title_ani": title_ani,
            "cutscene": cutscene,
            "minimap": minimap,
            "worldmap_slot": slot,
        },
        "maze": mazes[0] if mazes else None,
        "extra_mazes": mazes[1:],
        "rooms_spec": rooms_spec,
        "seal_door": seal_door,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(skeleton, f, ensure_ascii=False, indent=1)
    m = skeleton["maze"]
    mstr = f"{m['cols']}x{m['rows']}" if m else "n/a"
    print(f"written: {out_path}  name={name} maze={mstr} spec={len(rooms_spec)} extra_mazes={len(mazes) - 1}")


if __name__ == "__main__":
    extract(sys.argv[1], sys.argv[2], sys.argv[3])
