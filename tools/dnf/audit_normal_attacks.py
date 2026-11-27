"""三DNF角色普攻全链只读审计；只写报告，不导入/修复运行数据。"""
import argparse
import hashlib
import json
import posixpath
import re
import xml.etree.ElementTree as ET
from pathlib import Path


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--output', default='.tmp/normal_attack_audit/source_report.json')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('普攻审计仅允许当前86幻境源')
    root = Path(api['PROJ_ROOT'])
    output = (root / args.output).resolve()
    if output == root or root / 'main' in output.parents or root / 'config' in output.parents:
        raise ValueError('审计报告不能覆盖运行目录')
    archive = api['ImportChrAttributesTool'].Archive(client / 'Script.pvf')
    hashes, animation_cache = {}, {}
    runtime_paths = list((root / 'main/player').glob('*.gd'))
    runtime_paths += list((root / 'main/combat').glob('*.gd'))
    runtime_paths += list((root / 'common').glob('*.gd'))
    for role in api['THREE_CHARACTERS']:
        runtime_paths += [p for p in (root / 'main/player' / role).iterdir() if p.suffix in ['.gd', '.json', '.tscn']]
    before = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest() for p in runtime_paths}

    def read(path):
        raw = archive.read(path)
        hashes[path] = hashlib.sha256(raw).hexdigest()
        return raw

    def sections(path):
        return archive.sections(read(path), 'cp950')

    def animation(path):
        if path not in animation_cache:
            images, frames = api['ParseAniTool'].parse_ani(read(path))
            animation_cache[path] = {'images': images, 'frames': frames}
        return animation_cache[path]

    def root_fields(source):
        fields, mode = {}, ''
        for key, values in source:
            if key in ['pvp', 'dungeon']: mode = key; continue
            if key in ['/pvp', '/dungeon']: mode = ''; continue
            if mode != 'pvp' and not key.startswith('/'):
                fields.setdefault(key, values)
        return fields

    report = {'scope': __doc__, 'source_client': str(client),
              'pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest(),
              'exe_sha256': hashlib.sha256((client / 'DNF.exe').read_bytes()).hexdigest(),
              'roles': {}, 'source_files': hashes, 'runtime_files_before': before,
              'scripts': {}, 'audio_groups': {}, 'limitations': ['Source presence does not prove active native branch.',
                  'ATK values are not final damage formulas.', 'Source ANI control holds require engine logic.',
                  'No original-client input or memory writes; gameplay files must remain byte-identical.']}
    try:
        weapon_index = {}
        for path in archive.index:
            if path.startswith('equipment/character/') and '/weapon/' in path and path.endswith('.ani'):
                weapon_index.setdefault((posixpath.basename(posixpath.dirname(path)),posixpath.basename(path)), []).append(path)
        jobs = {'GhostKnight_male':'[swordman]', 'GhostKnight_female':'[creator mage]', 'Gunner_female':'[at gunner]'}
        for role in api['THREE_CHARACTERS']:
            folder = root / 'main/player' / role
            config = json.loads((folder / (role+'.json')).read_text(encoding='utf-8-sig'))
            equipment = json.loads((folder / 'equipment.json').read_text(encoding='utf-8-sig'))
            weapons = json.loads((folder / (role+'_weapon_attack_boxes.json')).read_text(encoding='utf-8-sig'))
            chr_path = api['ImportChrAttributesTool'].CHARS[role]
            chr_sections = sections(chr_path)
            fields = dict(chr_sections)
            role_record = {'chr': chr_path, 'chr_declarations': [(k,v) for k,v in chr_sections if k in [
                'attack motion','attack info','dashattack motion','dashattack info','jumpattack motion','jumpattack info',
                'weapon wav','weapon hit info','weapon skill info','width','upgrade weapon attack power rate']],
                'config': config.get('config', {}), 'attack_frames': config.get('attack_frames', {}),
                'animations': {}, 'attack_info': {}, 'weapon_bindings': []}
            names = {'Attack'+str(i+1): p for i,p in enumerate(fields.get('attack motion', []))}
            names.update({'DashAttack': fields.get('dashattack motion',[''])[0], 'JumpAttack': fields.get('jumpattack motion',[''])[0]})
            if role == 'Gunner_female':
                for alias in ['attack1shootup','attack1shootdown','attack2shootup','attack2shootdown','normal_reload']:
                    clip = config['anim_clips'].get(alias,{})
                    names[alias] = posixpath.relpath(clip.get('pvf_path',''),posixpath.dirname(chr_path))
                for alias, file in [('jumpattackready','jumpattackready.ani'),('jumpattackshoot','jumpattackshoot.ani'),('jumpattackend','jumpattackend.ani')]:
                    names[alias] = 'ATAnimation/'+file
                role_record['native_normal_attack'] = config.get('native_normal_attack', {})
            for alias, relative in names.items():
                path = posixpath.normpath(posixpath.join(posixpath.dirname(chr_path),relative)).lower()
                if path not in archive.index:
                    role_record['animations'][alias] = {'missing_source':path}
                    continue
                native = animation(path)
                nf = native['frames']
                clip = config['anim_clips'].get(alias,{})
                count = int(clip.get('count',0))
                sequence = clip.get('frames',list(range(int(clip.get('start',0)),int(clip.get('start',0))+count)))
                checks = {}
                legacy_air = role == 'Gunner_female' and alias == 'JumpAttack' and bool(config.get('native_normal_presentation'))
                if clip and not legacy_air:
                    checks = {'frame_count':count==len(nf),'image_sequence':sequence==[f['param'] for f in nf],
                              'delay':clip.get('delay',[])==[f['delay'] for f in nf],
                              'image_position': [clip.get('image_pos_frames',[clip.get('image_pos',[]) for _ in range(count)])[i]
                                                 for i in range(count)] == [[f['x'],f['y']] for f in nf]}
                    for field in ['attack_box','damage_box']:
                        checks[field] = count == len(nf) and all(clip.get(field,{}).get(str(i),[])==f[field] for i,f in enumerate(nf))
                role_record['animations'][alias] = {'source':path,'native':native,'project':clip,'checks':checks,
                    'comparison_scope': 'legacy CHR control pose; active GunnerAirAttack uses ready/shoot/end' if legacy_air else 'source body frames',
                    'unique_image_positions_equal': bool(clip) and
                        {tuple(p) for p in clip.get('image_pos_frames',[clip.get('image_pos',[])])} ==
                        {(f['x'], f['y']) for f in nf},
                    'source_total_ms':sum(f['delay'] or 0 for f in nf),
                    'project_total_ms':sum(clip.get('delay',[])),
                    'source_flags':[[i,f['flags']] for i,f in enumerate(nf) if f['flags']],
                    'source_sounds':[[i,f['sound']] for i,f in enumerate(nf) if f['sound']]}
                related = path[:-4]+'.als'
                if related in archive.index:
                    role_record['animations'][alias]['source_als'] = {'path':related,'sections':sections(related)}
            atk_paths = fields.get('attack info',[]) + fields.get('dashattack info',[]) + fields.get('jumpattack info',[])
            if role == 'GhostKnight_female': atk_paths += ['ATAttackInfo/Attack4.atk']
            for rel in atk_paths:
                path = posixpath.normpath(posixpath.join(posixpath.dirname(chr_path),rel)).lower()
                if path in archive.index:
                    ss=sections(path)
                    role_record['attack_info'][path]={'sections':ss,'dungeon_or_root':root_fields(ss)}
            for item_id, item in equipment.get('weapon',{}).items():
                path = str(item.get('equ_path','')).lower()
                if path not in archive.index: continue
                ss = sections(path)
                active, models = False, []
                for key, values in ss:
                    if key == 'animation job': active = jobs[role] in values
                    elif active and key == 'layer variation': models += [v.lower() for v in values if isinstance(v,str)]
                models = list(dict.fromkeys(models))
                legacy = weapons.get('weapon_item',{}).get(item_id,[])
                normal = weapons.get('normal_collision',{})
                selected = normal.get('weapon_item',{}).get(item_id,[]) if normal else legacy
                record = {'item_id':item_id,'source':path,'weapon_type':item.get('type_dir',item.get('weapon_type','')),
                          'source_models':models,'project_legacy_models':legacy,'project_normal_models':selected,'model_mapping_equal':models==selected,
                          'declared_speeds':[(k,v) for k,v in ss if k in ['attack speed','move speed','cast speed','weight']],
                          'animations':[]}
                for model in models:
                    for alias, anim in role_record['animations'].items():
                        if 'source' not in anim: continue
                        candidates = weapon_index.get((model,posixpath.basename(anim['source'])),[])
                        if len(candidates)!=1:
                            record['animations'].append({'model':model,'alias':alias,'source_candidates':candidates,'status':'missing_or_ambiguous'})
                            continue
                        native = animation(candidates[0])
                        stored = weapons.get('weapon_dir',{}).get(model,{}).get(alias,{})
                        boxes = stored.get('frames',{})
                        record['animations'].append({'model':model,'alias':alias,'source':candidates[0],
                            'frame_sequence_matches_body':[f['param'] for f in native['frames']]==[f['param'] for f in anim['native']['frames']],
                            'project_present':bool(stored),'boxes_equal':bool(stored) and all(boxes.get(str(i),[])==f['attack_box'] for i,f in enumerate(native['frames'])),
                            'native_attack_frames':[i for i,f in enumerate(native['frames']) if f['attack_box']],
                            'native_frame_count':len(native['frames'])})
                role_record['weapon_bindings'].append(record)
            report['roles'][role] = role_record
        script_paths = ['sqr/character/swordman_load_state.nut','sqr/character/atswordman_load_state.nut',
            'sqr/character/atgunner_load_state.nut','sqr/character/swordman/attack/attack.nut',
            'sqr/character/atswordman/atswordman_common.nut','sqr/character/atswordman/atswordman_header.nut',
            'sqr/character/atswordman/atswordman_basic.nut','sqr/character/atswordman/attack/attakc.nut',
            'sqr/character/atswordman/atswordman_new.nut','sqr/character/atgunner/cancel/atgunnercancel.nut',
            'sqr/character/atgunner/newstayjumpshoot/newstayjumpshoot.nut']
        for path in script_paths:
            if path not in archive.index: continue
            text = read(path).decode('utf-8-sig', errors='replace').replace('\r','')
            report['scripts'][path] = {'sha256':hashes[path], 'text':text,
                                      'functions':re.findall(r'function\s+(\w+)',text)}
        audio_bytes = (client / 'audio.xml').read_bytes()
        report['audio_xml_sha256'] = hashlib.sha256(audio_bytes).hexdigest()
        audio = ET.fromstring(audio_bytes)
        audio_index = {e.get('ID'): e for e in audio.iter() if e.get('ID')}
        for ident in ['R_SW_1ATK','R_SW_2ATK','R_SW_3ATK','R_SWDA','R_SWD_HIT',
                      'R_MINERALSWDA','MINERALSWDB','SM_ATK_01','SM_ATK_02','SM_ATK_03']:
            if ident in audio_index:
                report['audio_groups'][ident] = ET.tostring(audio_index[ident], encoding='unicode')
        report['runtime_files_after'] = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest() for p in runtime_paths}
        report['runtime_unchanged'] = report['runtime_files_after'] == before
        if not report['runtime_unchanged']: raise RuntimeError('运行文件在审计期间变化，请核对并重跑')
        output.parent.mkdir(parents=True,exist_ok=True)
        output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
        for role, record in report['roles'].items():
            diffs = {name:[key for key,value in anim.get('checks',{}).items() if not value] for name,anim in record['animations'].items()}
            print(role,'body differences=',{k:v for k,v in diffs.items() if v},
                  'weapon mapping mismatches=',sum(not b['model_mapping_equal'] for b in record['weapon_bindings']))
        print('NORMAL ATTACK AUDIT sources=',len(hashes),'runtime_files=',len(before),'unchanged=',report['runtime_unchanged'])
    finally:
        archive.file.close()
