"""从当前神迹新生原ATK/CHR导出命中反馈；不改伤害、盒、角色属性或未知R系数。"""
import argparse
import hashlib
import json
import posixpath
import struct
import re
import shutil
import xml.etree.ElementTree as ET
from pathlib import Path
from import_zig import ATTACKS as ZIG_ATTACKS

# 剑魂控制器使用的独立对象与延迟命中。两套目录下的同名 ATK 不互相替代。
SWORDSOUL_OBJECT_ATTACKS = tuple(
    'passiveobject/' + folder + '/swordman/attackinfo/' + slug + '.atk'
    for folder, slugs in (
        ('character', 'bluntmasterysub chargecrashsub flowmindtwobluntsub illusionslashsub illusionslashwave '
                      'stateoflimitillusionslashwave momentaryslashwave momentaryslashexwave'),
        ('script_sqr_nut_qq506807329', 'flashcutcut flashcutdelayattack flashcutdelayattackfinish '
                      'swordofmind swordofmindexp swordofmindthirdphase illusionslashsub meteorsword '
                      'meteorswordsub stateoflimitmeteorsword stateoflimitmeteorswordshockwave '
                      'stateoflimitswordlasteffect stateoflimitswordwave stateoflimitspin stateoflimitshadow '
                      'weaponcomboheavywind weaponshortswordsub'),
    )
    for slug in slugs.split()
)


ASURA_OBJECT_ATTACKS = (
    *('character/swordman/attackinfo/waveeye'+n+'.atk' for n in ('attack1','attack2','attack3','wing')),
    *('passiveobject/character/swordman/attackinfo/waveeye'+n+'.atk' for n in ('','claw','clawfinal','spear','wheelstay','wheelmove')),
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/lightninggod.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/lightninggodattract.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/lightninggodpushsword.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/lightninggodexp.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/vajrasmallsword.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/vajrasmallswordfinishbreak.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/vajracloud.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/vajracloudfinish.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/indaramang.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/indaramangline.atk',
    'character/swordman/attackinfo/shockwavearea.atk',
    'passiveobject/character/swordman/attackinfo/shockwavearea.atk',
    'passiveobject/character/swordman/attackinfo/shockwaveareaexplosion.atk',
    'passiveobject/character/swordman/attackinfo/icewave.atk',
    'passiveobject/character/swordman/attackinfo/icewaveex.atk',
    'passiveobject/character/swordman/attackinfo/icewaveexiceexplosion.atk',
    'passiveobject/character/swordman/attackinfo/firewavebig.atk',
    'passiveobject/character/swordman/attackinfo/firewavebigex.atk',
    'passiveobject/character/swordman/attackinfo/firewavebigsubex.atk',
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/forceofthunder.atk',
    'passiveobject/character/swordman/attackinfo/wavespinarea.atk',
    'passiveobject/character/swordman/attackinfo/releasewave.atk',
    'passiveobject/character/swordman/attackinfo/standalonewave.atk',
    'passiveobject/character/swordman/attackinfo/reflectguardbead.atk',
    'passiveobject/character/swordman/attackinfo/reflectguardexplosion.atk',
    'passiveobject/character/swordman/attackinfo/grandwave.atk',
    'passiveobject/character/swordman/attackinfo/grandwavefullcharge.atk',
    'passiveobject/character/swordman/attackinfo/wavespinareabomb.atk',
)

