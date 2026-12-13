"""鬼泣法阵与防护。仅取首份地下城等级表，复用特效修复入口及源文件指纹。"""
import hashlib


def build_ghost_fields(effects, read, sections, tracks, first, frames):
    obj = 'passiveobject/character/swordman/'
    fx = 'character/swordman/effect/animation/'
    status = 'common/activestatus/animation/'

    key = 'skill/swordman/ghost/hero.skl'
    folder = 'sqr/character/swordman/hero/'
    code = read(folder+'hero.nut')
    for suffix in ('hero_kazan','hero_saya','hero_hermen','poistion'):
        read(folder+'ap_'+suffix+'.nut')
    names = ['ghostkhazan_b', 'ghostsaya_b', 'ghostbremen_b', 'rasa_c']
    order = ['khazan', 'saya', 'bremen', 'epidemicrasa']
    summons = {}
    for name, slug, idx in zip(names, order, (20011, 20012, 20013, 20040)):
        path = 'character/swordman/animation/ani_als/necromantic/ghost/descentsoul_end_'+name+'.ani'
        if path.encode() not in code or ('getMyPassiveObject(%d,0)' % idx).encode() not in code:
            raise ValueError('鬼神诏令的降灵映射变化')
        summons[slug] = tracks(path)
    hero = sections(key)
    values = first(hero, 'level info')
    if values[0] != 14:
        raise ValueError('鬼神诏令等级表变化')
    row = values[1:15]
    effects['skills'][key] = dict(batch='native_buff', effect_mapping='source_hero',
        source=dict(pvf=key, sha256=hashlib.sha256(read(key)).hexdigest()),
        evidence='hero.nut 先消耗场上第一个鬼神，无阵时默认为卡赞。普戾蒙追击物件 12275 在现行 LST 无记录。',
        animations=dict(basic_throw1=[], basic_throw2=[]),
        hero=dict(duration_ms=first(hero,'static data')[0], order=order, summons=summons, attack=row[0],
                  water=row[2], freeze=row[3:6], bleeding=row[6:10], poison=row[10:14], missing=[12275]))

    def motions(name):
        raw = dict(sections(obj + name + '.obj'))
        return [obj + v.lower() for v in raw.get('basic motion', []) + raw['etc motion']]

    def attack(name):
        path = obj + first(sections(obj + name + '.obj'), 'attack info')[0].lower()
        read(path)
        return path

    def duration(seq):
        return sum(f['delay'] for f in seq[0]['frames'])

    for name, width, voice in [('saya', 5, 'SM_GHOST_SAYA'), ('sayaex', 9, 'SM_GHOST_SAYA'),
                               ('epidemicrasa', 20, 'SM_RASA'), ('bremen', 3, 'SM_GHOST_BREMEN'),
                               ('darktoleranceup', 3, ''), ('keiga', 6, 'SM_KEIGA')]:
        key = 'skill/swordman/' + name + '.skl'
        skill = sections(key)
        info = first(skill, 'level info')
        if info[0] != width:
            raise ValueError('鬼神地下城等级表列数变化：' + key)
        row, st = info[1:width+1], first(skill, 'static data')
        field = dict(kind=name, cast_ms=first(skill, 'casting time')[0])
        effects['skills'].setdefault(key, {}).update(
            source=dict(pvf=key, sha256=hashlib.sha256(read(key)).hexdigest()),
            batch='native_objects', effect_mapping='source_ghost_field', field=field,
            animations={'basic_throw1': [], 'basic_throw2': []},
            frame_audio={'basic_throw1': [dict(frame=0, id=voice)] if voice else []},
            evidence='原 OBJ/ANI、地下城等级一。阵心、渐显、结晶轨迹、小鬼追踪和释放音时点按道场工程映射。')
        if name == 'keiga':
            field.update(physical_pct=row[0], magic_pct=row[1], dodge_permil=row[2],
                         duration_ms=row[3], hits=row[4], bonus=row[5]/100)
            for phase in ('appear', 'loop', 'break', 'disappear'):
                field[phase] = [t for i in range(1, 5)
                                for t in tracks(fx + 'keiga/' + phase + str(i) + '.ani', 9999 if i <= 2 else 10000)]
            field['appear_ms'] = duration(field['appear'])
            continue
        if name == 'darktoleranceup':
            field.update(radius=st[0], duration_ms=row[0], resistance=row[1], reduction=row[2],
                         moon=[t for part in ('floor', 'under', 'upper', 'eff_under', 'eff_upper')
                               for t in tracks(fx + 'mooncurtain_' + part + '.ani',
                                               10000 if 'upper' in part else 9999)])
            continue
        rasa = name == 'epidemicrasa'
        paths = motions(name + 'creater' if rasa else name)
        if rasa:
            paths = paths[-2:] + paths[:-2]
        a, b, c, d, stay, fade = paths
        field.update(radius=st[6 if rasa else 1], duration_ms=row[0 if rasa else 1],
                     forward=122, ghost=tracks(a, 9999) + tracks(b, 9999),
                     appear=tracks(c, 9998) + tracks(d, 9998), stay=tracks(stay, 9998), fade=tracks(fade, 9998))
        field.update(appear_ms=duration(field['appear']), fade_ms=duration(field['fade']))
        tp = dict(saya='sayaexp', bremen='bremenex', epidemicrasa='epidemicrasaex').get(name)
        if tp:
            data = sections('skill/swordman/' + tp + '.skl')
            change = first(data, 'special level up')
            expected = {'saya': [-1, 1, '%'], 'bremen': [-1, 2, '%'], 'epidemicrasa': [8, 8, '+']}
            if change[:3] != expected[name]:
                raise ValueError('鬼神 TP 字段变化：' + tp)
            field.update(tp=tp, tp_max=first(data, 'growtype maximum level')[2], tp_value=change[3])
        if name == 'bremen':
            field.update(resistance=row[0], magic_def=row[2], physical_def=first(data, 'level info')[4],
                         interval_ms=250, sound='GHOST_BREMEN')
        elif rasa:
            paths = motions(name)
            for i, phase in enumerate(('startup', 'walk', 'grab', 'attached')):
                field[phase] = tracks(paths[i*2]) + tracks(paths[i*2+1])
            field['contact'] = [dict(delay=f['delay'], attack_box=f['attack_box']) for f in frames(paths[2])]
            field.update(interval_ms=st[1], max_ghosts=st[7], per_target=st[8],
                         attach_ms=row[19], slow_pct=row[2], physical_def=row[3], recovery=row[4],
                         startup_ms=duration(field['startup']), grab_ms=duration(field['grab']),
                         atk=attack(name), creator_atk=attack(name+'creater'), ailments=[])
            for kind, index, ani in [('poison', 6, 'poisonparticle1'), ('blind', 10, 'blind1'), ('bleeding', 15, 'bleeding')]:
                field['ailments'].append(dict(kind=kind, chance=row[index], level=row[index+1],
                    ms=row[index+2], power=row[index+3], tracks=tracks(status+ani+'.ani')))
        else:
            field.update(multiplier=row[0]/100, interval_ms=st[3], chance=row[2], level=row[3],
                         freeze_ms=row[4], atk=attack(name), sound='GHOST_SAYA',
                         freeze=[tracks(status+'freeze'+part+'.ani') for part in ('1','2','3','die')])
            if name == 'sayaex':
                ice = motions('sayaexice')
                field.update(count=row[5], ice_multiplier=row[6]/100, ice_interval_ms=row[7],
                             seek_radius=row[8], ice_atk=attack('sayaexice'),
                             ready=tracks(ice[0]), start=tracks(ice[1]), fly=tracks(ice[2]), end=tracks(ice[3]))
                field['start_ms'] = duration(field['start'])
                # 共用普通萨亚的阵圈，ALS 中独立的冰晶背景和光点已有自己的坐标。
                for seq in ('appear', 'stay', 'fade'):
                    for track in field[seq]:
                        for frame in track['frames']:
                            if frame['img'].endswith('/summonarea.img'):
                                # NativeSkillEffects 会整体缩放原点与裁剪坐标，不能再乘一次 pos。
                                frame['rate'] = [x * field['radius'] / 250 for x in frame['rate']]
