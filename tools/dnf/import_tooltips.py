"""86物品/技能说明；只导显示元数据，不修改战斗、穿戴或技能等级。"""
import argparse
import ctypes
import hashlib
import json
from pathlib import Path


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('说明数据仅允许86幻境来源')
    root = Path(api['PROJ_ROOT'])
    archive = api['ImportChrAttributesTool'].Archive(client / 'Script.pvf')
    mapper = ctypes.WinDLL('kernel32', use_last_error=True).LCMapStringEx
    mapper.argtypes = [ctypes.c_wchar_p, ctypes.c_uint, ctypes.c_wchar_p, ctypes.c_int,
                       ctypes.c_wchar_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_long]
    mapper.restype = ctypes.c_int

    def simplified(text):
        if not text:
            return ''
        count = mapper('zh-CN', 0x02000000, text, -1, None, 0, None, None, 0)
        buffer = ctypes.create_unicode_buffer(count)
        if not count or not mapper('zh-CN', 0x02000000, text, -1, buffer, count, None, None, 0):
            raise ctypes.WinError(ctypes.get_last_error())
        return buffer.value

    def display(values):
        return [simplified(x) if isinstance(x, str) else x for x in values]

    def split_skill(sections):
        common, dungeon = {}, {}
        mode = ''
        for key, values in sections:
            if key in ['dungeon', 'pvp', 'death tower', 'warroom']:
                mode = key
            elif key in ['/dungeon', '/pvp', '/death tower', '/warroom']:
                mode = ''
            elif not key.startswith('/'):
                target = dungeon if mode == 'dungeon' else common if not mode else None
                if target is not None:
                    target.setdefault(key, []).append(values)
        def first(name, default=None):
            return (dungeon.get(name) or common.get(name) or [default])[0]
        return first

    data = {'version': 1, 'source_client': str(client),
            'pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest(),
            'text_conversion': 'PVF cp950 original retained; display text uses Windows NLS zh-CN simplified, not a separate simplified PVF.',
            'reference_level': 1, 'items': {}, 'skills': {}, 'missing_items': [],
            'limits': 'Display only. Level1 source parameters, not learned levels or final damage. Paired EQU values are retained; the view uses the first declared value, without guessing min/max, quality rolls or environmental formulas. No new restrictions or gameplay stats applied. Tooltip frame is an editable project style, not claimed as extracted native artwork.'}
    item_fields = {'name', 'name2', 'basic explain', 'detail explain', 'explain', 'flavor text',
                   'rarity', 'minimum level', 'usable job', 'equipment type', 'sub type',
                   'attach type', 'weight', 'durability', 'value', 'equipment physical attack',
                   'equipment magical attack', 'separate attack', 'physical attack', 'magical attack',
                   'physical defense', 'magical defense', 'attack speed', 'cast speed', 'move speed',
                   'physical critical hit', 'magical critical hit', 'attack success', 'stuck',
                   'HP MAX', 'MP MAX', 'HP regen speed', 'MP regen speed', 'hit recovery',
                   'fire resistance', 'water resistance', 'light resistance', 'dark resistance',
                   'icon', 'elemental property'}
    try:
        paths = set()
        for role in api['THREE_CHARACTERS']:
            folder = root / 'main/player' / role
            equipment = json.loads((folder / 'equipment.json').read_text(encoding='utf-8-sig'))
            for part, items in equipment.items():
                if not isinstance(items, dict):
                    continue
                for eid, entry in items.items():
                    if not isinstance(entry, dict):
                        continue
                    path = str(entry.get('equ_path', '')).replace('\\', '/').lower()
                    if path:
                        paths.add(path)
                    else:
                        data['missing_items'].append({'role': role, 'part': part, 'id': eid, 'path': '', 'reason': 'no source path'})
            skills = json.loads((folder / (role + '_skills.json')).read_text(encoding='utf-8-sig'))
            for path in skills:
                if path in data['skills']:
                    continue
                raw = archive.read(path)
                sections = archive.sections(raw, 'cp950')
                first = split_skill(sections)
                source = {}
                for field in ['name', 'type', 'explain', 'basic explain', 'command key explain',
                              'skill command advantage', 'consume MP', 'cool time', 'casting time',
                              'consume item', 'required level', 'static data', 'icon']:
                    values = first(field)
                    if values is not None:
                        source[field] = values
                levels = first('level info', [])
                row = []
                if levels and isinstance(levels[0], int) and levels[0] > 0:
                    width = levels[0]
                    if (len(levels)-1) % width != 0:
                        raise ValueError('level info width mismatch: '+path)
                    row = levels[1:1+width]
                # 保留模板及参数源；运行端仅显示已能从该行/静态数组读取的项。
                properties = [values for key, values in sections if key == 'level property']
                entry = {'sha256': hashlib.sha256(raw).hexdigest(), 'source': source,
                         'display': {k: display(v) for k, v in source.items()},
                         'level_row': row, 'level_properties': properties,
                         'display_properties': [display(v) for v in properties]}
                data['skills'][path] = entry
        for path in sorted(paths):
            if path not in archive.index:
                data['missing_items'].append({'path': path, 'reason': 'absent from current86 PVF'})
                continue
            raw = archive.read(path)
            source = {}
            # 只取顶层声明，禁止把条件效果的stat/then字段当常驻属性。
            blocked = 0
            for key, values in archive.sections(raw, 'cp950'):
                if key in ['if', 'then', 'pvp', 'avatar select ability', 'avatar type select', 'skill data up', 'skill levelup']:
                    blocked += 1
                    continue
                if key in ['/if', '/then', '/pvp', '/avatar select ability', '/avatar type select', '/skill data up', '/skill levelup']:
                    blocked = max(0, blocked-1)
                    continue
                if not blocked and key in item_fields and key not in source:
                    source[key] = values
            data['items'][path] = {'sha256': hashlib.sha256(raw).hexdigest(), 'source': source,
                                   'display': {k: display(v) for k, v in source.items()}}
        # 名称从同源LST→STK解析，供无色晶块等消耗品显示，不能按旧编号猜。
        required_ids = set()
        for entry in data['skills'].values():
            values = entry['source'].get('consume item', [])
            if len(values) % 3:
                raise ValueError('consume item requires id / first count / last count')
            required_ids.update(int(values[i]) for i in range(0, len(values)-2, 3) if isinstance(values[i], int))
        lookup = {}
        number = None
        import struct
        raw = archive.read('stackable/stackable.lst')
        for offset in range(2, len(raw)-4, 5):
            kind = raw[offset]
            value = struct.unpack_from('<i', raw, offset+1)[0]
            if kind == 2:
                number = value
            elif kind == 7 and number is not None:
                start, end = struct.unpack_from('<II', archive.strings, 4+4*value)
                path = archive.strings[4+start:4+end].decode('cp950').replace('\\', '/').lower()
                if number in required_ids:
                    lookup[number] = path if path.startswith('stackable/') else 'stackable/'+path
                number = None
        data['required_items'] = {}
        for number, path in sorted(lookup.items()):
            ss = dict(archive.sections(archive.read(path), 'cp950'))
            data['required_items'][str(number)] = {'path': path, 'name': ss.get('name', [''])[0],
                                                   'display_name': simplified(ss.get('name', [''])[0])}
        output = root / 'config/dnf_tooltips.json'
        if args.write:
            output.write_text(json.dumps(data, ensure_ascii=False, indent=2)+'\n', encoding='utf8')
        print('TOOLTIPS items=', len(data['items']), 'skills=', len(data['skills']),
              'missing source=', len(data['missing_items']), 'write=', args.write)
    finally:
        archive.file.close()
