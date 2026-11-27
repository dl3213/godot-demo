"""86男鬼基础独立判定：保留OBJ/ATK/ANI原件，控制适配与原始数据分开。"""
import argparse
import hashlib
import json
import posixpath
import struct
from pathlib import Path


def run(argv, api):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--client-root', required=True)
    p.add_argument('--write', action='store_true')
    args = p.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('仅允许86源')
    folder = Path(api['PROJ_ROOT']) / 'main/player/GhostKnight_male'
    archive = api['ImportChrAttributesTool'].Archive(client / 'Script.pvf')
    hashes = {}
    pending = {}
    try:
        def raw(path):
            data = archive.read(path)
            hashes[path] = hashlib.sha256(data).hexdigest()
            return data

        def sections(path): return archive.sections(raw(path), 'cp950')

        ids, previous = {}, None
        listing = raw('passiveobject/passiveobject.lst')
        for offset in range(2,len(listing)-4,5):
            kind, value = listing[offset], struct.unpack_from('<i',listing,offset+1)[0]
            if kind == 2: previous = value
            elif kind == 7:
                start,end = struct.unpack_from('<II',archive.strings,4+value*4)
                name = archive.strings[4+start:4+end].decode('cp950').lower()
                ids['passiveobject/'+name] = previous

        def ani(path):
            fs = api['ParseAniTool'].parse_ani(raw(path))[1]
            return {'ani': path, 'source_sha256': hashes[path],
                    'frames': [{'delay': f['delay'], 'attack_box': f['attack_box'], 'flags': f['flags'],
                                'img': 'sprite/'+f['path'] if f['path'] not in ['?',''] else '', 'index': f['param'], 'pos': [f['x'], f['y']],
                                'rate': [f['rx'], f['ry']], 'rotation': f['rotation'],
                                'rgba': f['rgba'], 'blend': f['graphic_effect'], 'flip': f['flip_type'],
                                'sounds': [f['sound']] if f['sound'] else []} for f in fs]}

        def skill(slug):
            mode, result = '', {}
            for tag, value in sections('skill/swordman/' + slug + '.skl'):
                if tag in ['pvp', 'death tower', 'warroom']: mode = tag
                elif tag == 'dungeon': mode = tag
                elif tag.startswith('/') and tag[1:] == mode: mode = ''
                elif mode in ['', 'dungeon'] and not tag.startswith('/'): result[tag] = value
            return result

        objects = {}
        for name, obj, motion in [
            ('wave', 'normalwave', 'normalwavefire_light/light_normalwavefire'),
            ('gorecross', 'gorecross', 'gorecross1'),
            ('ashenfork', 'ashenforksub', 'ashenforksub'),
            ('hopsmash', 'hopsmashsub', 'hopsmashsubfront1'),
            ('vane', 'vaneslash', 'vaneslash')]:
            path = 'passiveobject/character/swordman/' + obj + '.obj'
            fields = sections(path)
            attacks = []
            for tag, values in fields:
                if tag in ['attack info', 'etc attack info']:
                    for i, value in enumerate(values):
                        if value:
                            source = posixpath.normpath(posixpath.join(posixpath.dirname(path), value.lower()))
                            attacks.append({'kind': tag, 'index': i, 'source': source, 'fields': sections(source)})
            objects[name] = {'object': path, 'native_object_id': ids[path], 'fields': fields, 'attacks': attacks,
                             **ani('passiveobject/character/swordman/animation/' + motion + '.ani')}
        objects['wave']['variants'] = {'0': ani('passiveobject/unclebang_shared_passive_object/swordman/animation/normalwave/normalwave.ani')}
        data = {slug: skill(slug) for slug in ['normalwave', 'gorecross', 'ashenfork', 'hopsmash', 'vaneslash']}
        objects['wave']['motion'] = {'velocity': [data['normalwave']['static data'][0], 0]}
        objects['gorecross']['motion'] = {'velocity': [data['gorecross']['static data'][0], 0]}
        objects['gorecross']['render_source_animation'] = False
        objects['hopsmash']['professions'] = [3]
        objects['vane']['control'] = {'rotation_ms': data['vaneslash']['static data'][0],
                                     'hit_count': data['vaneslash']['static data'][1]}
        constants = dict(zip(*[iter(next(v for k,v in sections('data/skill/swordman.sd') if k=='int'))]*2))
        objects['vane']['origin_xyz'] = [constants['vs hit x offset'],0,constants['vs hit z offset']]
        objects['vane']['origin_evidence'] = '86 cb3ae5..cb3b3e native object20022 at facing-relative vs hit x offset and vs hit z offset; cb3c14..cb3cc8 target uses same point. XYZ projected locally; full target carry AI not added.'
        animations = {slug: ani('character/swordman/animation/' + slug + '.ani') for slug in ['gorecross', 'vaneslashtry', 'vaneslash']}
        character_atks = {slug: sections('character/swordman/attackinfo/' + slug + '.atk')
                          for slug in ['vaneslashtry', 'vaneslashupper', 'vaneslashsmash']}
        result = {'schema_version': 1, 'objects': objects, 'body_sources': animations,
                  'character_atks': character_atks, 'skill_sources': data,
                  'control_mapping': {
                      'gorecross': {'spawn_frame': 7, 'third_frame': 14, 'base_end_frame': 10, 'third_professions': [3]},
                      'hopsmash': {'impact_frame': 4, 'impact_professions': [3]},
                      'vane': {'try_alias': 'basic_vaneslashtry', 'smash_frame': 5}},
                  'source_files_sha256': hashes,
                  'source_pvf_sha256': hashlib.sha256((client/'Script.pvf').read_bytes()).hexdigest(),
                  'limits': ['ANI six-tuples and original frames are unmodified; existing ground-plane projection retained',
                             'object movement/spawn and Vane control are explicit project adaptations; not full native 3D/grab AI',
                             'Gore base cuts at frame10; Berserker third cut retained per user correction; no skill-level gating',
                             'Vane detected target receives upper/smash directly; surrounding ring uses original ANI boxes',
                             'damage still uses existing stats.attack; no native damage formula or buffs/passives added']}
        role_skills = json.loads((folder/'GhostKnight_male_skills.json').read_text(encoding='utf-8-sig'))
        tree = json.loads((folder/'GhostKnight_male_skill_tree.json').read_text(encoding='utf-8-sig'))
        keys = list(dict.fromkeys(n['skill_key'] for n in tree['common']+tree['pages']['sp']['jobs']['0']['nodes']))
        non_attacks = {'backstep','quickstanding','jumppowerup','magicalattackup','superarmoroncast','guard','khazan'}
        result['coverage'] = {key: ('non_attacking_no_damage_box' if Path(key).stem in non_attacks else
                                   'body_weapon_and_independent_object' if Path(key).stem in data else 'body_weapon')
                              for key in keys if role_skills[key].get('type') == '[active]'}
        pending[folder/'native_basic_object_collisions.json'] = (json.dumps(result, ensure_ascii=False, indent=2)+'\n').encode('utf8')
        # Persist the explicitly authorized male collision controllers without rewriting bodies/equipment.
        effects_path = folder/'native_skill_effects.json'
        text = effects_path.read_text(encoding='utf-8-sig')
        effects = json.loads(text)
        cross = dict(effects['skills']['skill/swordman/gorecross.skl'].get('basic_runtime', {}))
        cross.update({'handler': 'cross', 'source': {'static_data': data['gorecross']['static data']},
                      'third_professions': [3], 'base_end_frame': 10})
        replace = api['ImportChrAttributesTool'].replace_field
        text = replace(text, ['skills', 'skill/swordman/gorecross.skl'], 'basic_runtime', cross)
        text = replace(text, ['skills', 'skill/swordman/hopsmash.skl','basic_runtime'], 'impact_professions', [3])
        text = replace(text, ['skills','skill/swordman/vaneslash.skl','basic_runtime'], 'presentation_followup', False)
        pending[effects_path] = text.encode('utf8')
        # Actual detector, not a damaging rectangle: upper/smash only after a real target contact.
        body_path = folder/'GhostKnight_male.json'
        text = body_path.read_text(encoding='utf-8-sig')
        body = json.loads(text)
        collision = dict(body['anim_clips']['basic_vaneslashtry']['native_basic_collision'])
        collision.update({'enabled': True, 'query_only': True, 'deferred': ''})
        text = replace(text, ['anim_clips','basic_vaneslashtry'], 'native_basic_collision', collision)
        pending[body_path] = (b'\xef\xbb\xbf' if body_path.read_bytes().startswith(b'\xef\xbb\xbf') else b'')+text.encode('utf8')
        manifest_path = folder/'native_basic_collision.manifest.json'
        if manifest_path.exists():
            manifest = json.loads(manifest_path.read_text(encoding='utf8'))
            for entry in manifest['aliases']:
                if entry['alias'] == 'basic_vaneslashtry': entry.update({'enabled':True,'query_only':True})
            pending[manifest_path] = (json.dumps(manifest,ensure_ascii=False,indent=2)+'\n').encode('utf8')
    finally:
        archive.file.close()
    if args.write:
        for path, content in pending.items():
            if not path.exists() or path.read_bytes() != content: path.write_bytes(content)
    print('MALE OBJECT COLLISIONS',len(objects),'source objects; write=',args.write)
