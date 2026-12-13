"""神迹新生修炼道场单轮测试。由 dnf_tools.py 调用；仅在显式 --run 时操作。"""
import argparse
import hashlib
import json
from datetime import datetime
from pathlib import Path
import sys
import time

from PIL import ImageGrab

CLIENT = Path(r"C:\Workspace\game\神迹新生\客户端20260316\DNF\DNF.exe")
KEYS = "q w e r t v ctrl a s d f g shift alt".split()
# 只比对右上角「修炼道场」字形，避免镜头移动时半透明标题底色变化导致误停。
TITLE_HASH = "ac898f2047d3869f7358779090b5ba2e002bc841c942a96a4d3a24465ba6a306"
PANEL_HASH = "b1128c9f6b7f60edec1f1d46f58ec249935d38ff4ae5cb517d883631a5f9a369"
SANDBAG_HASH = "69245109919ee251710a608428227ff1eabb6f88471e23451654c142aa0b7b78"


def dojo_title(image, binding=False):
    if image.size != (1066, 600):
        return False
    if binding:  # 技能窗遮挡标题框左侧 10px，仍取完整道场文字。
        mask = bytes(r > 148 and g > 130 and b > 64 for r, g, b in image.crop((936, 1, 995, 19)).getdata())
        return hashlib.sha256(mask).hexdigest() == "5562c06da8d0d8d4c34eaeeb300aa654766793bb74efb68a65a4c9f8e8509e20"
    mask = bytes(r > 148 and g > 130 and b > 64 for r, g, b in image.crop((924, 1, 995, 19)).getdata())
    return hashlib.sha256(mask).hexdigest() == TITLE_HASH


def panel_open(image):
    # 用两个非操作按钮的字形定位，排除鼠标悬停高亮及指针遮挡。
    mask = bytes(min(r, g, b) > 130 for r, g, b in image.crop((988, 170, 1056, 213)).getdata())
    return hashlib.sha256(mask).hexdigest() == PANEL_HASH


def sandbag_selected(image):
    mask = bytes(r > 155 and g > 155 and b > 155 for r, g, b in image.crop((663, 119, 735, 136)).getdata())
    return hashlib.sha256(mask).hexdigest() == SANDBAG_HASH


def parse_slot(value):
    key, sep, ms = value.lower().partition(":")
    if key not in KEYS or (sep and not ms.isdecimal()):
        raise argparse.ArgumentTypeError("仅限快捷栏，例如 E:160 或 Shift:120")
    duration = int(ms) if sep else 160
    if not 40 <= duration <= 5500:
        raise argparse.ArgumentTypeError("按住时间须为 40～5500 毫秒")
    return key, duration


def lit(image, key):
    # 鬼影步、凯贾、波动刻印和杀意波动为蓝黑色，单独核对已亮的道场图标。
    if key == "s" and icon_hash(image, 473, 572) in {"74ee256c2e7af6f8", "467adb1d2415e4c0", "e19f4993a7326714"}:
        return True
    if key == "d" and icon_hash(image, 504, 572) == "9c0e6cc67845c63d":
        return True
    # 工程判据：剑魂黄色图标中部的金色像素数。排除右下角按键标签与上沿等级。
    row, col = divmod(KEYS.index(key), 7)
    x, y = 434 + 31 * col, 540 + 31 * row
    pixels = list(image.crop((x, y, x + 26, y + 16)).getdata())
    # 狂战士临时放在 T、V 的主动增益是蓝色图标。
    if key in ("t", "v") and sum(b > 140 and g > 100 and b - r > 60 for r, g, b in pixels) >= 30:
        return True
    return sum(r > 130 and r - b > 38 for r, _, b in pixels) >= 30


def icon_hash(image, x, y):
    return hashlib.sha256(image.crop((x, y, x + 14, y + 14)).tobytes()).hexdigest()[:16]


def frenzy_visible(image):
    # 道场清冷却后 Q/E/Shift 会亮起但仍不可用，直接核对 Buff 栏的血之狂暴图标。
    return any(icon_hash(image, 140 + 21 * i, 548) == "c2a5f50fd6baa5a9" for i in range(12))


def ghost_ready(image):
    # Buff 图标随剩余时间覆盖扇形遮罩；鬼影鞭在无鬼影步时禁用，可交叉核对。
    return (not panel_open(image) and icon_hash(image, 504, 541) == "6309e9808456adbb"
            and icon_hash(image, 442, 541) == "ff1858e88f4f37fe"
            and icon_hash(image, 473, 572) == "74ee256c2e7af6f8")


def berserker_bar(image):
    return (icon_hash(image, 473, 572) == "dcf32e50d7ac514e"
            and icon_hash(image, 564, 541) == "4a0ad8ee2af6d7af")


FRENZY_REQUIRED = ("q", "e", "shift")