SOULBENDER_OBJECT_ATTACKS = ZIG_ATTACKS + tuple(
    'passiveobject/character/swordman/attackinfo/' + name + '.atk'
    for name in ('tombstone', 'tombstoneex', 'tombstoneexexplosion', 'ghoststepslash',
                 'kallashadowair', 'kallashadowland', 'kallafire', 'blachefirst', 'blachefinal',
                 'saya', 'sayaexice', 'epidemicrasa', 'epidemicrasacreater')
) + tuple(
    'character/swordman/attackinfo/' + name + '.atk'
    for name in ('spiritattack1', 'spiritattack2', 'spiritattack3', 'spiritattack4',
                 'spiritdashattack', 'ghoststepslash', 'ghostsidewind', 'kallafinish1', 'kallafinish2', 'kallafinish3',
                 'triplestab', 'triplestabfinish', 'slashofhell', 'darkflameslash_atk1',
                 'darkflameslash_atk2', 'darkflameslash_atk3', 'darkflameslash_finish')
) + tuple(
    'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/' + name + '.atk'
    for name in ('slashofboomexp', 'bladephantomghostattack', 'bladephantomslash', 'bladephantomfinish',
                 'slashofhell', 'slashofhellreturn')
)

BERSERKER_OBJECT_ATTACKS = tuple(
    'passiveobject/character/swordman/attackinfo/' + name + '.atk'
    for name in ('bloodswordexplosion', 'outragebreakfloor', 'outragebreakbloodexp',
                 'blastblood', 'blastbloodsub', 'blastbloodpresub',
                 'blastbloodex', 'blastbloodsubex', 'blastbloodpresubex', 'grabblastblood', 'grabblastbloodex',
                 'hellbenterfinish', 'hellbenterfinishfinal')
) + ('character/swordman/attackinfo/hellbenterfinish.atk',
     'character/swordman/attackinfo/bloodsnatch.atk',
     'character/swordman/attackinfo/fatalblood1hit.atk', 'character/swordman/attackinfo/fatalblood2hit.atk',
     'character/swordman/attackinfo/fatalblood3hit.atk', 'character/swordman/attackinfo/fatalblood4hit.atk',
     'character/swordman/attackinfo/bloodrivenchargehit.atk',
     'character/swordman/attackinfo/bloodrivenmultihit.atk',
     'character/swordman/attackinfo/grabblastblood.atk', 'character/swordman/attackinfo/grabblastbloodex.atk') + tuple(
          'passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/' + name + '.atk'
          for name in ('bloodboomfinish', 'bloodrivenexplosion', 'rage_atk1', 'ragelooplast', 'bloodsnatch', 'bloodyrave',
                       'bloodmarbleextract', 'bloodmarblechunkbase', 'bloodmarblethrowattack', 'bloodmarbleexplosion'))

