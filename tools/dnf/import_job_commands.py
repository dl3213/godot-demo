"""从地下城 [command] 还原不带组合键的指令，中文提示有时仍沿用旧版本。"""
DIRECTIONS = {"(LEFT)": "L", "(DOWN)": "D", "(RIGHT)": "R", "(UP)": "U"}
ARROWS = {"L": "←", "D": "↓", "R": "→", "U": "↑"}
KEYS = {"(SKILL)": "Z", "(BUFF)": "Space", "(JUMP)": "C", "(ATTACK)": "X"}


def apply_command(entry, raw):
    if not raw or raw[-1] not in KEYS or any(v not in DIRECTIONS and v != "," for v in raw[:-1]):
        return
    dirs = [DIRECTIONS[v] for v in raw[:-1] if v != ","]
    key = KEYS[raw[-1]]
    if dirs:
        entry["command_seq"] = dict(dirs=dirs, key=key)
        entry["command"] = "操作指令 : " + "".join(ARROWS[d] for d in dirs) + " + " + key