def run(argv, api):
    parser = argparse.ArgumentParser(prog="dnf_tools.py dojo-test", description=__doc__)
    parser.add_argument("slots", type=parse_slot, nargs="*", metavar="键[:毫秒]")
    parser.add_argument("--panel", choices=("skills", "stats", "skills-top", "skills-bottom", "skills-hover", "skills-next"),
                        help="单独切换技能树 K 或属性 M，或在已打开的技能树内滚到顶端/底端，不施放")
    parser.add_argument("--inspect", action="store_true", help="只悬停查看指定快捷栏技能，不施放")
    parser.add_argument("--walk", choices=("left", "right", "up", "down"), help="进出道场时单次方向移动，不施放技能")
    parser.add_argument("--ms", type=int, help="配合 --walk，按住方向键 40～3500 毫秒")
    parser.add_argument("--run", action="store_true", help="执行一轮，默认只打印计划")
    parser.add_argument("--activate", action="store_true", help="仅在开始时激活游戏窗口一次")
    parser.add_argument("--frenzy", action="store_true", help="仅狂战原键位，满血清冷却后在本轮前重新开启血之狂暴")
    parser.add_argument("--ghost-dash", choices=("left", "right"), help="仅在道场鬼影步生效时双击方向，检查 E 亮起后按键")
    parser.add_argument("--backstep-cut", type=int, metavar="MS", help="仅剑魂道场，后跳开始后 55～300 毫秒按一次 X")
    parser.add_argument("--eye-normal", action="store_true", help="仅道场暗天波动眼已开启时连续普通攻击")
    parser.add_argument("--ghost-normal", action="store_true", help="仅在道场鬼影步生效时连续普通攻击，单独执行")
    parser.add_argument("--kalla-normal", action="store_true", help="仅鬼泣原键位 Shift 召唤卡洛后连续普通攻击")
    parser.add_argument("--restore", action="store_true", help="每招前初始化状态并重置冷却，会移除原训练目标")
    parser.add_argument("--sandbag", action="store_true", help="配合 --restore，已选择沙袋时每次恢复后重新召唤")
    parser.add_argument("--gap", type=float, default=4.5, help="松开后观察秒数，2～12")
    parser.add_argument("--interval", type=int, help="按住期间和松键后连续采样的间隔毫秒数，单招限定 100～1000")
    parser.add_argument("--back-ms", type=int, help="重召沙袋前向左步行 100～1800 毫秒，再转向右侧")
    bottom = {"fatalblood": ("v", (361, 506)), "bloodsnatch": ("alt", (502, 374)),
              "defaneblood": ("v", (268, 440)),
              "grabblastbloodex": ("v", (456, 374)), "bloodriven": ("alt", (409, 506))}
    buffs = {"sacrifice": ("t", (361, 306)), "reckless": ("t", (502, 173)),
             "swordman_sacrifice": ("t", (502, 239)), "rage": ("t", (268, 306))}
    recovery = {"diehard": ("t", (502, 173)), "rage_20": ("t", (268, 373)),
                "sacrifice_20": ("t", (361, 373))}
    ghost = {"ghoststep": ("s", (455, 507)), "moonlightslash": ("s", (408, 373)),
             "saya": ("s", (503, 574)), "epidemicrasa": ("s", (550, 641)),
             "darktoleranceup": ("s", (455, 373)), "keiga": ("s", (315, 440))}
    ghost_bottom = {"slashofhell": ("v", (361, 373)), "sayaex": ("v", (503, 373)),
                    "hero": ("v", (315, 441)), "mingyanjian": ("v", (550, 306)),
                    "bladephantomex": ("v", (361, 507))}
    asura_bottom = {"vajra": ("v", (502, 441)), "shockwavearea": ("v", (456, 173))}
    asura = {"wavemark": ("s", (268, 373)), "asura_ground": ("s", (408, 240)),
             "dotarea": ("d", (502, 373)), "releasewave": ("d", (315, 373))}
    parser.add_argument("--bind", choices=[*bottom, *buffs, *recovery, *ghost, *ghost_bottom, *asura, *asura_bottom],
                        help="狂战士 V/Alt/T、鬼泣 S/V 或阿修罗 S/D，单独执行，不施放")
    args = parser.parse_args(argv)
    if args.inspect and (not args.slots or args.panel or args.ghost_dash or args.ghost_normal or args.kalla_normal or args.eye_normal
                         or args.restore or args.bind or args.frenzy or args.walk or args.interval):
        parser.error("--inspect 仅配合技能键使用")
    if args.ghost_dash and (len(args.slots) != 1 or args.slots[0][0] != "e" or args.restore or args.bind
                            or args.frenzy or args.panel or args.walk):
        parser.error("--ghost-dash 只能单独配合鬼影闪 E，不可初始化或换槽")
    if args.backstep_cut is not None:
        if (not 55 <= args.backstep_cut <= 300 or args.slots or args.ghost_dash or args.walk or args.ms
                or args.bind or args.panel or args.interval or args.frenzy
                or args.back_ms or args.ghost_normal or args.kalla_normal or args.eye_normal):
            parser.error("--backstep-cut 仅允许单独执行，延迟55～300毫秒")
        print("剑魂后跳斩，后跳后按 X，间隔毫秒", args.backstep_cut)
    elif args.ghost_normal or args.kalla_normal or args.eye_normal:
        if (args.slots or args.ghost_dash or args.walk or args.ms or args.bind or args.panel or args.restore
                or args.sandbag or args.interval or args.frenzy or args.back_ms):
            parser.error("普攻测试只能单独执行")
        if sum((args.ghost_normal, args.kalla_normal, args.eye_normal)) > 1:
            parser.error("请选择一种普攻测试")
    elif args.walk or args.ms is not None:
        if not args.walk or args.ms is None or not 40 <= args.ms <= 3500:
            parser.error("--walk 需指定方向和 --ms 40～3500")
        if args.panel or args.slots or args.bind or args.restore or args.sandbag or args.frenzy or args.back_ms or args.interval:
            parser.error("--walk 只能单独执行")
        print("单次移动", args.walk, args.ms, "毫秒")
    elif args.panel:
        if args.slots or args.bind or args.restore or args.sandbag or args.frenzy or args.back_ms or args.interval:
            parser.error("--panel 只能单独执行")
        print("切换面板", args.panel)
    elif not args.slots:
        parser.error("请指定技能键或 --panel")
    binding = next((b for b in (ghost, ghost_bottom, recovery, buffs, asura, asura_bottom) if args.bind in b), bottom)
    if args.bind:
        if len(args.slots) != 1 or args.slots[0][0] != binding[args.bind][0] or args.restore or args.frenzy:
            parser.error("需单独指定该技能对应的槽位，不可与其他操作同时使用")
        print("仅拖拽", args.bind, "至", args.slots[0][0])
    if args.sandbag and not args.restore:
        parser.error("--sandbag 需与 --restore 一起用")
    if args.back_ms is not None and (not args.sandbag or not 100 <= args.back_ms <= 1800):
        parser.error("--back-ms 需重召沙袋，范围 100～1800 毫秒")
    if args.back_ms:
        print("道场调整取景：左移", args.back_ms, "毫秒后转回右侧")
    if args.interval is not None and (not 100 <= args.interval <= 1000 or (len(args.slots) != 1 and [k for k, _ in args.slots] != ["v", "v"])):
        parser.error("--interval 仅用于单招或同轮 V V，间隔 100～1000 毫秒")
    if args.frenzy and (args.restore or args.slots[0][0] not in FRENZY_REQUIRED):
        parser.error("--frenzy 仅供原地恢复后测试 Q/E/Shift，不能搭配逐招初始化")
    if not 2 <= args.gap <= 12 or len(args.slots) > 12:
        parser.error("每次最多 12 招，观察时间 2～12 秒")
    print("道场计划", args.slots, "松开后观察", args.gap, "秒，逐招初始化", args.restore, "重召沙袋", args.sandbag)
    if args.frenzy:
        print("原客户端测试准备：确认狂战士已恢复血量且无狂暴图标，按 ↓ ↑ Space 补开血之狂暴")
    if not args.run:
        return

    import ctypes
    ctypes.windll.user32.SetProcessDPIAware()
    import psutil
    import win32api
    import win32gui as win
    import win32process
    tmp = Path(api["PROJ_ROOT"]) / ".tmp"
    sys.path.append(str(tmp / "dojo_input_deps"))
    import pydirectinput as keyboard

    matches = []

    def find(hwnd, _):
        if win.IsWindowVisible(hwnd) and win.GetWindowText(hwnd) == "地下城与勇士":
            pid = win32process.GetWindowThreadProcessId(hwnd)[1]
            if Path(psutil.Process(pid).exe()) == CLIENT:
                matches.append((hwnd, pid))
        return True

    win.EnumWindows(find, None)
    if len(matches) != 1:
        raise SystemExit("未找到唯一的神迹新生客户端")
    hwnd, pid = matches[0]
    if args.activate and win.GetForegroundWindow() != hwnd:
        win.SetForegroundWindow(hwnd)
        time.sleep(0.5)

    def check():
        if win.GetForegroundWindow() != hwnd or win.IsIconic(hwnd) or win32process.GetWindowThreadProcessId(hwnd)[1] != pid:
            raise SystemExit("停止：客户端失焦或已退出")
        if win32api.GetAsyncKeyState(27) & 0x8000:
            raise SystemExit("停止：Esc")
        keyboard.failSafeCheck()
        if win.GetClientRect(hwnd) != (0, 0, 1066, 600):
            raise SystemExit("停止：仅支持 1066×600 的客户端画面")

    def wait_until(end):
        while True:
            check()
            remaining = end - time.perf_counter()
            if remaining <= 0:
                return
            time.sleep(min(remaining, .005))

    def capture():
        check()
        x, y = win.ClientToScreen(hwnd, (0, 0))
        image = ImageGrab.grab(bbox=(x, y, x + 1066, y + 600), all_screens=True)
        check()
        if (x, y) != win.ClientToScreen(hwnd, (0, 0)):
            raise SystemExit("停止：窗口位置变化")
        if not args.walk and not dojo_title(image, args.bind or (args.panel or "").startswith("skills")):
            raise SystemExit("停止：画面变化或无法确认修炼道场")
        return image

    def restore():
        def click(point, opened):
            check()
            pos = win.ClientToScreen(hwnd, point)
            # 与拖拽保持一致，确保游戏内光标也收到移动，避免仍点到上一个位置。
            if win.WindowFromPoint(pos) != hwnd:
                raise SystemExit("停止：修炼设置被遮挡")
            keyboard.moveTo(*pos, _pause=False)
            wait_until(time.perf_counter() + 0.09)
            state = capture()
            if panel_open(state) != opened or win32api.GetCursorPos() != pos or win.WindowFromPoint(pos) != hwnd:
                state.save(out / "panel_changed.png")
                raise SystemExit("停止：修炼设置界面或鼠标位置变化")
            if win.ClientToScreen(hwnd, point) != pos or win32api.GetAsyncKeyState(1) & 0x8000:
                raise SystemExit("停止：窗口移动或鼠标被占用")
            check()
            keyboard.mouseDown(_pause=False)
            try:
                wait_until(time.perf_counter() + 0.09)
            finally:
                try:
                    keyboard.mouseUp(_pause=False)
                except keyboard.FailSafeException:
                    keyboard.mouseUp.__wrapped__()
                    raise
            wait_until(time.perf_counter() + 0.4)

        if not panel_open(capture()):
            click((1051, 123), False)
        state = capture()
        if args.sandbag and not sandbag_selected(state):
            state.save(out / "target_changed.png")
            raise SystemExit("停止：请在修炼设置中选中沙袋")
        click((1047, 151), True)
        click((1015, 230), True)
        if args.sandbag:
            if not sandbag_selected(capture()):
                raise SystemExit("停止：初始化后沙袋选择发生变化")
            click((682, 294), True)
        click((635, 119), True)
        if panel_open(capture()):
            raise SystemExit("停止：修炼设置仍在展开")

    out = tmp / "dojo" / datetime.now().strftime("%Y%m%d_%H%M%S_%f")
    out.mkdir(parents=True)
    print(out, flush=True)
    if args.inspect:
        if panel_open(capture()):
            raise SystemExit("停止：请先收起修炼设置")
        original = win32api.GetCursorPos()
        for slot, _ in args.slots:
            row, col = divmod(KEYS.index(slot), 7)
            pos = win.ClientToScreen(hwnd, (446 + 31 * col, 547 + 31 * row))
            check()
            if win.WindowFromPoint(pos) != hwnd:
                raise SystemExit("停止：快捷栏被遮挡")
            keyboard.moveTo(*pos, _pause=False)
            wait_until(time.perf_counter() + .72)
            if win32api.GetCursorPos() != pos:
                raise SystemExit("停止：鼠标被占用")
            capture().save(out / f"inspect_{slot}.png")
        check()
        if win32api.GetCursorPos() == pos:
            keyboard.moveTo(*original, _pause=False)
        return
    if args.bind:
        # 对照快捷槽和当前技能树图标，拒绝盲拖。
        def same_icon(image, a, b):
            # 技能树图标有红色底光，比较去掉等级文字后的绿色通道轮廓。
            def profile(x, y):
                pixels = [image.getpixel((x+i, y+j))[1] for i in range(-11, 12) for j in range(-6, 8)]
                mean = sum(pixels) / len(pixels)
                norm = max(1, sum((v-mean)**2 for v in pixels)**.5)
                return [(v-mean)/norm for v in pixels]
            left = profile(*a)
            return max(sum(u*v for u, v in zip(left, profile(b[0]+dx, b[1]+dy)))
                       for dx in range(-3, 4) for dy in range(-3, 4))

        def pointer(at):
            check()
            pos = win.ClientToScreen(hwnd, at)
            if win.WindowFromPoint(pos) != hwnd:
                raise SystemExit("停止：技能窗口被遮挡")
            keyboard.moveTo(*pos, _pause=False)
            wait_until(time.perf_counter() + .04)
            if win32api.GetCursorPos() != pos:
                raise SystemExit("停止：鼠标被占用")

        pointer((627, 321))
        wait_until(time.perf_counter() + .65)
        initial = capture()
        initial.save(out / "bind_before.png")
        dest = {"v": (914, 511), "alt": (749, 576)} if binding is bottom else {"t": (881, 511)}
        if binding is ghost_bottom or binding is asura_bottom:
            dest = {"v": (914, 511)}
        if binding is asura:
            dest = {"s": (782, 544), "d": (815, 544)}
        if binding is ghost:
            dest = {"s": (782, 544)}
            # 月光斩和鬼影步在顶页或向下滚一格均可见，须同时匹配两个固定参照。
            offset = next((dy for dy in (0, -67, -134)
                           if icon_hash(initial, 308, 433 + dy) == "a79a72814a6b4428"
                           and icon_hash(initial, 354, 500 + dy) == "9f549ee354e26dd6"), None)
            if offset is None:
                raise SystemExit("停止：未确认鬼泣技能树位置")
            for name, (slot, (x, y)) in ghost.items():
                ghost[name] = slot, (x, y + offset)
            if not 160 <= ghost[args.bind][1][1] <= 515:
                raise SystemExit("停止：目标技能不在当前可见区域，请用 --panel skills-next 滚动")
            for name in list(ghost):
                if not 160 <= ghost[name][1][1] <= 515:
                    del ghost[name]
        scores = {name: round(same_icon(initial, at, dest[slot]), 3) for name, (slot, at) in binding.items()}
        print("槽位图标相似度", scores)
        # 两个不参与拖拽的技能图标内芯，防止在错误职业或滚动位置操作。
        scroll = 0 if binding is bottom else 201 if binding is buffs else 268
        second = ((495, 301), "9a5cb96360187a6e") if binding is recovery else ((354, 300 + scroll), "8a000733fb9dd243")
        first = ((354, 166 + scroll), "77fe0f0f65fdb977")
        if binding is ghost:
            first, second = ((308, 433 + offset), "a79a72814a6b4428"), ((354, 500 + offset), "9f549ee354e26dd6")
        elif binding is ghost_bottom:
            first, second = ((354, 166), "8166970e96b03f4d"), ((447, 500), "73502527b8b2178a")
        elif binding is asura_bottom:
            first, second = ((354, 233), "d5a1be7f3c1df7c5"), ((447, 366), "6a4a70e13f9734ba")
        elif binding is asura:
            first, second = ((354, 300), "2c1fab18c1df422f"), ((401, 433), "02ebd124f686ecb4")
        if (icon_hash(initial, *first[0]) != first[1]
                or icon_hash(initial, *second[0]) != second[1]
                or not all(any(scores[name] > .62 for name, (key, _) in binding.items() if key == slot)
                           for slot in dest)):
            raise SystemExit("停止：未确认技能树职业、位置和当前快捷栏")
        slot, source = binding[args.bind]
        target = dest[slot]
        if scores[args.bind] > .62:
            return
        pointer((source[0]-4, source[1]))
        wait_until(time.perf_counter() + .25)
        pointer(source)
        wait_until(time.perf_counter() + .65)
        capture().save(out / "bind_hover.png")
        if win32api.GetAsyncKeyState(1) & 0x8000 or win32api.GetCursorPos() != win.ClientToScreen(hwnd, source):
            raise SystemExit("停止：鼠标被占用")
        keyboard.mouseDown(_pause=False)
        try:
            wait_until(time.perf_counter() + .15)
            pointer((source[0]+9, source[1]))
            wait_until(time.perf_counter() + .2)
            for i in range(1, 19):
                pointer(tuple(a + (b-a)*i//18 for a, b in zip(source, target)))
            wait_until(time.perf_counter() + .3)
            capture().save(out / "bind_drag.png")
        finally:
            try:
                keyboard.mouseUp(_pause=False)
            except keyboard.FailSafeException:
                keyboard.mouseUp.__wrapped__()
                raise
        wait_until(time.perf_counter() + .5)
        pointer((627, 321))
        wait_until(time.perf_counter() + .3)
        after = capture()
        after.save(out / "bind_after.png")
        if same_icon(after, source, target) <= .62:
            raise SystemExit("换槽后未识别到目标技能，请检查截图")
        print("已核对目标技能图标")
        return
    def hold(key, duration, held_frames=None, held_direction=0):
        if any(win32api.GetAsyncKeyState(code) & 0x8000 for code in (16, 17, 18, 32, 37, 38, 39, 40, 91, 92, *map(ord, 'QWERTVASDFG')) if code != held_direction):
            raise SystemExit("停止：有按键正被占用")
        check()
        start = time.perf_counter()
        if not keyboard.keyDown(key, _pause=False):
            raise SystemExit(f"停止：{key} 按下失败")
        try:
            if held_frames is not None:
                interval = args.interval or 1000
                for ms in range(interval, duration - 120, interval):
                    wait_until(start + ms / 1000)
                    frame = capture()
                    held_frames.append((round((time.perf_counter() - start) * 1000), frame))
            wait_until(start + duration / 1000)
        finally:
            # 切出、Esc 或鼠标移到屏幕左上角时始终收回本次按键。
            try:
                released = keyboard.keyUp(key, _pause=False)
            except keyboard.FailSafeException:
                keyboard.keyUp.__wrapped__(key)
                raise
            if not released:
                raise SystemExit(f"停止：{key} 松开失败")
        return start, time.perf_counter()

    def ghost_dash(before, duration, held_frames):
        direction = args.ghost_dash
        if not ghost_ready(before):
            raise SystemExit("停止：未确认鬼影步增益和待机禁用的 E")
        before.save(out / "dash_before.png")
        _, end = hold(direction, 55)
        wait_until(end + .04)
        if not keyboard.keyDown(direction, _pause=False):
            raise SystemExit("停止：前冲按键失败")
        try:
            start = time.perf_counter()
            for ms in (70, 140, 225, 320, 440, 560, 680):
                wait_until(start + ms / 1000)
                sample = capture()
                sample.save(out / f"dash_{ms:03d}.png")
                if lit(sample, "e"):
                    print("前冲中 E 亮起", ms)
                    return hold("e", duration, held_frames, 39 if direction == "right" else 37)
            raise SystemExit("停止：前冲时 E 未亮，保留截图")
        finally:
            try:
                keyboard.keyUp(direction, _pause=False)
            except keyboard.FailSafeException:
                keyboard.keyUp.__wrapped__(direction)
                raise

    if args.backstep_cut is not None:
        initial = capture()
        if ((panel_open(initial) and not args.restore) or icon_hash(initial, 472, 572) != "40d7998400d3066c"
                or icon_hash(initial, 534, 572) != "a28e409757421f88"):
            raise SystemExit("停止：未确认剑魂道场快捷栏")
        if args.restore:
            restore()
            initial = capture()
        initial.save(out / "cut_before.png")
        if any(win32api.GetAsyncKeyState(code) & 0x8000 for code in (40, 67, 88)):
            raise SystemExit("停止：按键被占用")
        check()
        if not keyboard.keyDown("down", _pause=False):
            raise SystemExit("停止：方向键按下失败")
        try:
            wait_until(time.perf_counter() + .03)
            start, _ = hold("c", 45, held_direction=40)
        finally:
            try:
                keyboard.keyUp("down", _pause=False)
            except keyboard.FailSafeException:
                keyboard.keyUp.__wrapped__("down")
                raise
        wait_until(start + args.backstep_cut / 1000)
        pressed, _ = hold("x", 45)
        frames = []
        while time.perf_counter() - pressed < .96:
            stamp = round((time.perf_counter() - start) * 1000)
            frames.append((stamp, capture()))
        print("实际按 X", round((pressed - start) * 1000), "ms")
        for stamp, frame in frames:
            frame.save(out / f"01_cut_{stamp:05d}.png")
        return
    if args.ghost_normal or args.kalla_normal or args.eye_normal:
        initial = capture()
        if args.kalla_normal:
            if (panel_open(initial) or icon_hash(initial, 597, 572) != "0719c1ac80f75bf1"
                    or icon_hash(initial, 534, 572) != "039043e9062e0f47"):
                raise SystemExit("停止：未确认鬼泣 Shift 卡洛就绪")
            hold("shift", 100)
            wait_until(time.perf_counter() + 1.7)
            initial = capture()
            if panel_open(initial) or lit(initial, "shift"):
                raise SystemExit("停止：未确认卡洛已施放")
        elif args.eye_normal:
            if (panel_open(initial) or icon_hash(initial, 534, 572) != "cb968caa4a22509c" or
                    not any(icon_hash(initial, 140+21*i, 548) == "21269d113b9fffa2" for i in range(12))):
                raise SystemExit("停止：未确认波动眼状态")
        elif not ghost_ready(initial):
            raise SystemExit("停止：未确认鬼影步和待机状态")
        initial.save(out / "normal_before.png")
        start = time.perf_counter()
        for i in range(16):
            if panel_open(capture()):
                raise SystemExit("停止：修炼设置展开")
            hold("x", 60)
            frame = capture()
            frame.save(out / f"01_x_{round((time.perf_counter()-start)*1000):05d}.png")
            wait_until(start + (i + 1) * .135)
        return
    if args.walk:
        before = capture()
        # 移动范围包含赛利亚房间与城镇，只允许当前游戏窗口前台的游戏 HUD。
        for x, y, channel in ((388, 570, 0), (678, 570, 2)):
            rgb = before.getpixel((x, y))
            if rgb[channel] < 60 or rgb[channel] - rgb[1] < 35:
                raise SystemExit("停止：未确认角色的 HP/MP 球")
        before.save(out / "walk_before.png")
        _, end = hold(args.walk, args.ms)
        wait_until(end + .8)
        capture().save(out / "walk_after.png")
        return
    if args.panel:
        before = capture()
        before.save(out / "panel_before.png")
        if panel_open(before):
            raise SystemExit("停止：修炼设置仍在展开")
        if args.panel == "skills-hover":
            # 神迹新生鬼泣有自定义布局，技能名称必须以游戏悬停说明为准。
            if icon_hash(before, 354, 166) == "8166970e96b03f4d" and icon_hash(before, 447, 500) == "73502527b8b2178a":
                points = [(315, 441), (455, 441), (361, 373), (503, 373), (550, 306), (597, 306)]
            elif icon_hash(before, 308, 433) == "a79a72814a6b4428" and icon_hash(before, 354, 500) == "9f549ee354e26dd6":
                points = [(268, 440), (315, 440), (408, 440), (361, 507), (455, 507)]
            elif icon_hash(before, 308, 299) == "a79a72814a6b4428" and icon_hash(before, 354, 366) == "9f549ee354e26dd6":
                points = [(315, 240), (455, 240), (503, 440), (550, 507), (408, 240)]
            elif icon_hash(before, 354, 300) == "2c1fab18c1df422f" and icon_hash(before, 401, 433) == "02ebd124f686ecb4":
                points = [(268, 373), (502, 373), (315, 373), (502, 306), (455, 373), (550, 507)]
            else:
                raise SystemExit("停止：未确认技能树页")
            for point in points:
                check()
                pos = win.ClientToScreen(hwnd, point)
                if win.WindowFromPoint(pos) != hwnd or win32api.GetAsyncKeyState(1) & 0x8000:
                    raise SystemExit("停止：技能树被遮挡或鼠标被占用")
                keyboard.moveTo(*pos, _pause=False)
                wait_until(time.perf_counter() + .6)
                capture().save(out / ("hover_%d_%d.png" % point))
            return
        if args.panel in ("skills-top", "skills-bottom", "skills-next"):
            pos = win.ClientToScreen(hwnd, (626, 345))
            for i in range(1 if args.panel == "skills-next" else 16):
                frame = capture()
                title = bytes(min(rgb) > 145 for rgb in frame.crop((500, 9, 560, 26)).getdata())
                if (hashlib.sha256(title).hexdigest() != "907e9ad733606ba608f7971bab6a29f6181f9821a3b987b83af1e4f11cb108f3"
                        or win.WindowFromPoint(pos) != hwnd or win32api.GetAsyncKeyState(1) & 0x8000):
                    raise SystemExit("停止：技能栏未打开或被遮挡")
                if i == 0:
                    keyboard.moveTo(*pos, _pause=False)
                    wait_until(time.perf_counter() + .15)
                if win32api.GetCursorPos() != pos:
                    raise SystemExit("停止：鼠标被占用")
                check()
                win32api.mouse_event(0x0800, 0, 0, 120 if args.panel == "skills-top" else -120, 0)
                wait_until(time.perf_counter() + .075)
            wait_until(time.perf_counter() + .4)
            capture().save(out / "panel_after.png")
            return
        _, end = hold("k" if args.panel == "skills" else "m", 100)
        wait_until(end + .45)
        capture().save(out / "panel_after.png")
        return

    if args.frenzy:
        # 神迹新生狂战技能栏与 frenzy.skl 的原始开关，仅用于道场准备，不更改项目指令配置。
        initial = capture()
        initial.save(out / "00_frenzy_before.png")
        r, g, b = initial.getpixel((388, 545))
        if (panel_open(initial) or r < 85 or r - g < 45 or frenzy_visible(initial)
                or not berserker_bar(initial)):
            raise SystemExit("停止：需确认狂战士 S 十字斩、T 暴怒狂斩、满血、未开狂暴且设置面板关闭")
        for button in ("down", "up", "space"):
            capture()
            _, end = hold(button, 65)
            wait_until(end + .035)
        capture().save(out / "00_frenzy_cast.png")
        wait_until(end + 1.2)
        enabled = capture()
        enabled.save(out / "00_frenzy_after.png")
        if not frenzy_visible(enabled) or not all(lit(enabled, k) for k in FRENZY_REQUIRED):
            raise SystemExit("停止：未确认狂暴或依赖技能未亮，复核血之狂暴前后截图")

    if args.back_ms:
        if panel_open(capture()):
            raise SystemExit("停止：移动前请先收起修炼设置")
        for direction, ms in (("left", args.back_ms), ("right", 80)):
            capture()
            _, end = hold(direction, ms)
            wait_until(end + .2)
    triangle_until = 0.0
    vajra_until = 0.0
    zig_until = 0.0
    phantom_until = 0.0
    kalla_until = 0.0
    for index, (key, duration) in enumerate(args.slots, 1):
        prefix = f"{index:02d}_{key}"
        zig_recast = key == "ctrl" and time.perf_counter() < zig_until
        zig_until = 0.0
        vajra_recast = key == "v" and time.perf_counter() < vajra_until
        vajra_until = 0.0
        if args.restore and not zig_recast and not vajra_recast:
            restore()
            if args.sandbag:
                # 沙包从召唤光柱显形期间不能受击，等显形结束再按键，避免漏掉短前摇首击。
                wait_until(time.perf_counter() + 1.6)
        before = capture()
        # 低血量会自动关闭血之狂暴。前一招成功、补满血或图标亮起均不能替代本次检查。
        if key in FRENZY_REQUIRED and (args.frenzy or berserker_bar(before)) and not frenzy_visible(before):
            before.save(out / f"{prefix}_frenzy_missing.png")
            raise SystemExit(f"停止：{key} 前未检测到血之狂暴，检查 HP，补满后重新开启再测")
        # 神迹新生原键位 Ctrl 的魔狱血刹在召剑后即显示冷却，持有该增益时可再次按键终结。
        second_cast = key == "ctrl" and any(
            icon_hash(before, 140 + 21 * i, 548) == "33e429474edc5604" for i in range(12))
        # 降魔杵在云层存续期间复按V终结。仅本轮连续两次、首发图标和阿修罗相邻槽均核对通过时允许。
        asura_bar = key == "v" and icon_hash(before, 534, 572) == "cb968caa4a22509c" and icon_hash(before, 473, 572) == "2652cc660bfeab69"
        if vajra_recast:
            if not asura_bar:
                raise SystemExit("降魔杵终结前快捷栏已变化")
            second_cast = True
        # 吉格存续时 Ctrl 虽然在冷却，仍可回收。只对已核对原图标的同轮紧邻双 Ctrl 生效。
        zig_bar = key == "ctrl" and icon_hash(before, 534, 572) == "039043e9062e0f47"
        if zig_recast:
            if not zig_bar:
                raise SystemExit("吉格二次释放前快捷栏已变化")
            second_cast = True
        # 鬼泣的三绝阵也在冷却中引爆。仅允许本轮已核对 R/F 图标并施放过首段的紧邻第二次 R。
        triangle_bar = key == "r" and not args.restore and icon_hash(before, 534, 572) == "039043e9062e0f47"
        if triangle_bar and time.perf_counter() < triangle_until:
            second_cast = True
        phantom_bar = key == "w" and not args.restore and icon_hash(before, 534, 572) == "039043e9062e0f47"
        if phantom_bar and time.perf_counter() < phantom_until:
            second_cast = True
        phantom_until = 0.0
        kalla_bar = key == "shift" and not args.restore and icon_hash(before, 534, 572) == "039043e9062e0f47"
        if kalla_bar and time.perf_counter() < kalla_until and not lit(before, key):
            second_cast = True
        kalla_until = 0.0
        triangle_until = 0.0
        if not lit(before, key) and not second_cast and not args.ghost_dash:
            raise SystemExit(f"停止：{key} 图标未亮，检查冷却、界面遮挡或所选职业")
        held_frames = []
        start, end = ghost_dash(before, duration, held_frames) if args.ghost_dash else hold(key, duration, held_frames)
        if asura_bar and not second_cast and icon_hash(before, 598, 541) == "fe2ac81c9b15b7a5":
            vajra_until = end + 15.0
        if triangle_bar and not second_cast and icon_hash(before, 534, 541) == "f8f750b468176a6f":
            triangle_until = start + 10.0
        if phantom_bar and not second_cast and icon_hash(before, 473, 541) == "b0038fa9f841d161":
            phantom_until = start + 6.0
        if zig_bar and not second_cast and icon_hash(before, 628, 541) == "0323685e5b836169":
            zig_until = start + 14.0
        if kalla_bar and not second_cast and icon_hash(before, 597, 572) == "0719c1ac80f75bf1":
            kalla_until = start + 10.0
        before.save(out / f"{prefix}_before.png")
        result = {"key": key, "requested_ms": duration, "held_ms": round((end - start) * 1000), "samples": []}
        result["complete"] = False
        try:
            delays = [.03, .32, .75, 1.5, args.gap]
            if args.interval:
                delays = [ms / 1000 for ms in range(30, int(args.gap * 1000), args.interval)] + [args.gap]
            for delay in delays:
                wait_until(end + delay)
                frame = capture()
                stamp = round((time.perf_counter() - start) * 1000)
                result["samples"].append({"ms": stamp, "lit": lit(frame, key)})
                frame.save(out / f"{prefix}_{stamp:05d}.png")
            result["complete"] = True
        finally:
            for stamp, frame in held_frames:
                frame.save(out / f"{prefix}_held_{stamp:05d}.png")
            (out / f"{prefix}.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
        # 图标变暗只能说明有反馈，不能单独据此认定施放成功、命中或具体冷却时长。
        print(result, flush=True)
        if all(s["lit"] for s in result["samples"]):
            raise SystemExit(f"停止：{key} 未观察到图标变化，需复核截图")