def read_attack_feedback(archive, path):
    """读取单个原ATK反馈；供专项导入复用，保持PvE/枚举解析唯一口径。"""
    hashes = {}
    def raw(path):
        data = archive.read(path)
        hashes[path] = hashlib.sha256(data).hexdigest()
        return data

    def tokens(path):
        data = raw(path)
        out = []
        for offset in range(2, len(data)-4, 5):
            kind = data[offset]
            value = struct.unpack_from('<f' if kind == 4 else '<i', data, offset+1)[0]
            if kind in (5, 6, 7, 8):
                lo, hi = struct.unpack_from('<II', archive.strings, 4+4*value)
                value = archive.strings[4+lo:4+hi].decode('cp950')
            out.append((kind, value))
        return out

    attacks = {}

    def attack(path):
        if path in attacks:
            return path
        ts = tokens(path)
        # ATK的枚举也可用kind5；不能用通用sections把[blow]/[blood]拆成字段。
        record = {'source': path, 'hitstop_ms': -1, 'damager_rate': -1.0,
                  'hit_material': '', 'blood': '', 'audio_override': False, 'hit_audio': '',
                  'attack_type': '', 'attack_direction': '[hit horizon]', 'attack_direction_explicit': False, 'elements': []}
        # 原ATK构造12ad66a: f4=1(水平)，f8=5(继承材质)。缺方向不是“无法判断”。
        modes = []
        for i, (kind, value) in enumerate(ts):
            if kind != 5:
                continue
            if value in ['[pvp]', '[dungeon]', '[death tower]', '[warroom]']:
                modes.append(value[1:-1]); continue
            if value.startswith('[/') and modes and value[2:-1] == modes[-1]:
                modes.pop(); continue
            if any(m != 'dungeon' for m in modes):
                continue
            if value == '[hit info]':
                values = [v for _, v in ts[i+1:i+5]]
                # 轮回剑收尾等原 ATK 用两个空字符串表示未指定顿帧。沿用缺省值，保留材质与血效。
                if values[2:] == ["", ""] and [kind for kind, _ in ts[i+3:i+5]] == [7, 7]:
                    values[2:] = [-1, -1.0]
                # 瞬斩初击等 ATK 的整毫秒数以浮点 1.0 保存，不截断非整数值。
                if len(values) == 4 and isinstance(values[2], float) and values[2].is_integer():
                    values[2] = int(values[2])
                # 血气之刃爆炸保留原始 0.5；HitFeedback 的整毫秒转换仅在运行时进行。
                if len(values) != 4 or not isinstance(values[2], (float, int)) or not isinstance(values[3], (float, int)):
                    raise ValueError('hit info格式异常: '+path)
                record.update(hit_material=values[0], blood=values[1], hitstop_ms=values[2], damager_rate=values[3])
            elif value == '[hit wav]':
                record.update(audio_override=True, hit_audio=ts[i+1][1])
            elif value in ('[push aside]', '[lift up]') and (path in SWORDSOUL_OBJECT_ATTACKS + BERSERKER_OBJECT_ATTACKS + SOULBENDER_OBJECT_ATTACKS + ASURA_OBJECT_ATTACKS
                    or path.startswith('character/swordman/attackinfo/weaponcombo')):
                raw_value = ts[i+1][1]
                if not isinstance(raw_value, (float, int)):
                    raise ValueError('独立对象击退数据异常: ' + path)
                record['push_aside' if value == '[push aside]' else 'lift_up'] = raw_value
            elif value in ['[attack type]', '[attack direction]']:
                record['attack_type' if value == '[attack type]' else 'attack_direction'] = ts[i+1][1]
                if value == '[attack direction]': record['attack_direction_explicit'] = True
            elif value == '[elemental property]':
                elements = []
                for _, item in ts[i+1:]:
                    if item not in ['[no element]', '[fire element]', '[water element]', '[dark element]', '[light element]']:
                        break
                    elements.append(item)
                record['elements'] = elements
            elif value == '[force hit stun time]':
                # 留作证据；完整受击硬直消费者未闭环，不自动当计时覆盖值。
                record['force_hit_stun_ms_source'] = ts[i+1][1]
        record['source_sha256'] = hashes[path]
        attacks[path] = record
        return path

    attack(path)
    return attacks[path]


