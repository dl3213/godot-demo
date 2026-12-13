"""随 repair-male-job-effects 导入神迹新生 241、24349/24～27 和 24370/241。"""
import hashlib
import posixpath
import re
import struct

KEY = 'skill/swordman/swordman_zigadvent.skl'
SHARED = 'passiveobject/unclebang_shared_passive_object/swordman/'
FINALE = 'passiveobject/script_sqr_nut_qq506807329/swordman/'
ATTACKS = tuple(SHARED + 'attackinfo/zig_' + name + '.atk' for name in (
    'appear', 'darksword', 'posssession', 'darkaura', 'soulcutter', 'stonefall',
    'scream_none', 'scream_water', 'scream_dark')) + tuple(
    FINALE + 'attackinfo/zig' + name + '.atk' for name in (
        'liberationattack', 'floorholdattack', 'finalhandsattack', 'ghostwind'))


def build_zig(archive, effects, hashes, api):
    def read(path):
        blob = archive.read(path)
        hashes[path] = hashlib.sha256(blob).hexdigest()
        return blob

    def sections(path):
        return archive.sections(read(path), 'cp950')

    def ani(path):
        return api['ParseAniTool'].parse_ani(read(path))[1]

    def tracks(path, start=0):
        return api['RepairMaleJobEffectsTool'].read_tracks(archive, path, start=start, hashes=hashes)

    def script(path):
        return read('sqr/' + path + '.nut').decode('utf8', 'replace').replace(chr(13), '')

    def flag(rows, value):
        return next(i for i, f in enumerate(rows) if value in f['flags'])

    summon = script('character/swordman/zigadvent/zigadvent')
    common = script('character/swordman/swordman_common')
    shared = {k: script('shared_passive_object/swordman/' + k) for k in
              ['setcustomdata', 'procappend', 'setstate', 'onkeyframeflag', 'onendcurrentani', 'ontimeevent']}
    final = {k: script('common_object/share_obj/swordman/' + k) for k in
             ['setcustomdata', 'setstate', 'else', 'onendcurrentani']}
    if ('sq_SetCurrentAnimation(159)' not in summon or 'sq_WriteDword(24)' not in summon or
            'sq_getRandom(12, 15)' not in shared['procappend'] or 'sq_AddAttackBox(pAni, -500, -500' not in shared['onkeyframeflag']):
        raise ValueError('吉格状态机变化，需核对脚本')
    props = sections(KEY)
    static = next(v for k, v in props if k == 'static data')
    levels = next(v for k, v in props if k == 'level info')
    if levels[0] != 25 or static[:2] != [270, 18]:
        raise ValueError('吉格地下城参数变化')
    row = levels[1:26]
    obj = dict(sections(SHARED + 'swordman_shared.obj'))
    last = dict(sections(FINALE + 'qq506807329new_swordman_24370.obj'))
    body = 'character/swordman/' + dict(sections('character/swordman/swordman.chr'))['etc motion'][159].lower()
    if not body.endswith('/zigadvent_new.ani'):
        raise ValueError('吉格起手 ANI 已变')
    table = read('skill/swordmanskill.lst')
    ids = {}
    for pos in range(2, len(table)-9, 10):
        key, index = struct.unpack_from('<IxI', table, pos + 1)
        begin, end = struct.unpack_from('<II', archive.strings, 4 + 4 * index)
        ids[key] = 'skill/' + archive.strings[4+begin:4+end].decode('cp950').lower()
    commands = common.split('function ZigAttackWithChr', 1)[1].split('local appendage', 1)[0]
    links = {ids[int(a)]: int(b) for a, b in re.findall(r'sq_IsEnterSkill\((\d+)\).*?sendStateOnlyPacket\((\d+)\)', commands, re.S)}
    if sorted(links.values()) != list(range(16, 25)):
        raise ValueError('吉格响应技能列表变化')

    def action(motion, hits=(), finish=False):
        base, decl = (FINALE, last) if finish else (SHARED, obj)
        path = posixpath.normpath(base + decl['etc motion'][motion].lower())
        frames = [dict(delay=max(1, f['delay'] or 1), flags=f['flags'], attack_box=f['attack_box']) for f in ani(path)]
        attacks, damage = [], []
        for marker, attack, level, rate in hits:
            idx = flag(frames, marker) if marker else 0
            atk = base + decl['etc attack info'][attack].lower()
            if atk not in ATTACKS:
                raise ValueError('吉格 ATK 索引变化 ' + atk)
            read(atk)
            frames[idx]['attack_index'] = len(attacks)
            attacks.append(dict(source=atk))
            damage.append(row[level] * rate / 100.0)
        return dict(source_ani=path, frames=frames, tracks=tracks(path), attacks=attacks,
                    damage_multipliers=damage or [0], attack_origin_y=0, ground_anchored=True,
                    life_ms=sum(f['delay'] for f in frames))

    def add_layers(node, paths, marker=None):
        delay = 0 if marker is None else sum(f['delay'] for f in node['frames'][:flag(node['frames'], marker)])
        for path in paths:
            node['tracks'].extend(tracks(path.lower(), delay))

    states = {
        24: action(33, [(0, 18, 13, 1)]),
        12: action(36, [(10001, 19, 14, 1), (10002, 20, 15, 1), (10003, 20, 16, 1)]),
        13: action(37, [(10001, 19, 14, 1), (10003, 21, 16, 1)]),
        14: action(38),
        15: action(39, [(10003, 22, 17, .5), (10004, 22, 17, 1)]),
        16: action(41, [(0, 19, 14, 1)]), 17: action(42, [(0, 20, 15, 1)]),
        18: action(43, [(0, 22, 17, 1)]), 19: action(44),
        26: action(40, [(0, 23, 18, 1)]), 27: action(46, [(0, 21, 16, 1)]),
    }
    states['summon'] = states.pop(24)
    keys = shared['onkeyframeflag'].split('case 25:', 1)[1].split('case 26:', 1)[0]
    for i, atk in enumerate([24, 24, 25, 25, 26], 20):
        states[i] = action(45, [(0, atk, i-1, 1)])
        part = keys.split('case %d:' % i, 1)[1].split('break;', 1)[0]
        add_layers(states[i], re.findall(r'"([^"]+\.ani)"', part), 10001)
    add_layers(states[15], re.findall(r'"([^"]+\.ani)"', keys.split('case 15:', 1)[1].split('break;', 1)[0]))
    spin = states[15]['frames']
    for f in spin[flag(spin, 10004):flag(spin, 10005)]:
        f['attack_box'].append([-500, -500, 0, 1000, 1000, 500])
    states[15].update(motion_velocity=[1000, 0], motion_ms=300)
    add_layers(states[26], ['passiveobject/actionobject/monster/zig/animation/stonefall01_dodge.ani'], 10001)
    states[27].update(life_ms=3000, hit_interval_ms=500)
    for t in states[27]['tracks']:
        t.update(loop=True, lifetime_ms=3000)
    states['wind'] = action(40, [(0, 26, 0, 1)], True)
    states['wind']['hit_interval_ms'] = row[1]
    states['start'] = action(37, finish=True)
    states['ready'] = action(38, [(0, 23, 2, 1)], True)
    states['end'] = action(39, [(0, 24, 3, 1), (2, 25, 4, 1)], True)
    group = final['setstate'].split('case 241:', 1)[1].split('case 242:', 1)[0]
    for k, n in [('start',10), ('end',12)]:
        add_layers(states[k], re.findall(r'"([^"]+\.ani)"', group.split('case %d:' % n, 1)[1].split('break;', 1)[0]))
    explode = final['else'].split('case 241:')[2].split('case 243:', 1)[0]
    add_layers(states['end'], re.findall(r'"([^"]+\.ani)"', explode), 2)
    # 原 flag 2 用中心范围主动派发单次伤害；按项目地面盒投影，后续不沿用束缚盒。
    end = states['end']['frames']
    end[flag(end, 2)]['attack_box'] = [[-380, -110, 0, 760, 220, 400]]
    for name, mark, event in [('summon',10001,'zig_appear'), (13,10002,'zig_slam'), (26,10001,'zig_stone'),
                              ('wind',0,'zig_wind'), ('ready',0,'zig_ready'), ('end',0,'zig_drag'), ('end',2,'zig_explode')]:
        fs = states[name]['frames']
        fs[flag(fs, mark) if mark else 0]['camera_event'] = event
    states = {str(k): v for k, v in states.items()}
    node = effects['skills'][KEY]
    node.update(batch='native_objects', effect_mapping='source_zigadvent',
                evidence='状态241 flag1。道场 OFF 召唤24349/24→25；再次Ctrl在吉格处转24370/241，ON直接终结。联动16～19伤害沿用对应自动攻击，追踪速度为工程换算。',
                animations={'zigadvent_new': tracks(body)[1:]},
                zig=dict(spawn_frame=flag(ani(body),1), forward=static[0], stones=static[1], links=links,
                         states=states, cutin=tracks('common/cutscene/swordman_zigadvent.ani'),
                         stay=tracks(SHARED+obj['etc motion'][34].lower()), move=tracks(SHARED+obj['etc motion'][35].lower()),
                         teleport=tracks(SHARED+'animation/zig/teleport/teleport_disappear_body.ani'),
                         floor=tracks(FINALE+'animation/zigadvent/zigstart/zigstartback_start_floor.ani')))
