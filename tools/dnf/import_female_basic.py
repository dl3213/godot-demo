"""86女鬼/女枪基础主动表现导入。由dnf_tools.py单入口调用；不写场景、穿戴或武器盒。"""
import argparse
import copy
import hashlib
import json
import posixpath
import shutil
import struct
from collections import defaultdict
from pathlib import Path
import xml.etree.ElementTree as ET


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
    archive = importer.Archive(client/'Script.pvf')
    parse_ani = api['ParseAniTool'].parse_ani
    xml = ET.parse(client/'audio.xml').getroot()
    by_id = {e.get('ID'): e for e in xml.iter() if e.get('ID')}
    audio_path = project/'config/dnf_audio_map.json'
    audio_text = audio_path.read_text(encoding='utf-8-sig')
    config_path = project/'config/skill_asset_source.json'
    config_text = config_path.read_text(encoding='utf-8-sig')
    config = json.loads(config_text)
    pending = {}
    # Explicit same-client choices already established for the female sword effects.
    patch_name = '! 女鬼剑士技能补丁.NPK'
    image_index = defaultdict(list)
    key = (b'puchikon@neople dungeon and fighter '+b'DNF'*100)[:256]
    for pack in (client/'ImagePacks2').iterdir():
        if pack.suffix.lower() != '.npk':
            continue
        with pack.open('rb') as f:
            if f.read(16) != b'NeoplePack_Bill\0':
                continue
            for _ in range(struct.unpack('<I', f.read(4))[0]):
                offset, size = struct.unpack('<II', f.read(8))
                name = bytes(x^y for x,y in zip(f.read(256), key)).split(b'\0')[0].decode('cp949', errors='replace').lower()
                image_index[name].append((pack, offset, size))
    try:
        for role, job, body_dir in [('GhostKnight_female','atswordman','swordman'), ('Gunner_female','atgunner','gunner')]:
            folder = project/'main/player'/role
            role_path = folder/(role+'.json')
            role_text = role_path.read_text(encoding='utf-8-sig')
            skill_path = folder/(role+'_skills.json')
            skill_text = skill_path.read_text(encoding='utf-8-sig')
            original_skills = json.loads(skill_text)
            effect_path = folder/'native_skill_effects.json'
            effects = json.loads(effect_path.read_text(encoding='utf-8-sig'))
            tree = json.loads((folder/(role+'_skill_tree.json')).read_text(encoding='utf-8-sig'))
            allowed = {n['skill_key'] for n in tree['common']+tree['pages']['sp']['jobs']['0']['nodes']}
            hashes, missing, sound_ids, entries, clips = {}, set(), set(), {}, {}
            unresolved_templates = set()
            base = 'character/'+body_dir+'/atanimation/'
            common = 'common/commoneffect/animation/'

            def raw(path):
                data = archive.read(path)
                hashes[path] = hashlib.sha256(data).hexdigest()
                return data

            def sections(path):
                return archive.sections(raw(path),'cp950')

            def dungeon(path):
                fields, mode = {}, ''
                for tag, value in sections(path):
                    if tag in ['pvp','death tower','warroom']: mode = tag
                    elif tag == 'dungeon': mode = 'dungeon'
                    elif tag.startswith('/') and tag[1:] == mode: mode = ''
                    elif mode in ['', 'dungeon'] and not tag.startswith('/'): fields[tag] = value
                levels = fields.get('level info', [])
                width = int(levels[0]) if levels else 0
                return {'static_data':fields.get('static data',[]), 'level_one':levels[1:1+width],
                        'casting_ms':int(fields.get('casting time',[0])[0])}

            def frames(path):
                data = raw(path)
                _, result = parse_ani(data)
                if len(result) != struct.unpack_from('<H',data)[0]:
                    raise ValueError('不完整ANI '+path)
                return result

            def attached(path, fs, start=0, stack=()):
                als = path+'.als'
                if als not in archive.index: return []
                ss = sections(als)
                refs = {v[1].lower():posixpath.normpath(posixpath.join(posixpath.dirname(path),v[0].lower())) for k,v in ss if k=='use animation'}
                result = []
                for tag,v in ss:
                    if tag not in ['add','none effect add','create draw only object','create draw only object follow parent']: continue
                    dx = dy = dz = 0
                    if tag.startswith('create draw'):
                        frame,ref,dx,dy,dz = v[:5]; layer = 10000
                    else: frame,layer,ref = v[:3]
                    # -1 is the native disabled/unbound ALS entry, not Python's last frame.
                    if frame < 0: continue
                    if frame >= len(fs): raise ValueError('ALS帧越界 '+als)
                    time = start+sum(max(1,f['delay'] or 1) for f in fs[:frame])
                    for child in track(refs[ref.lower()],time,layer,stack+(path,)):
                        xy = child.get('offset',[0,0]); child['offset']=[xy[0]+dx,xy[1]+dy-dz]
                        child['binding']={'file':als,'tag':tag,'frame':frame}
                        result.append(child)
                return result

            def track(path, start=0, layer=10000, stack=(), image_variation=None):
                if path in stack: raise ValueError('ALS循环 '+path)
                if path not in archive.index:
                    missing.add(path); return []
                fs = frames(path); result = []
                for f in fs:
                    img = 'sprite/'+f['path'].lower() if f['path'] not in ('','?') else ''
                    if '%' in img:
                        if image_variation is not None:
                            img = img % image_variation
                        else:
                            unresolved_templates.add((path,img))
                            img = ''  # native weapon-dependent template is not a concrete IMG; never guess 00.
                    result.append({'img':img,'index':f['param'],'delay':max(1,f['delay'] or 1),
                                   'pos':[f['x'],f['y']],'rate':[f['rx'],f['ry']], 'rgba':f['rgba'],
                                   'rotation':f['rotation'],'blend':f['graphic_effect'],'flip':f['flip_type'],
                                   'sounds':[f['sound']] if f['sound'] else []})
                    if f['sound']: sound_ids.add(f['sound'])
                return [{'ani':path,'start_ms':start,'layer':layer,'frames':result}]+attached(path,fs,start,stack)

            def body(name):
                alias = 'basic_'+name
                if alias not in clips:
                    path = base+name+'.ani'; fs = frames(path)
                    clips[alias] = {'dir':'skill/'+name,'pvf_path':path,'source_sha256':hashes[path],
                        'start':min(f['param'] for f in fs),'count':len(fs),'fps':1.0,'loop':False,
                        'frames':[f['param'] for f in fs],'delay':[f['delay'] if f['delay'] is not None else 100 for f in fs],
                        'image_pos':[fs[0]['x'],fs[0]['y']], 'image_pos_frames':[[f['x'],f['y']] for f in fs],
                        'damage_box':{str(i):f['damage_box'] for i,f in enumerate(fs)},
                        'sounds':{str(i):[f['sound']] for i,f in enumerate(fs) if f['sound']}}
                    # Presentation reimport retains the separately authorized collision batch.
                    previous = json.loads(role_text)['anim_clips'].get(alias, {})
                    if 'native_basic_collision' in previous:
                        if previous['native_basic_collision']['source_sha256'] != hashes[path]:
                            raise ValueError('碰撞源变更，须重新审计: '+path)
                        clips[alias]['attack_box'] = {str(i):f['attack_box'] for i,f in enumerate(fs)}
                        clips[alias]['native_basic_collision'] = previous['native_basic_collision']
                    if any(f['rotation'] or f['rx']!=1 or f['ry']!=1 for f in fs):
                        clips[alias]['image_rotation_frames']=[f['rotation'] for f in fs]
                        clips[alias]['image_rate_frames']=[[f['rx'],f['ry']] for f in fs]
                    sound_ids.update(f['sound'] for f in fs if f['sound'])
                return alias

            def register(slug, names, handler='sequence', **metadata):
                path = f'skill/{job}/{slug}.skl'
                if path not in allowed or original_skills[path]['type'] != '[active]':
                    raise ValueError('不属于未转职主动目录 '+path)
                aliases = [body(n) for n in names]
                runtime = {'handler':handler,'presentation_only':True,'source':dungeon(path),**metadata}
                node = {'animations':{alias:attached(base+name+'.ani',frames(base+name+'.ani')) for alias,name in zip(aliases,names)},
                        'basic_runtime':runtime}
                e = copy.deepcopy(original_skills[path])
                e.update(animation=aliases, effect={'native_timeline':f'res://main/player/{role}/native_skill_effects.json'},
                         native_female_basic_presentation=True, speed_type='cast speed' if handler in ['buff','summon'] else 'attack speed')
                for field in ['sound','cast_sound','cast_voice','segment_sounds','charge','chain_auto_final']:
                    e.pop(field,None)
                entries[path]=e; effects['skills'][path]=node
                effects.setdefault('audit',{})[path]={'name':e['name'],'animations':aliases,'note':'未转职基础主动表现；不新增攻击盒、伤害、抓取/机器人AI或增益数值。'}
                return node

            def audio(node, alias, ident, frame=0):
                sound_ids.add(ident)
                node.setdefault('frame_audio',{}).setdefault('basic_'+alias,[]).append({'id':ident,'frame':frame})

            def object_event(node, alias, frame, tracks, offset=(0,0), **metadata):
                for tr in tracks:
                    previous = tr.get('offset',[0,0]); tr['offset']=[previous[0]+offset[0],previous[1]+offset[1]]
                node['basic_runtime'].setdefault('objects',{}).setdefault('basic_'+alias,[]).append({'frame':frame,'tracks':tracks,**metadata})

            cast1,cast2 = ('cast1-1','cast1-2') if job=='atswordman' else ('throw1','throw2')
            for slug in ['jumppowerup','magicalattackup','superarmoroncast']:
                n=register(slug,[cast1,cast2],'buff')
                n['animations']['basic_'+cast1]=track(common+'buffchargeglow.ani')+track(common+'buffchargeparticle.ani')
                n['animations']['basic_'+cast2]=track(common+'buffstartglow.ani')+track(common+'buffstartparticle.ani')
                if slug!='superarmoroncast':
                    audio(n,cast2, ('SW_LEAP_BUFF' if slug=='jumppowerup' else 'SW_ANCIENT') if job=='atswordman' else ('FG_LEAP_BUFF' if slug=='jumppowerup' else 'FG_ANCIENT'))
            n=register('quickstanding',['sit'],'crouch')
            n['animations']['basic_sit']=track(common+'quickstandingeffect.ani')
            if job=='atswordman':
                evidence='sqr/character/atswordman/'
                for slug in ['darkslash','gorecross','siryun','mountaincrash','snakeshadow','chainslash','spinslash','execution']:
                    raw(evidence+slug+'/'+slug+'.nut')
                po='passiveobject/changqing_atswordman/changqing_751675335_atswordman.obj'
                raw('sqr/character/atswordman/po_changqing_atswordman.nut')
                motions=dict(sections(po))['etc motion']
                def object_motion(i):return track(posixpath.dirname(po)+'/'+motions[i].lower())
                register('darkslash',['darkslash1','darkslash2'])
                n=register('gorecross',['gorecross','gorecross_finish'],'chain',queue_frame=3)
                for name,i in [('gorecross',0),('gorecross_finish',1)]:
                    ts=object_motion(i)
                    if i==1:
                        raw('passiveobject/changqing_atswordman/particle/atgorecross.ptl')
                        for tr in ts:tr['motion']={'velocity':[400,0],'acceleration':[-400/0.280,0],'stop_x_ms':280}
                    object_event(n,name,2,ts,(80,-60))
                n=register('siryun',['siryun'])
                raw('passiveobject/changqing_atswordman/particle/siryun.ptl')
                for f in [1,4]:
                    ts=object_motion(2)
                    for tr in ts:tr.update(lifetime_ms=500,travel=[400,0])
                    object_event(n,'siryun',f,ts,(120,-50))
                n=register('mountaincrash',['mountaincrash'],'air_drop',landing_divisor=3)
                audio(n,'mountaincrash','SW_NEAR_BLOW')
                # Follow this client's actual index5 binding, not a guessed same-name effect.
                ts=object_motion(5)
                scale=n['basic_runtime']['source']['level_one'][2]/100
                for tr in ts:
                    for f in tr['frames']:f['rate']=[r*scale for r in f['rate']]
                object_event(n,'mountaincrash',3,ts,(120,0),ground=True)
                register('snakeshadow',['snakeshadow_ready','snakeshadow_side_body','snakeshadow_up_body','snakeshadow_down_body'],'direction')
                register('chainslash',['chainslash01_body','chainslash02_body','chainslash03_body'],'chain',queue_frame=4,transition_frame=7,
                         horizontal_motion={'velocity_index':0,'acceleration_index':1},turn_between_stages=True)
                n=register('atexecution',['execution_body','executionloop_body','executionattack_body'],'grab',presentation_followup=True)
                object_event(n,'execution_body',4,object_motion(10),(100,0))
                n=register('spinslash',['spinslash','spinslash2'],'counter')
                object_event(n,'spinslash2',0,object_motion(5))
            else:
                fx='character/gunner/effect/animation/'
                sound_ids.update(['R_WREVOLVERA','R_9MILLIA','R_BOWGUNA','R_HCANNONA','R_MUSKETA'])
                n=register('liftshot',['attack1','attack1shootup'],'shot',shot_frame=1,playback_windows={'basic_attack1':[0,1],'basic_attack1shootup':[1,2]})
                n['animations']['basic_attack1shootup']=track(fx+'liftshotup.ani')
                audio(n,'attack1','FG_RISINGSHOT')
                n['basic_runtime']['weapon_shot']=True
                for slug,voice in [('silverbullet','FG_SSHOT'),('highanglesliding','FG_HIGH_SLIDING'),('stayonjumpshoot','FG_SKYSHOT')]:
                    n=register(slug,['throw1','throw2'],'buff')
                    n['animations']['basic_throw1']=track(common+'buffchargeglow.ani')+track(common+'buffchargeparticle.ani')
                    n['animations']['basic_throw2']=track(common+'buffstartglow.ani')+track(common+'buffstartparticle.ani')
                    audio(n,'throw2',voice)
                n=register('robotrx78',['setrobot'],'summon')
                audio(n,'setrobot','R_FG_LRUNNER');audio(n,'setrobot','ROBOT_SET_01')
                robot='monster/gunner/robot/rx78_ani/'
                lifetime=n['basic_runtime']['source']['level_one'][2]
                mob=dict(sections('monster/gunner/robot/rx78.mob'))
                obj='passiveobject/character/gunner/rx78explosion.obj'
                explosion=dict(sections(obj))
                explosion_ani=posixpath.normpath(posixpath.join(posixpath.dirname(obj),explosion['basic motion'][0].lower()))
                n['basic_runtime']['robot']={'mob':'monster/gunner/robot/rx78.mob','lifetime_ms':lifetime,
                    'sight':mob['sight'][0],'move_raw':mob['move speed'][0], 'attack_delay_ms':mob['attack delay'][0],
                    'attack_kind':mob['attack kind'], 'nearest':mob['targeting nearest'][0],
                    'tracks':{'idle':track(robot+'stay.ani'),'move':track(robot+'move.ani'),
                              'boom':track(robot+'boom.ani')+track(robot+'boomeffect.ani')},
                    'explosion':{'object':obj,'source_animation':explosion_ani,'frames':frames(explosion_ani),
                                 'attack_info':sections(posixpath.normpath(posixpath.join(posixpath.dirname(obj),explosion['attack info'][0].lower())))},
                    'mapping_note':'MOB nearest/sight/move/delay and original explosion boxes; project ground-plane seek/arm/self-destruct adapter. Damage uses existing stats.attack, no native damage formula or full native monster AI/HP model.'}
                for slug,pack,voice in [('gatling','gatling','FG_GATTLING'),('flamethrower','flamethrower','FG_FGUN')]:
                    n=register(slug,['subweaponfrontrapid1','subweaponfrontrapid2','subweaponuprapid1','subweaponuprapid2'],'rapid',aim_up=(slug=='gatling'))
                    audio(n,'subweaponfrontrapid1',voice);audio(n,'subweaponuprapid1',voice)
                    for aim in ['front','up'] if slug=='gatling' else ['front']:
                        for phase in [1,2]:
                            alias=f'basic_subweapon{aim}rapid{phase}'
                            n['animations'][alias]=track(fx+f'subweapon/{pack}/at{aim}rapid{phase}a.ani')+track(fx+f'subweapon/{pack}/at{aim}rapid{phase}b.ani')
                    if slug=='gatling':
                        n['basic_runtime'].update(interval_ms=n['basic_runtime']['source']['level_one'][1],maximum_ms=n['basic_runtime']['source']['level_one'][2])
                        n['basic_runtime']['pulse_tracks']={'front':track(fx+'gatlinggunshootfront.ani'),'up':track(fx+'gatlinggunshootup.ani')}
                        # STATE14 c04287 calls the weapon GROUP, not the unrelated GATLING_SHOT effect.
                        group=by_id['G_MACHINEGUNA']
                        n['basic_runtime']['pulse_audio_group']=[{'id':e.get('TAG'),'delay_ms':round(float(e.get('DELAY','0'))*1000)} for e in group]
                        sound_ids.update(e.get('TAG') for e in group)
                        n['basic_runtime']['pulse_variants']={aim:[track(fx+f'gatlingshoot{aim}{i}.ani') for i in [1,2]] for aim in ['front','up']}
                        n['basic_runtime']['projectiles']={}
                        for aim,ident,origin in [('front',22200,[153,0,44]),('up',22202,[126,0,137])]:
                            ptl=f'character/gunner/particle/subweapon/gatling{aim}.ptl'
                            ps=sections(ptl)
                            if next(v[1] for k,v in ps if k=='object') != ident:raise ValueError('格林对象ID变化')
                            obj=f'passiveobject/character/gunner/subweaponbulletgatling{aim}.obj'
                            os=sections(obj)
                            ani=posixpath.normpath(posixpath.join(posixpath.dirname(obj),next(v[0].lower() for k,v in os if k=='basic motion')))
                            speed=next(v[0] for k,v in ps if k=='move variable 1')
                            life=next(v[0] for k,v in ps if k=='life time')
                            ts=track(ani)
                            for tr in ts:tr.update(loop=True,lifetime_ms=life,origin_xyz=origin,motion={'velocity':[speed if aim=='front' else speed*2**-.5,0 if aim=='front' else -speed*2**-.5]})
                            n['basic_runtime']['projectiles'][aim]={'ptl':ptl,'object':obj,'object_index':ident,'tracks':ts}
                        n['basic_runtime']['evidence']='86 bebcb0 selects front/up PTL; c03fed/c0419e..c0422d female origin correction; c04287 G_MACHINEGUNA. 2D visual projection, no new damage.'
                    else:
                        n['basic_runtime'].update(interval_ms=n['basic_runtime']['source']['level_one'][2],maximum_ms=n['basic_runtime']['source']['level_one'][1])
                        # The passive ANI has only boxes. The original object class builds ATfire_start/loop/end.
                        fire=fx+'subweapon/flamethrower/'
                        n['basic_runtime']['rapid_visual']={}
                        for phase in ['start','loop','end']:
                            ts=track(fire+'atfire_'+phase+'.ani')
                            # The auxiliary glow is separately transformed by the native object.
                            # Archive its source; do not overlay its unverified rectangular light at the flame pivot.
                            raw(fire+'fire_glow_'+phase+'.ani')
                            for tr in ts:tr['origin_xyz']=[144,0,65]
                            n['basic_runtime']['rapid_visual'][phase]=ts
                        n['basic_runtime']['evidence']='86 ac674b..ac69ff builds female ATfire_start/loop/end; c18ba2..c18cab female object origin (144,0,65). Auxiliary fire_glow source archived; its native independent transform is not yet reproduced and is not overlaid at a guessed pivot. Not the empty hitbox ANI.'
                        raw('passiveobject/character/gunner/subweaponbulletflamethrowerat.obj')
                        n['basic_runtime']['rapid_start_audio']=['FLAMETHROWER_FIRE','FLAMETHROWER_LOOP']
                        sound_ids.update(n['basic_runtime']['rapid_start_audio'])
                n=register('punisher',['trytread','treadshoot'],'grab_shoot',presentation_followup=True,
                           playback_windows={'basic_treadshoot':[0,0]},shots=5)
                n['basic_runtime']['preview_note']='后段为无目标表现预览；不伪造抓取、命中或伤害，原10000ms控制帧仍归档。'
                n['animations']['basic_trytread']=track(fx+'attrytread.ani')
                n['basic_runtime']['pulse_tracks_by_weapon']={weapon:track(fx+'shooteffect/attread'+name+'.ani') for weapon,name in
                    [('revolver','revolver'),('automatic','automatic'),('hcannon','handcannon'),('bowgun','bowgun'),('musket','musket')]}
                audio(n,'treadshoot','R_FG_SPGUN')
                n=register('grenadenone',['throw1','throw2'],'buff')
                audio(n,'throw2','FG_GRENADE')
                raw('passiveobject/character/gunner/grenadenone.obj')
                ts=track('passiveobject/character/gunner/animation/grenadenone.ani')
                for tr in ts:
                    tr.update(lifetime_ms=800,motion={'velocity':[200,-200],'acceleration':[0,500]})
                blasts=track('passiveobject/character/gunner/animation/grenadenonebombfloornormal.ani')+track('passiveobject/character/gunner/animation/grenadenonebombfloordodge.ani')
                for tr in blasts:tr['start_ms']+=800;tr['offset']=[160,0]
                object_event(n,'throw2',1,ts+blasts,(20,0))
                n['basic_runtime']['preview_note']='原OBJ/ANI爆炸层；投掷曲线为表现适配，尚未还原原生弹跳/碰撞/装填库存控制。'

            normal_attack = {}
            if job == 'atgunner':
                # CNGunner STATE8: draw -> shoot -> final draw -> final shoot -> reload.
                # 10000ms entries are controller holds, never a 1ms animation substitute.
                for name in ['Attack1','Attack2','attack1shootdown','attack2shootdown',
                             'attack1shootup','attack2shootup','normal_reload']:
                    source_name = 'reload' if name == 'normal_reload' else name.lower()
                    alias = body(source_name)
                    clip = clips.pop(alias)
                    clip['dir'] = 'basic/'+source_name
                    clip['attack_box'] = {str(i):f['attack_box'] for i,f in enumerate(frames(base+source_name+'.ani')) if f['attack_box']}
                    previous_normal=json.loads(role_text)['anim_clips'].get(name,{})
                    if 'native_normal_collision' in previous_normal:
                        if previous_normal['native_normal_collision']['source_sha256'] != clip['source_sha256']:
                            raise ValueError('普攻碰撞源改变，须重新审计 '+name)
                        clip['native_normal_collision']=previous_normal['native_normal_collision']
                        clip['attack_box']={str(i):f['attack_box'] for i,f in enumerate(frames(base+source_name+'.ani'))}
                    clips[name] = clip
                    normal_attack[name] = {'source':clip['pvf_path'],
                        'control_frames':[i for i,ms in enumerate(clip['delay']) if ms >= 10000],
                        'playback_note':'原DELAY保持；STATE8控制起手末帧/射击首末帧，拔枪和收枪独立变速、射击定速。'}
                defaults={}; subtype=None
                weapon_types=['revolver','automatic','musket','hcannon','bowgun']
                for tag,values in sections('etc/gunnerdefaultguninfo.etc'):
                    if tag=='sub type':subtype=int(values[0]);defaults[weapon_types[subtype]]={'sub_type':subtype}
                    elif tag in ['integer','string']:defaults[weapon_types[subtype]][tag]=values
                sd=raw('data/skill/gunner.sd');tokens=[]
                for at in range(2,len(sd)-4,5):
                    kind=sd[at];value=struct.unpack_from('<I',sd,at+1)[0]
                    if kind==2:tokens.append(struct.unpack_from('<i',sd,at+1)[0])
                    elif kind==4:tokens.append(struct.unpack_from('<f',sd,at+1)[0])
                    elif kind in [5,6,7,8]:
                        begin,end=struct.unpack_from('<II',archive.strings,4+value*4)
                        tokens.append(archive.strings[4+begin:4+end].decode('cp950'))
                coefficients={key:tokens[tokens.index(key)+1] for key in ['at gun shoot delay rate','at gun draw speed rate']}
                # All six current weapon sources use the default gun table (no gun-data override).
                weapons={}
                for ident,item in json.loads((folder/'equipment.json').read_text(encoding='utf-8-sig'))['weapon'].items():
                    ss=sections(item['equ_path'])
                    if any(k in ['gun data','gun integer data','gun string data'] for k,v in ss):
                        raise ValueError('需要解析独立枪械覆盖 '+item['equ_path'])
                    weapons[ident]={'source':item['equ_path'],'sub_type':next(v[0] for k,v in ss if k=='sub type')}
                groups={}
                for ident in sorted({s for row in defaults.values() for s in row['string'][3:5]}):
                    e=by_id[ident]
                    groups[ident]=[{'id':child.get('TAG'),'delay_ms':round(float(child.get('DELAY','0'))*1000)} for child in e]
                    if e.tag != 'GROUP' or not groups[ident]:raise ValueError('枪声不是GROUP '+ident)
                    sound_ids.update(child['id'] for child in groups[ident])
                normal_cfg={'defaults':defaults,'coefficients':coefficients,'weapon_sources':weapons,'audio_groups':groups,
                    'integer_fields':{'ground_limit':0,'air_limit':1,'pre_wait_ms':3,'post_wait_ms':4,'reload_speed':5,'draw_speed':9},
                    'code_evidence':{'load':'bf50f0 / bf98d0; GunInfo base=actor+5e58',
                        'wait':'bef820: trunc(base_ms * float32(1000/attack_raw) * female_delay_rate)',
                        'draw':'befae0: trunc(base_draw * attack_raw * .001 * female_draw_rate)',
                        'reload':'bef9c0: trunc(base_reload * attack_raw * .001)',
                        'state':'c20c56..c21d26 / c08993..c08cf2; phase0/2 draw,1/3 shoot,4 reload',
                        'sample':'2026-10-24女枪自动手枪950×1.0: 6发、前54ms/接段108ms、draw1170/reload899；其余武器按静态代码，未逐枪原机采样。'},
                    'scope':'地面普攻时序/身体/枪声；保留现有子弹视觉/轨迹/判定，不启用枪械被动、空中连射、装备速度聚合。'}
                # Real normal-ammo chain: default gun PTL -> passiveobject.lst -> OBJ -> ANI.
                po_list=raw('passiveobject/passiveobject.lst');po_map={};number=None
                for at in range(2,len(po_list)-4,5):
                    kind=po_list[at];value=struct.unpack_from('<I',po_list,at+1)[0]
                    if kind==2:number=value
                    elif kind in [5,6,7,8] and number is not None:
                        begin,end=struct.unpack_from('<II',archive.strings,4+value*4)
                        po_map[number]='passiveobject/'+archive.strings[4+begin:4+end].decode('cp950').lower();number=None
                up=[[84,0,102],[85,0,106],[106,0,107],[98,0,94],[73,0,99]]
                down=[[75,0,72],[77,0,68],[94,0,55],[89,0,59],[77,0,65]]
                # beb8f0 female branch ->16d0730; c02204/0e/17 reads Z/Y/X for air muzzle.
                jump=[[59,0,56],[60,0,55],[78,0,41],[65,0,36],[62,0,49]]
                normal_cfg['projectiles']={}
                for weapon,row in defaults.items():
                    normal_cfg['projectiles'][weapon]={}
                    for aim,index in [('up',0),('down',1),('jump',2)]:
                        ptl=row['string'][index].lower();ss=sections(ptl)
                        obj_index=next(v[1] for k,v in ss if k=='object');obj=po_map[obj_index]
                        obj_ss=sections(obj);ani=posixpath.normpath(posixpath.join(posixpath.dirname(obj),next(v[0] for k,v in obj_ss if k=='basic motion').lower()))
                        fs=frames(ani);ts=track(ani)
                        for tr in ts:
                            for frame,source in zip(tr['frames'],fs):frame['attack_box']=source['attack_box']
                        flash_name='pistol' if weapon in ['revolver','automatic'] else ('handcannon' if weapon=='hcannon' else weapon)
                        flash=track('character/gunner/effect/animation/shooteffect/'+aim+flash_name+'.ani',image_variation=(0,4))
                        speed=next((v[0] for k,v in ss if k=='move variable 1'),0)
                        normal_cfg['projectiles'][weapon][aim]={'ptl':ptl,'object_index':obj_index,'object':obj,'ani':ani,
                            'tracks':ts,'flash_tracks':flash,'x_speed':speed,'life_ms':next(v[0] for k,v in ss if k=='life time'),
                            'rotation_angle':next((v for k,v in ss if k=='rotation angle'),[0,0,0]),
                            'muzzle':{'up':up,'down':down,'jump':jump}[aim][row['sub_type']],
                            'projectile_origin':([45,0,104] if aim=='up' else [41,0,79]) if aim!='jump' else jump[row['sub_type']],
                            'final_muzzle_offset':([46,-6] if aim=='up' else [46,-5]) if aim!='jump' else [0,0]}
                normal_cfg['code_evidence']['muzzle']='beb860: female tables16d06a0/16d06e8; befc40 final offsets16d0778/16d0780'
                normal_cfg['code_evidence']['flash']='bf5c90 -> bee630: no special ammo returns4;108fe40/108f4e0 passes variation(0,4).2026-10-24 live special ammo pointer=0, cache contains handcannon041/042.'
                normal_cfg['code_evidence']['air']='beb8f0 female muzzle table16d0730 read by c02204..c02217; gun default integer[1] air limit; original JumpAttack PTL/OBJ/ANI. Air projectile spawn uses that muzzle as 2D adapter, not full native particle origin/recoil.'
                normal_cfg['scope']='地面及空中普通弹素材/炮焰/枪声；PTL速度寿命和空中高度碰撞为二维适配，非完整原生3D弹道/被动/元素弹/反冲物理。'
                role_text=importer.replace_field(role_text,[],'native_normal_attack',normal_cfg)
                sound_ids.update(['GUN_GRAB','BOWGUN_GRAB','R_FG_FINALSHOT'])

            # Runtime data keeps exact source semantics and separates known bindings from adaptation.
            for path,node in effects['skills'].items():
                if path not in entries:continue
                node['basic_runtime']['scope_note']='动画/音效/特效；无新攻击盒或伤害。条件、按键及阶段控制为工程适配，非完整原生状态机复刻。'
                if node['basic_runtime'].get('robot'):
                    node['basic_runtime']['presentation_only']=False
                    node['basic_runtime']['scope_note']='RX78启用地面寻敌/自爆AI及原爆炸ANI攻击盒；移动/触发为项目二维适配，伤害沿用stats.attack，非原版完整怪物AI/伤害公式。'
                    effects['audit'][path]['note']=node['basic_runtime']['scope_note']
            def visit(value):
                if isinstance(value,dict):
                    if 'ani' in value and 'frames' in value:yield value
                    else:
                        for v in value.values():yield from visit(v)
                elif isinstance(value,list):
                    for v in value:yield from visit(v)
            wanted={f['img'] for k in entries for tr in visit(effects['skills'][k]) for f in tr['frames'] if f['img']}
            if job=='atgunner':
                wanted.update(f['img'] for tr in visit(normal_cfg['projectiles']) for f in tr['frames'] if f['img'])
            selected=set(); choices=[]; missing_images=[]
            for img in sorted(wanted):
                candidates=image_index.get(img,[])
                canonical='sprite_'+posixpath.dirname(img).removeprefix('sprite/').replace('/','_')+'.npk'
                picked=next((v for v in candidates if v[0].name.lower()==canonical),None)
                if picked is None and job=='atswordman':
                    picked=next((v for v in candidates if v[0].name==patch_name),None)
                if picked is None and candidates:
                    variants={}
                    for p,off,size in candidates:
                        with p.open('rb') as f:f.seek(off);variants[p]=hashlib.sha256(f.read(size)).hexdigest()
                    if len(set(variants.values()))!=1:raise ValueError('同名IMG冲突需明确选择 '+img+' '+str(variants))
                    picked=min(candidates,key=lambda v:v[0].stat().st_size)
                if picked is None:missing_images.append(img);continue
                pack,off,size=picked;selected.add(pack)
                with pack.open('rb') as f:f.seek(off);digest=hashlib.sha256(f.read(size)).hexdigest()
                choices.append({'img':img,'npk':pack.name,'sha256':digest})
            sounds=set()
            def event(ident,weight=1.0,seen=()):
                if ident in seen:raise ValueError('循环声音 '+ident)
                e=by_id[ident]
                if e.tag=='RANDOM':
                    return [v for child in e for v in (event(child.get('TAG'),weight*float(child.get('PROB',1)),seen+(ident,)) if child.get('TAG') else [{'silent':True,'file':'','channel':'voice','weight':weight*float(child.get('PROB',1))}])]
                path=e.get('FILE').replace('\\','/').lower()
                pack=client/'SoundPacks'/(posixpath.dirname(path).replace('/','_')+'.npk')
                if not pack.is_file():raise ValueError('缺少声音包 '+str(pack))
                sounds.add(pack)
                return [{'file':posixpath.basename(path),'channel':'sfx' if '/effect/' in path or '/weapon/' in path else 'voice','weight':weight,'npk':pack.name}]
            for ident in sorted(sound_ids):audio_text=importer.replace_field(audio_text,['events'],ident,event(ident))
            names=config.get('img_packs',{}).get(role,[]).copy()
            for pack in sorted(selected):
                if pack.name not in names:names.append(pack.name)
            config_text=importer.replace_field(config_text,['img_packs'],role,names)
            for name,clip in clips.items():role_text=importer.replace_field(role_text,['anim_clips'],name,clip)
            for path,entry in entries.items():skill_text=importer.replace_field(skill_text,[],path,entry)
            # 用户授权按上一轮基础候选启用即时普攻取消；不启用驭剑术/体术互取消。
            cancel_slugs = (['liftslash','darkslash','gorecross','siryun','guard','snakeshadow','atexecution','chainslash']
                            if job == 'atswordman' else ['aerialknee','liftshot','windmill','fastknee','punisher','aerialgatling','gatling','backstep'])
            cancel_groups = [v for k,v in sections('clientonly/cancelskilllist.co')
                             if k == 'character job' and v[0] == ('[creator mage]' if job == 'atswordman' else '[at gunner]')]
            source_indices = {n['skill_key']:n['index'] for n in tree['common']+tree['pages']['sp']['jobs']['0']['nodes']}
            normal_cancels = []
            for slug in cancel_slugs:
                path = f'skill/{job}/{slug}.skl'
                index = source_indices[path]
                if len(cancel_groups) != 5 or not all(index in v[2:] for v in cancel_groups):
                    raise ValueError('基础取消名单不一致 '+path)
                skill_text=importer.replace_field(skill_text,[path],'cancel_normal_attack',True)
                skill_text=importer.replace_field(skill_text,[path],'cancel_evidence',{
                    'source':'clientonly/cancelskilllist.co','index':index,
                    'authorization':'2026-10-24用户授权按基础候选接入即时普攻取消；精确原机帧窗口尚未采样，不启用技能互取消。'})
                normal_cancels.append({'skill':path,'index':index})
            previous_missing=set(effects.get('missing_source_animations',[]))
            previous_missing.discard('character/gunner/effect/animation/punishershoot.ani')
            effects['missing_source_animations']=sorted(previous_missing|missing)
            effects['unresolved_basic_image_templates']=[{'ani':p,'img':img} for p,img in sorted(unresolved_templates)]
            effects['basic_audio_ids']=sorted(sound_ids)
            manifest={'client_root':str(client),'source_pvf_sha256':hashlib.sha256((client/'Script.pvf').read_bytes()).hexdigest(),
                      'source_executable_sha256':hashlib.sha256((client/'DNF.exe').read_bytes()).hexdigest(),
                      'audio_xml_sha256':hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(),
                      'files_sha256':hashes,'skills':list(entries),'body_aliases':list(clips),'audio_ids':sorted(sound_ids),
                      'images':choices,'missing_source_animations':sorted(missing),'missing_source_imgs':missing_images,
                      'unresolved_image_templates':[{'ani':p,'img':img} for p,img in sorted(unresolved_templates)],
                      'scope':'两角色基础主动/条件表现；RX78另启地面寻敌/自爆AI及原爆炸盒。其余独立弹体仍为表现，既有身体原盒许可保留；不启抓取/被动/增益数值，不冒称完整原状态机。',
                      'code_evidence':{'gunner_subweapon':'86解密代码bf6081..bf625b按女性标志构造ATFront/UpRapid1/2；c1828f..c182cf为FG_GATTLING，c186d1..c1872c为FG_FGUN/FIRE；c25a66..c25f74区分银弹/跃翔/远古/空中射击/浮空铲音。',
                                       'swordman':'本manifest内逐条SQR哈希对应身体分支/接段/对象帧；只选普通版，未接魔剑/魔人或TP强化。',
                                       'limitations':'buff通用光效、女鬼通用BUFF喊声按audio.xml语义选取（未做原机触发采样）；投掷/抓取预览、重火器输入为工程控制；格林按c04287 G_MACHINEGUNA派发原GROUP，RX78按MOB参数接地面寻敌/原爆炸盒，未还原完整原机AI或伤害公式。'},
                      'packages':[{'source':str(p),'project':f'res://main/player/{role}/npk/'+p.name,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in sorted(selected|sounds)]}
            if normal_attack:
                manifest['normal_attack'] = normal_attack
            manifest['normal_attack_cancels'] = normal_cancels
            pending.update({role_path:role_text,skill_path:skill_text,effect_path:json.dumps(effects,ensure_ascii=False,indent=1)+'\n',
                            folder/'native_basic_presentation.manifest.json':json.dumps(manifest,ensure_ascii=False,indent=2)+'\n'})
            if args.write:
                for pack in selected|sounds:
                    target=folder/'npk'/pack.name
                    if target.exists() and hashlib.sha256(target.read_bytes()).digest()!=hashlib.sha256(pack.read_bytes()).digest():raise ValueError('既有包不同，拒绝覆盖 '+str(target))
                    if not target.exists():shutil.copy2(pack,target)
            print(role,'new skills',len(entries),'body clips',len(clips),'tracks',sum(1 for k in entries for _ in visit(effects['skills'][k])),
                  'sounds',len(sound_ids),'packs',len(selected|sounds),'missing ANI',sorted(missing),'missing IMG',missing_images)
    finally:
        archive.file.close()
    pending.update({audio_path:audio_text,config_path:config_text})
    if args.write:
        for path,text in pending.items():
            data=text.encode('utf8')
            if path.exists() and path.read_bytes().startswith(b'\xef\xbb\xbf'):data=b'\xef\xbb\xbf'+data
            if not path.exists() or path.read_bytes()!=data:path.write_bytes(data)