def run(argv, api):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--client-root', required=True)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args(argv)
    client = Path(args.client_root).resolve()
    if client != Path('C:/Workspace/game/神迹新生/客户端20260316/DNF').resolve():
        raise ValueError('仅允许当前神迹新生源')
    project = Path(api['PROJ_ROOT'])
    archive = api['ImportChrAttributesTool'].Archive(client / 'Script.pvf')
    hashes = {}

    def raw(path):
        data = archive.read(path)
        hashes[path] = hashlib.sha256(data).hexdigest()
        return data

    attacks = {}

    def attack(path):
        if path not in attacks:
            attacks[path] = read_attack_feedback(archive, path)
            hashes[path] = attacks[path]["source_sha256"]
        return path

    try:
        roles = {}
        for role, chr_path in api['ImportChrAttributesTool'].CHARS.items():
            sections = archive.sections(raw(chr_path), 'cp950')
            fields = dict(sections)
            directory = posixpath.dirname(chr_path)
            resolve = lambda p: posixpath.normpath(posixpath.join(directory, p)).lower()
            profiles = next(v for k, v in sections if k == 'weapon hit info')
            if len(profiles) != 36:
                raise ValueError('武器hit info行数异常')
            names = ['ssword', 'katana', 'club', 'hsword', 'unknown', 'beamsword'] if role != 'Gunner_female' else ['revolver', 'automatic', 'musket', 'hcannon', 'bowgun', 'unknown']
            weapons = {name: {'material': profiles[i*6], 'blood': profiles[i*6+1],
                              'hitstop_ms': profiles[i*6+2], 'damager_rate': profiles[i*6+3]}
                       for i, name in enumerate(names) if name != 'unknown'}
            aliases = {f'Attack{i+1}': attack(resolve(p)) for i, p in enumerate(fields.get('attack info', []))}
            for alias, tag in [('JumpAttack', 'jumpattack info'), ('DashAttack', 'dashattack info')]:
                aliases[alias] = attack(resolve(fields[tag][0]))
            # 只绑定有确定原攻击定义的身体；其它旧转职技能保持原工程反馈，不按名字猜ATK。
            extra = {
                'GhostKnight_male': {'Up_Attack': 'upperslash', 'upperslashafter': 'upperslashafter',
                    'flowmindoneadd': 'flowmindoneadd',
                    'basic_hardattack': 'hardattack', 'basic_dashattackmultihit': 'dashattackmultihit',
                    'basic_tripleslash1': 'tripleslash1', 'basic_tripleslash2': 'tripleslash2', 'basic_tripleslash3': 'tripleslash3',
                    'basic_moonlightslash1': 'moonlightslash1', 'basic_moonlightslash2': 'moonlightslash2',
                    'basic_hopsmash': 'hopsmash', 'basic_jumpattack': 'jumpattack', 'basic_dashattack': 'dashattack'},
                'GhostKnight_female': {'liftslash': 'liftslash'},
                'Gunner_female': {'aerialknee': 'aerialknee', 'windmillroll': 'windmill', 'fastknee': 'fastknee'},
            }[role]
            attack_dir = 'atattackinfo' if role != 'GhostKnight_male' else 'attackinfo'
            registered = {resolve(p) for p in fields.get('etc attack info', []) if p}
            for alias, slug in extra.items():
                path = f'{directory}/{attack_dir}/{slug}.atk'
                if path not in registered and path not in aliases.values():
                    raise ValueError('未注册攻击定义: '+path)
                aliases[alias] = attack(path)
            if role == 'GhostKnight_male':
                # 暴怒狂斩末刀走角色自身的第 89 项，前五刀才是 24370 独立对象。
                rage = raw('sqr/character/swordman/rage/rage.nut').decode('ascii', errors='replace')
                if not re.search(r'(?m)^\s*obj\.sq_SetCurrentAttackInfo\(89\)', rage):
                    raise ValueError('暴怒狂斩收招攻击索引已变')
                aliases['rageendbody_body'] = attack(resolve(fields['etc attack info'][89]))
            if role == 'GhostKnight_female':
                # 以活动SQR的sq_SetCurrentAttackInfo索引为准，不能按同名ATK猜。
                native_bindings = {
                    'darkslash': {'basic_darkslash1':6, 'basic_darkslash2':7},
                    'gorecross': {'basic_gorecross':8, 'basic_gorecross_finish':9},
                    'mountaincrash': {'basic_mountaincrash':11},
                    'snakeshadow': {'basic_snakeshadow_side_body':0, 'basic_snakeshadow_up_body':0, 'basic_snakeshadow_down_body':14},
                    'chainslash': {'basic_chainslash01_body':0, 'basic_chainslash02_body':0, 'basic_chainslash03_body':0},
                    'spinslash': {'basic_spinslash':15, 'basic_spinslash2':16},
                }
                for slug, bindings in native_bindings.items():
                    script_path = f'sqr/character/atswordman/{slug}/{slug}.nut'
                    script = raw(script_path).decode('ascii', errors='replace') # 仅核ASCII调用/索引，保原文件哈希。
                    indices = {int(v) for v in re.findall(r'sq_SetCurrentAttackInfo\((\d+)\)',script)}
                    for alias, index in bindings.items():
                        if index not in indices: raise ValueError('SQR原索引已变: '+alias)
                        aliases[alias] = attack(resolve(fields['etc attack info'][index]))
            body = json.loads((project/'main/player'/role/(role+'.json')).read_text(encoding='utf-8-sig'))
            roles[role] = {'chr': chr_path, 'weapons': weapons, 'aliases': aliases,
                           'normal_hit_groups': body.get('native_normal_presentation', {}).get('hit_groups', {}),
                           'non_damaging_or_unmapped_body_aliases': sorted(alias for alias, clip in body['anim_clips'].items()
                               if clip.get('native_basic_collision', {}).get('enabled') and alias not in aliases),
                           'binding_limits': 'Extra aliases use previously investigated base-state bindings; no guessed same-name ATK for unmapped skills.'}
        # 原OBJ明确引用的ATK，按原列表保留索引，不由动画名猜。
        objects = {}
        male = json.loads((project/'main/player/GhostKnight_male/native_basic_object_collisions.json').read_text(encoding='utf-8-sig'))
        for key, definition in male['objects'].items():
            objects[key] = [attack(a['source']) for a in definition.get('attacks', [])]
        for slug in ['vaneslashupper', 'vaneslashsmash']:
            attack('character/swordman/attackinfo/'+slug+'.atk')
        for path in SWORDSOUL_OBJECT_ATTACKS + BERSERKER_OBJECT_ATTACKS + SOULBENDER_OBJECT_ATTACKS + ASURA_OBJECT_ATTACKS:
            attack(path)
        # 女枪普通弹和已接重火器/机器人：只导原OBJ引用，运行绑定由具体控制器显式选择。
        gunner = json.loads((project/'main/player/Gunner_female/Gunner_female.json').read_text(encoding='utf-8-sig'))
        normal = gunner.get('native_normal_attack', {})
        bullet_objects = {}
        def collect(value):
            if isinstance(value, dict):
                for k, v in value.items():
                    if k in ['object', 'obj', 'obj_path', 'source_object'] and isinstance(v, str) and v.lower().endswith('.obj'):
                        bullet_objects[v.lower()] = True
                    collect(v)
            elif isinstance(value, list):
                for v in value: collect(v)
        collect(normal)
        for path in sorted(bullet_objects):
            refs = []
            for tag, values in archive.sections(raw(path), 'cp950'):
                if tag in ['attack info', 'etc attack info']:
                    refs += [attack(posixpath.normpath(posixpath.join(posixpath.dirname(path), p)).lower()) for p in values if p]
            objects[path] = refs
        goblin = json.loads((project/'main/enemy/Goblin/native_goblin.json').read_text(encoding='utf-8-sig'))
        enemies = {}
        for role, definition in goblin['roles'].items():
            mob = definition['source'] if 'source' in definition else definition.get('mob', '')
            if not mob: continue
            refs = []
            for tag, values in archive.sections(raw(mob), 'cp950'):
                if tag == 'attack info': refs += [attack(posixpath.normpath(posixpath.join(posixpath.dirname(mob), p)).lower()) for p in values if p]
            enemies[role] = refs
        stone_path = 'passiveobject/monster/goblin/attackinfo/throwstone.atk'
        attack(stone_path)
        objects['goblin_stone'] = [stone_path]
        roles['Gunner_female']['bullet_hit_groups'] = {k:v['string'][5:7] for k,v in normal.get('defaults', {}).items()}
        audio_index = {e.get('ID'):e for e in ET.parse(client/'audio.xml').getroot().iter() if e.get('ID')}
        packages = {}
        def audio(ident, weight=1.0, trail=()):
            if ident in trail: raise ValueError('声音循环: '+ident)
            node = audio_index[ident]
            if node.tag == 'RANDOM':
                return [e for child in node for e in (audio(child.get('TAG'), weight*float(child.get('PROB', 1)), trail+(ident,))
                    if child.get('TAG') else [{'silent':True, 'file':'', 'channel':'sfx', 'weight':weight*float(child.get('PROB',1))}])]
            if not node.get('FILE'): raise ValueError('未支持的命中声音组: '+ident)
            path = node.get('FILE').replace('\\','/').lower()
            pack = posixpath.dirname(path).replace('/','_')+'.npk'
            packages[pack] = client/'SoundPacks'/pack
            return [{'file':posixpath.basename(path), 'npk':pack, 'channel':'sfx', 'weight':weight}]
        ids = {a['hit_audio'] for a in attacks.values() if a['hit_audio']}
        ids.update(('P_BLOODR_FIRE', 'BLOODRIVEN_EXP', 'BLOODYR_BLACKHOLE_LOOP', 'P_BLOODEXP'))
        ids.update(('BLOODMARBLE_ATK', 'BLOODMARBLE_EXP', 'BLOODMARBLE_ABSOLB'))
        ids.update(('EXTREME_OVERKILL_BLOOD', 'EXTREME_OVERKILL_BLOOD_RISE', 'EXTREME_OVERKILL_BLOOD_LOOP',
                    'EXTREME_OVERKILL_BLOOD_FIN'))
        for config in roles.values():
            for v in config['normal_hit_groups'].values(): ids.update(v if isinstance(v,list) else [v])
        for v in roles['Gunner_female']['bullet_hit_groups'].values(): ids.update(v)
        ids.discard('')
        events = {ident:audio(ident) for ident in sorted(ids)}
        # 资源预热显式列出；不把首次命中变为读包/解码热路径。
        for config in roles.values(): config['audio_ids'] = sorted(ids)
        audio_path = project/'config/dnf_audio_map.json'
        audio_text = audio_path.read_text(encoding='utf-8-sig')
        for ident, event in events.items(): audio_text = api['ImportChrAttributesTool'].replace_field(audio_text, ['events'], ident, event)
        package_records = []
        for name, source in sorted(packages.items()):
            digest = hashlib.sha256(source.read_bytes()).hexdigest()
            for role in roles:
                target = project/'main/player'/role/'npk'/name
                if target.exists() and hashlib.sha256(target.read_bytes()).hexdigest() != digest: raise ValueError('异源声音包: '+str(target))
                if args.write and not target.exists(): shutil.copy2(source,target)
            package_records.append({'name':name, 'sha256':digest})
        output = {'version': 1, 'source_client': str(client), 'source_pvf_sha256': hashlib.sha256((client/'Script.pvf').read_bytes()).hexdigest(),
                  'roles': roles, 'attacks': attacks, 'objects': objects, 'enemies': enemies, 'source_files_sha256': hashes,
                  'audio_xml_sha256': hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(), 'audio_packages': package_records,
                  'policy': {'hitstop': 'resolved raw ATK/weapon milliseconds; R scaling remains disabled until coefficient initialization is verified',
                             'reaction': 'hitstun/invulnerability/repeat-hit ledger unchanged; not inferred from hitstop',
                             'unmapped': 'retain legacy feedback explicitly; no ATK guessed from similar names',
                             'geometry': 'current 2D overlap center; not full native XYZ intersection'}}
        path = project/'config/dnf_hit_feedback.json'
        data = (json.dumps(output, ensure_ascii=False, indent=2)+'\n').encode('utf-8')
        if args.write and (not path.exists() or path.read_bytes() != data): path.write_bytes(data)
        audio_bytes = audio_text.encode('utf-8')
        if audio_path.read_bytes().startswith(b'\xef\xbb\xbf'): audio_bytes = b'\xef\xbb\xbf'+audio_bytes
        if args.write and audio_path.read_bytes() != audio_bytes: audio_path.write_bytes(audio_bytes)
        print('HIT FEEDBACK IMPORT', 'write=', args.write, 'attacks=', len(attacks), 'aliases=', {k:len(v['aliases']) for k,v in roles.items()}, 'objects=', len(objects), 'enemies=', enemies)
    finally:
        archive.file.close()
