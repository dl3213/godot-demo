"""固定86：原公共命中ANI/NPK与已取证镜头参数；不造伤害或通用震屏。"""
import argparse
import hashlib
import json
import shutil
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
    if hashlib.sha256((client/'DNF.exe').read_bytes()).hexdigest() != 'babc6f4dd16b43f2b7f5af6d625383e2a9df5c2a0f98a5c0b4e8655193aebe15':
        raise ValueError('原程序已变化，须重新核对命中选材和镜头代码证据')
    project = Path(api['PROJ_ROOT'])
    archive = api['ImportChrAttributesTool'].Archive(client/'Script.pvf')
    sha = lambda b: hashlib.sha256(b).hexdigest()
    base = 'common/hiteffect/animation/'
    names = [f'{kind}{size}{variant}.ani' for kind, variants in [('slash', ['1','2','3']), ('knock', [''])]
             for size in ['small', 'large'] for variant in variants]
    names += ['elementalhiteffect/'+element+'_'+layer+'.ani'
              for element, layers in [('none',['normal']),('fire',['bg','normal']),('water',['bg','glow','normal']),
                                     ('dark',['bg','glow','normal']),('light',['bg','normal'])] for layer in layers]
    # 普通血溅ANI是独立层；只对明确的有机训练哥布林启用，沙包不流血。
    names += ['splashbloodlarge.ani']+[f'splashbloodsmall{i}.ani' for i in [1,2,3]]
    gunner_clips = {f'gunner/{name}.ani':f'character/gunner/effect/animation/hiteffect/{name}.ani'
                   for name in ['updefault','downdefault','normalbowgun']}
    packs = [client/'ImagePacks2'/n for n in ['sprite_common_hiteffect.NPK', 'sprite_common_hiteffect_elementalhiteffect.NPK',
                                           'sprite_character_gunner_effect_shooteffect.NPK','sprite_character_gunner_effect_hiteffect.NPK']]
    key = (b'puchikon@neople dungeon and fighter '+b'DNF'*100)[:256]
    index = {}
    for pack in packs:
        with pack.open('rb') as f:
            if f.read(16) != b'NeoplePack_Bill\0': raise ValueError('无效NPK')
            for _ in range(struct.unpack('<I', f.read(4))[0]):
                off, size = struct.unpack('<II',f.read(8))
                name = bytes(x^y for x,y in zip(f.read(256),key)).split(b'\0')[0].decode('cp949').lower()
                if name in index: raise ValueError('指定公共包内重复IMG: '+name)
                index[name] = (pack,off,size)
    try:
        clips, hashes, imgs = {}, {}, {}
        paths = {name:base+name for name in names} | gunner_clips
        for name,path in paths.items():
            raw = archive.read(path); hashes[path] = sha(raw)
            _, frames = api['ParseAniTool'].parse_ani(raw)
            if len(frames) != struct.unpack_from('<H',raw)[0]: raise ValueError('ANI未完整解析 '+path)
            output = []
            for f in frames:
                img = f['path'] if f['path'] != '?' else ''
                if img and img not in imgs:
                    # ANI路径不带sprite/，NPK目录项带sprite/。
                    pack, off, length = index['sprite/'+img]
                    with pack.open('rb') as stream:
                        stream.seek(off); payload = stream.read(length)
                    imgs[img] = {'npk':pack.name, 'sha256':sha(payload)}
                output.append({'img':img, 'index':f['param'], 'pos':[f['x'],f['y']],
                    'rate':[f['rx'],f['ry']], 'delay':f['delay'] if f['delay'] is not None else 100,
                    'rotation':f['rotation'], 'rgba':f['rgba'], 'blend':f['graphic_effect'], 'flip':f['flip_type'],
                    'interpolation':f.get('interpolation',False)})
            clips[name] = {'ani':path, 'frames':output}
        exe = (client/'DNF.exe').read_bytes()
        data = {'version':1,'source_client':str(client),'source_pvf_sha256':sha((client/'Script.pvf').read_bytes()),
            'exe_sha256':sha(exe),'source_files_sha256':hashes,'images':imgs,'clips':clips,
            'packages':[{'name':x.name,'sha256':sha(x.read_bytes())} for x in packs],
            'code_evidence':{
                'material':'870337: ATK+f8 blow=0/cut=1; 7e685c KnockSmall/Large, 7e691f SlashSmall/Large + direction variant',
                'direction':'12ad66a constructor default f4=1/horizon; 12d1192..12d1221: ATK+f4 lift=0/horizon=1/down=2; 87043a flags; slash variants=3/2/1, blood small=1/2/3',
                'elements':'87053d magic(+30=1) without element list adds none_normal; 87061b..87068d fire/water/dark/light flags',
                'spawn':'87055b input BBox center X/Z + victim Y -> 7e6e00; upstream strict intersection semantics not fully proven; project uses existing 2D overlap center',
                'camera':'8e09b0 amplitude X=Y,duration; 8e0ae0 independent integer random [-A,+A] each tick, no decay, clears at duration; latest request replaces',
                'gunner':'abe9b0..abeb06: weapon0/1/2 custom hit UpDefault/DownDefault by direction; ac2b97..ac2cfd: bowgun target impact -> ac0510 NormalBowGun; cannon retains ATK blow',
                'hop':'STATE36 cb4c6b..cb4cee phases 0/1/2 -> 2px100ms / 3px200ms / 5px300ms; current landing hook uses first verified phase only'},
            'camera_events':{'hopsmash_landing':{'amplitude':2,'duration_ms':100,'source':'DNF.exe:00cb4c92..00cb4ca2'}},
            'gunner_normal_hits':{'revolver':{'up':'gunner/updefault.ani','down':'gunner/downdefault.ani','jump':'gunner/downdefault.ani'},
                'automatic':{'up':'gunner/updefault.ani','down':'gunner/downdefault.ani','jump':'gunner/downdefault.ani'},
                'musket':{'up':'gunner/updefault.ani','down':'gunner/downdefault.ani','jump':'gunner/downdefault.ani'},
                'bowgun':{'up':'gunner/normalbowgun.ani','down':'gunner/normalbowgun.ani','jump':'gunner/normalbowgun.ani'}},
            'limits':['2D overlap placement; native full XYZ intersection not reproduced',
                      'No guessed per-hit camera shake, counter/critical or equipment element additions',
                      'Blood overlay only on explicitly tagged organic goblins; native droplet physics/age rules not enabled',
                      'Gunner up/down/jump flags bridge the existing source OBJ/PTL aim branches; bowgun uses a 2D target anchor/flight rotation, not native full XYZ attachment',
                      'Hopsmash initial landing shake only; later native animation timer phases pending exact clock integration']}
        path = project/'config/combat_impact.json'
        # 本导入器只负责崩山击。保留由职业技能脚本和 ANI 标记独立核对的震屏事件。
        if path.exists():
            existing = json.loads(path.read_text('utf-8-sig')).get('camera_events', {})
            data['camera_events'] = {**existing, **data['camera_events']}
        cfg_path = project/'config/skill_asset_source.json'
        cfg_text = cfg_path.read_text('utf-8-sig')
        cfg_text = api['ImportChrAttributesTool'].replace_field(cfg_text,['npk_roots'],'HitFX','res://assets/dnf/combat/npk')
        if args.write:
            dest = project/'assets/dnf/combat/npk'; dest.mkdir(parents=True,exist_ok=True)
            for pack in packs:
                target = dest/pack.name
                if target.exists() and sha(target.read_bytes()) != sha(pack.read_bytes()): raise ValueError('拒绝覆盖异源包')
                if not target.exists(): shutil.copy2(pack,target)
            for path,text in [(path,json.dumps(data,ensure_ascii=False,indent=2)+'\n'),(cfg_path,cfg_text)]:
                payload = text.encode('utf8')
                if path.exists() and path.read_bytes().startswith(b'\xef\xbb\xbf'): payload = b'\xef\xbb\xbf'+payload
                if not path.exists() or path.read_bytes()!=payload: path.write_bytes(payload)
        print('HIT VISUALS IMPORT',len(clips),'ANI',len(imgs),'IMG',len(packs),'NPK write=',args.write)
    finally:
        archive.file.close()
