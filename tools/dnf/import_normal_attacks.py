"""86三角色普通攻击原帧、真实职业武器盒及声音。默认预览，不改穿戴/属性/技能。"""
import argparse
import hashlib
import json
import posixpath
import shutil
import xml.etree.ElementTree as ET
from pathlib import Path


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('仅允许当前86源')
    root = Path(api['PROJ_ROOT'])
    imp = api['ImportChrAttributesTool']
    archive = imp.Archive(client/'Script.pvf')
    pending, packages = {}, []
    audio_path = root/'config/dnf_audio_map.json'
    audio_text = audio_path.read_text(encoding='utf-8-sig')
    audio_index = {e.get('ID'): e for e in ET.parse(client/'audio.xml').getroot().iter() if e.get('ID')}
    weapon_index = {}
    for p in archive.index:
        if p.startswith('equipment/character/') and '/weapon/' in p and p.endswith('.ani'):
            weapon_index.setdefault((posixpath.basename(posixpath.dirname(p)), posixpath.basename(p)), []).append(p)
    try:
        for role, job in [('GhostKnight_male','[swordman]'),('GhostKnight_female','[creator mage]'),('Gunner_female','[at gunner]')]:
            folder = root/'main/player'/role
            hashes, cache, ids = {}, {}, set()
            def raw(p):
                data = archive.read(p)
                hashes[p] = hashlib.sha256(data).hexdigest()
                return data
            def ani(p):
                if p not in cache:
                    cache[p] = api['ParseAniTool'].parse_ani(raw(p))[1]
                return cache[p]
            def audio(ident, weight=1., trail=()):
                if ident in trail: raise ValueError('循环声音 '+ident)
                e = audio_index[ident]
                if e.tag == 'RANDOM':
                    return [v for child in e for v in (audio(child.get('TAG'),weight*float(child.get('PROB',1)),trail+(ident,))
                        if child.get('TAG') else [{'silent':True,'file':'','channel':'voice','weight':weight*float(child.get('PROB',1))}])]
                if not e.get('FILE'): raise ValueError('普攻声音不是单项/随机组 '+ident)
                path = e.get('FILE').replace('\\','/').lower()
                pack = client/'SoundPacks'/(posixpath.dirname(path).replace('/','_')+'.npk')
                target = folder/'npk'/pack.name
                if not pack.is_file(): raise ValueError('声音源包缺失 '+str(pack))
                if target.exists() and hashlib.sha256(target.read_bytes()).digest()!=hashlib.sha256(pack.read_bytes()).digest():
                    raise ValueError('声音包异源 '+str(target))
                packages.append((pack,target))
                return [{'file':posixpath.basename(path),'npk':pack.name,'channel':'sfx' if '/weapon/' in path or '/effect/' in path else 'voice','weight':weight}]
            role_path = folder/(role+'.json')
            text = role_path.read_text(encoding='utf-8-sig')
            cfg = json.loads(text)
            weapon_path = folder/(role+'_weapon_attack_boxes.json')
            weapons = json.loads(weapon_path.read_text(encoding='utf-8-sig'))
            equipment = json.loads((folder/'equipment.json').read_text(encoding='utf-8-sig'))
            chr_path = imp.CHARS[role]
            declarations = archive.sections(raw(chr_path),'cp950')
            chr_fields = dict(declarations)
            sources = {'Attack'+str(i+1):posixpath.normpath(posixpath.join(posixpath.dirname(chr_path),v)).lower()
                       for i,v in enumerate(chr_fields['attack motion'])}
            for name,key in [('JumpAttack','jumpattack motion'),('DashAttack','dashattack motion')]:
                sources[name] = posixpath.normpath(posixpath.join(posixpath.dirname(chr_path),chr_fields[key][0])).lower()
            if role == 'Gunner_female':
                # CHR JumpAttack is a control pose; import its three real phases instead.
                sources.pop('JumpAttack')
                for name in ['jumpattackready','jumpattackshoot','jumpattackend']:
                    sources[name]='character/gunner/atanimation/'+name+'.ani'
            items = {}
            for ident,item in equipment.get('weapon',{}).items():
                p = item.get('equ_path','')
                if p not in archive.index: continue
                active, models = False, []
                for tag, values in archive.sections(raw(p),'cp950'):
                    if tag == 'animation job': active = job in values
                    elif tag == 'layer variation' and active: models += [v.lower() for v in values if isinstance(v,str)]
                items[ident] = list(dict.fromkeys(models))
            weapons['normal_collision']={'aliases':list(sources),'weapon_item':items}
            models = sorted({m for vv in items.values() for m in vv})
            overrides, retained = imp.retained_motion_data(
                folder/'native_normal_attack.manifest.json', cfg['anim_clips'], sources, weapons, models)
            hashes.update(retained)
            unresolved=[]
            for alias,p in sources.items():
                clip=cfg['anim_clips'].get(alias,{}).copy()
                if clip.get('source_client') == 'dnf90us':
                    sources[alias] = clip['pvf_path']
                    for sounds in clip.get('sounds', {}).values():
                        ids.update(sounds)
                    continue
                fs=ani(p)
                clip.update(dir='basic/'+posixpath.basename(p)[:-4],pvf_path=p,source_sha256=hashes[p],
                    start=min(f['param'] for f in fs),count=len(fs),fps=1.0,loop=False,
                    frames=[f['param'] for f in fs],delay=[f['delay'] if f['delay'] is not None else 100 for f in fs],
                    image_pos=[fs[0]['x'],fs[0]['y']],image_pos_frames=[[f['x'],f['y']] for f in fs],
                    attack_box={str(i):f['attack_box'] for i,f in enumerate(fs)},
                    damage_box={str(i):f['damage_box'] for i,f in enumerate(fs)},
                    sounds={str(i):[f['sound']] for i,f in enumerate(fs) if f['sound']})
                if any(f['rotation'] or f['rx']!=1 or f['ry']!=1 for f in fs):
                    clip['image_rotation_frames']=[f['rotation'] for f in fs]
                    clip['image_rate_frames']=[[f['rx'],f['ry']] for f in fs]
                seq=[f['param'] for f in fs]
                weapon_count=0
                for model in models:
                    matches=weapon_index.get((model,posixpath.basename(p)),[])
                    if len(matches)!=1 or [f['param'] for f in ani(matches[0])] != seq:
                        weapons['weapon_dir'].get(model,{}).pop(alias,None)
                        unresolved.append({'alias':alias,'model':model,'candidates':matches})
                        continue
                    wf=ani(matches[0])
                    weapons['weapon_dir'].setdefault(model,{})[alias]={'frames':{str(i):f['attack_box'] for i,f in enumerate(wf)},
                        'pvf_path':matches[0],'source_sha256':hashes[matches[0]],'source_delays':[f['delay'] for f in wf]}
                    weapon_count+=int(any(f['attack_box'] for f in wf))
                enabled=(any(f['attack_box'] for f in fs) or weapon_count>0) and (role!='Gunner_female' or alias=='DashAttack')
                clip['native_normal_collision']={'enabled':enabled,'source':p,'source_sha256':hashes[p],
                    'policy':'original body/weapon boxes; no handwritten fallback; project contiguous-window ledger'}
                cfg['anim_clips'][alias]=clip
                text=imp.replace_field(text,['anim_clips'],alias,clip)
                ids.update(f['sound'] for f in fs if f['sound'])
            normal={'scope':'普通基础攻击；不启用未接被动/转职追加攻击、最终伤害公式或改全局47px。',
                    'frame_audio_aliases':list(sources),'swing_groups':{},'voice_groups':{},'hit_groups':{}}
            if role=='GhostKnight_female':
                for p in ['sqr/character/atswordman_load_state.nut','sqr/character/atswordman/atswordman_basic.nut',
                          'sqr/character/atswordman/atswordman_common.nut','sqr/character/atswordman/atswordman_new.nut']: raw(p)
                normal.update(combo_count=3,next_after_frame=3,stage_speed=[1.8,1.2,1.2],
                    movement={'neutral':30,'same':106,'opposite':0,'directional_acceleration':-500,
                        'mapping':'SQR static move values integrated as px/s through Playable; not native pixel calibration'},
                    swing_groups={'katana':['R_SWDA'],'ssword':['R_SWDB'],'club':['R_BLUNT'],'hsword':['R_SWDC'],'beamsword':['R_BEAMSWD']},
                    voice_groups={'Attack1':'R_SW_1ATK','Attack2':'R_SW_2ATK','Attack3':'R_SW_3ATK','DashAttack':'SW_DASHATK'},
                    hit_groups={'normal':'R_SWD_HIT','DashAttack':'R_SLESSSWDA_HIT'},
                    limits=['Base three stages; conditional skill3/62/127/148/202 branches remain inactive without implemented passives.',
                        'Directional static move integration is a 2D adapter, not full native acceleration.'])
            elif role=='GhostKnight_male':
                rows=[v for k,v in declarations if k=='weapon wav']
                for kind,index in [('ssword',0),('katana',1),('club',2),('hsword',3),('beamsword',5)]:
                    normal['swing_groups'][kind]=rows[index][:2]
                    normal['hit_groups'][kind]=rows[index][2:]
                normal['voice_groups']={f'Attack{i}':f'SM_ATK_0{i}' for i in range(1,4)}
                normal['limits']=['A/B assigned to project ordinary/final stage; exact native per-frame sound callbacks unverified.',
                                  'Existing combo protection retained; precise native input window not invented.']
            else:
                normal['hit_groups']['DashAttack']='R_SLIDING_HIT'
                normal['limits']=['Air count from gun default air_limit; ordinary ammo only.',
                    'Air input/phase adapter and sliding displacement use project state/2D movement; not full original state6 or XYZ.']
            for value in normal['swing_groups'].values():ids.update(value)
            for value in normal['hit_groups'].values():ids.update(value if isinstance(value,list) else [value])
            # 已由原帧派发的喊声不能在起手时再播一遍。
            for alias, voice in list(normal['voice_groups'].items()):
                clip = cfg['anim_clips'][alias]
                if clip.get('source_client') == 'dnf90us' and any(voice in row for row in clip['sounds'].values()):
                    del normal['voice_groups'][alias]
            ids.update(normal['voice_groups'].values())
            for ident in sorted(ids): audio_text=imp.replace_field(audio_text,['events'],ident,audio(ident))
            text=imp.replace_field(text,[],'native_normal_presentation',normal)
            pending[role_path]=text
            pending[weapon_path]=json.dumps(weapons,ensure_ascii=False,separators=(',',':'))+'\n'
            pending[folder/'native_normal_attack.manifest.json']=json.dumps({**overrides,'source_client':str(client),
                'pvf_sha256':hashlib.sha256((client/'Script.pvf').read_bytes()).hexdigest(),'files_sha256':hashes,
                'audio_xml_sha256':hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(),
                'aliases':sources,'weapon_items':items,'unresolved_weapon_bindings':unresolved,'controller':normal},ensure_ascii=False,indent=2)+'\n'
            print(role,'normal clips',len(sources),'weapon items',len(items),'unresolved',len(unresolved))
    finally: archive.file.close()
    pending[audio_path]=audio_text
    if args.write:
        for source,target in packages:
            if not target.exists(): shutil.copy2(source,target)
        for p,text in pending.items():
            data=text.encode('utf-8')
            if p.exists() and p.read_bytes().startswith(b'\xef\xbb\xbf'):data=b'\xef\xbb\xbf'+data
            if not p.exists() or p.read_bytes()!=data:p.write_bytes(data)
    print('NORMAL ATTACK IMPORT write=',args.write)
