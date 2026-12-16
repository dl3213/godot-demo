"""86基础/common身体与武器盒导入。独立对象/抓取/伤害倍率不在本批范围。"""
import argparse
import hashlib
import json
import posixpath
from pathlib import Path


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('仅允许当前86源')
    project = Path(api['PROJ_ROOT'])
    importer = api['ImportChrAttributesTool']
    archive = importer.Archive(client / 'Script.pvf')
    pending = {}
    pvf_hash = hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest()
    try:
        hashes, cache, role_sources = {}, {}, set()

        def raw(path):
            role_sources.add(path)
            data = archive.read(path)
            hashes[path] = hashlib.sha256(data).hexdigest()
            return data

        def animation(path):
            role_sources.add(path)
            if path not in cache:
                _, frames = api['ParseAniTool'].parse_ani(raw(path))
                cache[path] = frames
            return cache[path]

        for role, job in [('GhostKnight_male', '[swordman]'),
                          ('GhostKnight_female', '[creator mage]'),
                          ('Gunner_female', '[at gunner]')]:
            role_sources.clear()
            folder = project / 'main/player' / role
            load = lambda name: json.loads((folder / name).read_text(encoding='utf-8-sig'))
            body_path = folder / (role + '.json')
            body_text = body_path.read_text(encoding='utf-8-sig')
            body = load(role + '.json')['anim_clips']
            skills = load(role + '_skills.json')
            tree = load(role + '_skill_tree.json')
            weapon_path = folder / (role + '_weapon_attack_boxes.json')
            weapons = load(weapon_path.name)
            equipment = load('equipment.json')
            keys = list(dict.fromkeys(n['skill_key'] for n in tree['common'] + tree['pages']['sp']['jobs']['0']['nodes']))
            keys = [key for key in keys if skills[key].get('type') == '[active]']
            aliases = sorted({alias for key in keys for alias in skills[key].get('animation', [])})
            # EQU gender block is authoritative. Existing legacy maps may name male models.
            items = {}
            for item_id, item in equipment.get('weapon', {}).items():
                source = item.get('equ_path', '')
                if source not in archive.index:
                    continue
                active, models = False, []
                for tag, values in archive.sections(raw(source), 'cp950'):
                    if tag == 'animation job':
                        active = job in values
                    elif active and tag == 'layer variation':
                        models.extend(v.lower() for v in values if isinstance(v, str))
                items[item_id] = list(dict.fromkeys(models))
            models = sorted({m for dirs in items.values() for m in dirs})
            weapon_index = {}
            for path in archive.index:
                if path.startswith('equipment/character/') and '/weapon/' in path and path.endswith('.ani'):
                    weapon_index.setdefault((posixpath.basename(posixpath.dirname(path)), posixpath.basename(path)), []).append(path)
            unresolved, imported = [], []
            weapons['basic_collision'] = {'aliases': aliases, 'weapon_item': items}
            overrides, retained = importer.retained_motion_data(
                folder/'native_basic_collision.manifest.json', body, aliases, weapons, models)
            hashes.update(retained)
            role_sources.update(retained)
            for alias in aliases:
                clip = dict(body[alias])
                if clip.get('source_client') == 'dnf90us':
                    previous = load('native_basic_collision.manifest.json')['aliases']
                    imported.append(next(row for row in previous if row['alias'] == alias))
                    continue
                source = clip.get('pvf_path', '').lower()
                if source not in archive.index:
                    raise ValueError('基础身体缺源: ' + alias)
                frames = animation(source)
                indices = clip.get('frames', list(range(clip.get('start', 0), clip.get('start', 0) + clip.get('count', 0))))
                if [f['param'] for f in frames] != indices:
                    raise ValueError('身体帧序不匹配: ' + alias)
                clip['attack_box'] = {str(i): f['attack_box'] for i, f in enumerate(frames)}
                weapon_count = 0
                for model in models:
                    matches = weapon_index.get((model, posixpath.basename(source)), [])
                    if len(matches) != 1:
                        unresolved.append({'alias': alias, 'model': model, 'reason': 'missing_or_ambiguous', 'candidates': matches})
                        # Never retain an earlier imported binding after its source becomes unresolved.
                        weapons['weapon_dir'].get(model, {}).pop(alias, None)
                        continue
                    path = matches[0]
                    wf = animation(path)
                    if [f['param'] for f in wf] != indices:
                        unresolved.append({'alias': alias, 'model': model, 'reason': 'image_sequence_mismatch', 'source': path})
                        weapons['weapon_dir'].get(model, {}).pop(alias, None)
                        continue
                    weapons['weapon_dir'].setdefault(model, {})[alias] = {
                        'frames': {str(i): f['attack_box'] for i, f in enumerate(wf)},
                        'pvf_path': path, 'source_sha256': hashes[path],
                        'source_delays': [f['delay'] for f in wf],
                    }
                    if any(f['attack_box'] for f in wf):
                        weapon_count += 1
                # Grab detectors and target-dependent preview finishers must not become free damage.
                excluded = alias in ['basic_vaneslashtry', 'basic_vaneslash', 'basic_trytread',
                                     'basic_treadshoot', 'basic_executionattack_body', 'basic_attack1',
                                     'basic_attack1shootup']
                has_geometry = any(f['attack_box'] for f in frames) or weapon_count > 0
                query_only = role == 'GhostKnight_male' and alias == 'basic_vaneslashtry' and clip.get('native_basic_collision',{}).get('query_only',False)
                if query_only: excluded = False
                clip['native_basic_collision'] = {
                    'enabled': has_geometry and not excluded,
                    'source': source, 'source_sha256': hashes[source],
                    'policy': 'once_per_contiguous_body_weapon_window; project hit ledger, not original damage formula',
                    'deferred': 'grab_or_projectile_controller' if excluded else ('no_body_or_weapon_box' if not has_geometry else ''),
                }
                if query_only: clip['native_basic_collision']['query_only'] = True
                body_text = importer.replace_field(body_text, ['anim_clips'], alias, clip)
                imported.append({'alias': alias, 'enabled': clip['native_basic_collision']['enabled'],
                                 'query_only':query_only, 'body_frames': sum(bool(f['attack_box']) for f in frames), 'weapon_models': weapon_count})
            output = body_text.encode('utf8')
            if body_path.read_bytes().startswith(b'\xef\xbb\xbf'):
                output = b'\xef\xbb\xbf' + output
            pending[body_path] = output
            pending[weapon_path] = (json.dumps(weapons, ensure_ascii=False, separators=(',', ':')) + '\n').encode('utf8')
            manifest = {**overrides, 'schema_version': 1, 'source_client': str(client),
                        'source_pvf_sha256': pvf_hash,
                        'scope': __doc__, 'aliases': imported, 'unresolved_weapon_bindings': unresolved,
                        'files_sha256': {p: hashes[p] for p in sorted(role_sources)},
                        'limits': ['independent objects not enabled', 'grab target confirmation not enabled',
                                   'existing stats.attack damage retained; ATK damage formulas not imported',
                                   'existing BoxGeometry and 47px projection unchanged']}
            pending[folder / 'native_basic_collision.manifest.json'] = (json.dumps(manifest, ensure_ascii=False, indent=2) + '\n').encode('utf8')
            print(role, 'aliases=', len(aliases), 'enabled=', sum(a['enabled'] for a in imported), 'unresolved=', len(unresolved))
    finally:
        archive.file.close()
    if args.write:
        for path, data in pending.items():
            if not path.exists() or path.read_bytes() != data:
                path.write_bytes(data)
    print('BASIC COLLISION IMPORT write=', args.write)
