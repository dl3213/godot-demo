"""86哥布林原生动作/属性/攻击对象；默认只预览，不覆盖项目适配配置。"""
import argparse,hashlib,json,shutil,xml.etree.ElementTree as ET
from pathlib import Path

def run(argv,api):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root',required=True)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args(argv)
    client=Path(args.client_root).resolve()
    if client!=Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():raise ValueError('仅允许86幻境来源')
    archive=api['ImportChrAttributesTool'].Archive(client/'Script.pvf')
    records={}
    def sections(path):
        raw=archive.read(path)
        records[path]=hashlib.sha256(raw).hexdigest()
        return archive.sections(raw,'cp950')
    def ani(path):
        raw=archive.read(path);records[path]=hashlib.sha256(raw).hexdigest()
        images,frames=api['ParseAniTool'].parse_ani(raw)
        return {'path':path,'images':images,'frames':frames}
    root=Path(api['PROJ_ROOT']);out=root/'main/enemy/Goblin/native_goblin.json'
    data={'version':1,'source_client':str(client),'roles':{},'sources':records}
    try:
        for role,slug,folder in [('melee','goblin','animation_goblin2'),('thrower','goblinthrower','animation_thrower')]:
            mob='monster/goblin/'+slug+'.mob';ss=sections(mob);fields=dict(ss)
            motions={name:ani(f'monster/goblin/{folder}/{file}.ani') for name,file in
                [('idle','stay'),('alert','sit'),('walk','move'),('attack','throw' if role=='thrower' else 'attack1'),('damage','damage1'),('damage2','damage2'),('death','down'),('overturn','overturn')]}
            data['roles'][role]={'mob':mob,'fields':fields,'motions':motions}
        data['melee_attack']=sections('monster/goblin/attackinfo/attack1.atk')
        data['stone']={'particle':dict(sections('monster/goblin/particle/throwstone.ptl')),
            'object':dict(sections('passiveobject/monster/goblin/throwstone.obj')),
            'motion':ani('passiveobject/monster/goblin/animation/throwstone.ani'),
            'attack':sections('passiveobject/monster/goblin/attackinfo/throwstone.atk'),
            'destroy':dict(sections('passiveobject/monster/goblin/particle/throwstonedestroy.ptl'))}
        data['equipment']={name:sections('equipment/monster/goblin/'+name+'.equ') for name in ['tcc2','acc2','hcc3','gcc1']}
        # 运行时适配与源数据分列；不把这些参数标为PVF字段。
        defaults={'walk_straight':[143,114],'walk_diagonal':[119,100],
            'think_ms':1000,'destination_ms':1000,'wander_radius':150,
            'alert_ms':500,'damage_stun_ms':300,'death_control_hold_ms':1,
            'collision_origin':[0,-24],
            'limits':'Movement coefficients: 86 native actor basis and 2026-10-25 live goblin sample; default bonuses remain zero. Brain periods from 835910; bounded wander distribution, alert/stun and collision projection retain explicit project adaptation. No native HP/difficulty/damage/drop formula enabled.'}
        old=json.loads(out.read_text(encoding='utf-8-sig')) if out.exists() else {}
        data['controller']={**defaults,**old.get('controller',{})}
        ids=['R_GOBLIN_TALK','R_GOBLIN_DMG','R_GOBLIN_DIE','THROW_STONE','STAFF_HIT']
        xml=ET.parse(client/'audio.xml').getroot();nodes={n.get('ID'):n for n in xml.iter() if n.get('ID')}
        data['audio']={}
        for ident in ids:
            node=nodes[ident];items=list(node) if node.tag=='RANDOM' else [node];events=[]
            for item in items:
                leaf=nodes[item.get('TAG')] if item.get('TAG') else item
                file=leaf.get('FILE','').replace('\\','/').lower()
                pack='sounds_mon_act1.npk' if file.startswith('sounds/mon/act1/') else 'sounds_effect.npk'
                if not file.startswith(('sounds/mon/act1/','sounds/effect/')):raise ValueError(file)
                events.append({'file':Path(file).name,'npk':pack,'weight':float(item.get('PROB','100')),
                    'loop_delay':float(leaf.get('LOOP_DELAY','0')),'loop_range':float(leaf.get('LOOP_DELAY_RANGE','0'))})
            data['audio'][ident]=events
        packs=[client/'ImagePacks2'/p for p in ['sprite_monster_goblin.NPK','sprite_monster_goblin_event.NPK','sprite_monster_goblin_equipment.NPK','sprite_monster_goblin_passiveobject.NPK']]
        packs += [client/'SoundPacks/sounds_mon_act1.npk',client/'SoundPacks/sounds_effect.npk']
        data['packages']=[{'name':p.name,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in packs]
        data['code_evidence']={'brain_defaults':'8f9d4d/129a4bd ->835910 sets think/destination 1000ms; sample scripts are not attached to IDs1/2',
            'motion_sample':'2026-10-25 exact86 read-only 2713 snapshots: basis143/114/119/100, raw300, effective330 =>47.19 straightX and39.27/33 diagonal, animation330 walking/400 attack. Conditional1.1/0.97 not made defaults.'}
        if args.write:
            dest=root/'main/enemy/Goblin/npk';dest.mkdir(exist_ok=True)
            for pack in packs:
                target=dest/pack.name
                if target.exists() and hashlib.sha256(target.read_bytes()).digest()!=hashlib.sha256(pack.read_bytes()).digest():raise ValueError('拒绝覆盖异源包 '+str(target))
                if not target.exists():shutil.copy2(pack,target)
            out.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
        print('GOBLIN: 2 MOB,16 native motions, PTL/OBJ/ATK,4 EQU,5 audio groups; write=',args.write)
    finally:archive.file.close()
