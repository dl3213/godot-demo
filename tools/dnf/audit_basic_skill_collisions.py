"""86三角色基础/通用技能碰撞来源审计；只写.tmp报告，不导入或启用判定。"""
import argparse
import hashlib
import json
import posixpath
from pathlib import Path


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--output', default='.tmp/86_skill_collision/report.json')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('仅允许当前86源；不重开70阶段')
    project = Path(api['PROJ_ROOT']).resolve()
    output = (project / args.output).resolve()
    if not output.is_relative_to(project / '.tmp') or output.suffix != '.json':
        raise ValueError('研究报告只能写项目.tmp下JSON，避免覆盖运行配置或笔记')
    archive = api['ImportChrAttributesTool'].Archive(client / 'Script.pvf')
    hashes, animations = {}, {}

    def raw(path):
        path = path.lower()
        data = archive.read(path)
        hashes[path] = hashlib.sha256(data).hexdigest()
        return data

    def sections(path):
        return archive.sections(raw(path), 'cp950')

    def animation(path):
        path = path.lower()
        if path not in archive.index:
            return {'missing_source': True}
        if path not in animations:
            fs = api['ParseAniTool'].parse_ani(raw(path))[1]
            animations[path] = {
                'frames': [f['param'] for f in fs],
                'delay': [f['delay'] for f in fs],
                'image_pos': [[f['x'], f['y']] for f in fs],
                'attack_box': {str(i): f['attack_box'] for i, f in enumerate(fs) if f['attack_box']},
                'damage_box': {str(i): f['damage_box'] for i, f in enumerate(fs) if f['damage_box']}}
        return animations[path]

    def tracks(value, location=''):
        if isinstance(value, dict):
            if 'ani' in value and 'frames' in value:
                yield location, value
            else:
                for k, v in value.items():
                    yield from tracks(v, location + '/' + str(k))
        elif isinstance(value, list):
            for i, v in enumerate(value):
                yield from tracks(v, location + '/' + str(i))

    def relative(owner, name):
        return posixpath.normpath(posixpath.join(posixpath.dirname(owner), name.lower()))

    try:
        # Basename matches are only candidates. Gender and exact IMAGE sequence must agree.
        weapon_index = {}
        for path in archive.index:
            if path.startswith('equipment/character/swordman/weapon/') and path.endswith('.ani'):
                weapon_index.setdefault(posixpath.basename(path), []).append(path)
        roles = {}
        wanted_objects = set()
        for role in ['GhostKnight_male', 'GhostKnight_female', 'Gunner_female']:
            folder = project / 'main/player' / role
            load = lambda name: json.loads((folder / name).read_text(encoding='utf-8-sig'))
            skills = load(role + '_skills.json')
            body = load(role + '.json')['anim_clips']
            tree = load(role + '_skill_tree.json')
            effects = load('native_skill_effects.json')['skills']
            weapon_boxes = load(role + '_weapon_attack_boxes.json').get('weapon_dir', {})
            keys = list(dict.fromkeys(n['skill_key'] for n in tree['common'] + tree['pages']['sp']['jobs']['0']['nodes']))
            rows = []
            for key in keys:
                skill = skills[key]
                if skill.get('type') != '[active]':
                    continue
                aliases = skill.get('animation', [])
                if isinstance(aliases, str):
                    aliases = [aliases]
                bodies = []
                for alias in aliases:
                    clip = body.get(alias, {})
                    source = clip.get('pvf_path', '').lower()
                    native = animation(source) if source else {'unresolved_source': True}
                    boxes = {f: v for f, v in clip.get('attack_box', {}).items() if v}
                    candidates = []
                    for path in weapon_index.get(posixpath.basename(source), []) if source else []:
                        wa = animation(path)
                        if wa.get('attack_box'):
                            candidates.append({'source': path, 'attack_frames': list(wa['attack_box']),
                                               'image_sequence_aligned': wa['frames'] == native.get('frames')})
                    bodies.append({'alias': alias, 'source': source, 'native_attack_frames': list(native.get('attack_box', {})),
                        'project_attack_frames': list(boxes), 'attack_boxes_equal': boxes == native.get('attack_box', {}),
                        'frame_sequence_aligned': clip.get('frames', list(range(clip.get('start', 0), clip.get('start', 0) + clip.get('count', 0)))) == native.get('frames'),
                        'weapon_candidates_not_bindings': candidates,
                        'project_weapon_models_with_alias': [model for model, clips in weapon_boxes.items() if alias in clips]})
                fx = []
                for location, tr in tracks(effects.get(key, {})):
                    src = tr['ani'].lower()
                    native = animation(src)
                    fx.append({'binding': location, 'source': src, 'attack_frames': list(native.get('attack_box', {}))})
                    if native.get('attack_box'):
                        wanted_objects.add(src)
                rows.append({'skill': key, 'name': skill['name'], 'body': bodies, 'effect_tracks': fx,
                             'source_skill_fields': sections(key),
                             'project_runtime': effects.get(key, {}).get('basic_runtime', {})})
            roles[role] = rows

        object_chains = []
        prefixes = ('passiveobject/character/swordman/', 'passiveobject/character/gunner/',
                    'passiveobject/changqing_atswordman/', 'passiveobject/unclebang_shared_passive_object/swordman/')
        for path in archive.index:
            if not path.startswith(prefixes) or not path.endswith('.obj'):
                continue
            fields = archive.sections(archive.read(path), 'cp950')
            refs = {relative(path, v) for k, vs in fields if k in ['basic motion', 'etc motion']
                    for v in vs if isinstance(v, str) and v}
            if refs & wanted_objects:
                raw(path)
                atks = []
                for tag, values in fields:
                    if tag in ['attack info', 'etc attack info']:
                        for index, name in enumerate(values):
                            if name:
                                atk_path = relative(path, name)
                                atks.append({'tag': tag, 'index': index, 'source': atk_path,
                                             'fields': sections(atk_path) if atk_path in archive.index else []})
                object_chains.append({'source': path, 'matched_animations': sorted(refs & wanted_objects), 'attacks': atks})

        scripts = []
        names = ['liftslash', 'darkslash', 'gorecross', 'siryun', 'mountaincrash', 'snakeshadow', 'execution', 'chainslash', 'spinslash']
        for path in [f'sqr/character/atswordman/{n}/{n}.nut' for n in names] + ['sqr/character/atswordman/po_changqing_atswordman.nut']:
            if path not in archive.index:
                continue
            lines = raw(path).decode('cp950', errors='replace').splitlines()
            hits = [{'line': i+1, 'text': line.strip()} for i, line in enumerate(lines)
                    if any(s in line for s in ['SetCurrentAttackInfo', 'GetCustomAttackInfo', 'SetAttackBounding',
                                               'SendCreatePassiveObject', 'setTimeEvent', 'resetHitObjectList'])]
            scripts.append({'source': path, 'lexical_hits_not_execution_trace': hits})

        # Not present in the current visual timeline; preserve candidates separately instead
        # of claiming that every original object's spawn/attack state is already established.
        extra = []
        for path in ['passiveobject/character/swordman/gorecross.obj',
                     'passiveobject/character/gunner/subweaponbulletgatlingfront.obj',
                     'passiveobject/character/gunner/subweaponbulletgatlingup.obj',
                     'passiveobject/character/gunner/subweaponbulletgatlingaerial.obj',
                     'monster/gunner/robot/rx78.mob']:
            if path not in archive.index:
                continue
            fields = sections(path)
            motions = []
            for tag, values in fields:
                if tag in ['basic motion', 'attack motion', 'etc motion']:
                    for value in values:
                        if value:
                            source = relative(path, value)
                            motions.append({'source': source, 'native': animation(source)})
            extra.append({'source': path, 'fields': fields, 'motions': motions,
                          'scope': '源对象候选；出生帧/攻击信息切换/程序生成判定仍须控制器证据。'})

        result = {'schema_version': 1, 'scope': '基础/common树主动51项；静态来源审计，不导入/启用盒，不证明所有命中时序和3D语义。',
                  'source_client': str(client), 'pvf_sha256': hashlib.sha256((client/'Script.pvf').read_bytes()).hexdigest(),
                  'roles': roles, 'animations': animations, 'object_chains': object_chains, 'script_evidence': scripts,
                  'additional_object_candidates': extra,
                  'source_files_sha256': hashes}
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf8')
        for role, rows in roles.items():
            counts = {'active': len(rows), 'native_body': sum(any(b['native_attack_frames'] for b in r['body']) for r in rows),
                      'project_body': sum(any(b['project_attack_frames'] for b in r['body']) for r in rows),
                      'effect_geometry': sum(any(t['attack_frames'] for t in r['effect_tracks']) for r in rows)}
            print(role, counts)
        print('AUDIT ONLY', output)
    finally:
        archive.file.close()
