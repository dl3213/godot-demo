"""神迹新生阿修罗地下城数据。由 repair-male-job-effects 调用，仅读指定客户端。"""
import hashlib


def build_asura(archive, effects, hashes, api):
    fx = 'character/swordman/effect/animation/'
    prefix = 'skill/swordman/'
    obj = 'passiveobject/script_sqr_nut_qq506807329/swordman/'

    def read(path):
        raw = archive.read(path)
        hashes[path] = hashlib.sha256(raw).hexdigest()
        return raw

    def sections(slug):
        return archive.sections(read(prefix + slug + '.skl'), 'cp950')

    def first(data, name):
        return next(v for k, v in data if k == name)

    def rows(data, width):
        values = first(data, 'level info')
        if values[0] != width or (len(values) - 1) % width:
            raise ValueError('阿修罗地下城等级表列数变化')
        return [values[i:i+width] for i in range(1, len(values), width)]

    def tracks(path):
        return [dict(t, object_space=True) for t in api['RepairMaleJobEffectsTool'].read_tracks(
            archive, path, hashes=hashes)]

    aura = sections('dotarea')
    tp = sections('dotareaex')
    changes = first(tp, 'special level up')
    if [changes[i:i+3] for i in (0, 4, 8)] != [[-1, 0, '%'], [-1, 4, '+'], [-1, 5, '+']]:
        raise ValueError('杀意波动 TP 列变化')
    mind = sections('mindflash')
    thunder = sections('forceofthunderer')
    read('sqr/character/swordman/forceofthunderer/ap_forceofthunderer.nut')
    read('sqr/common_object/share_obj/swordman/setcustomdata.nut')
    lightning = obj + 'animation/forceofthunderer/lightningpower_eff_a.ani'
    attack = obj + 'attackinfo/forceofthunder.atk'
    read(attack)
    frames = api['ParseAniTool'].parse_ani(read(lightning))[1]
    skill = prefix + 'dotarea.skl'
    effects['skills'][skill] = dict(
        source=dict(path=skill, sha256=hashes[skill]), batch='native_buff',
        evidence='地下城等级表与24370子类250。光圈相位与减攻刷新时长为工程映射。',
        effect_mapping='source_asura_aura', animations={'basic_throw1': []},
        aura=dict(cast_ms=first(aura, 'casting time')[0], row=rows(aura, 6)[0],
                  tp_max=first(tp, 'growtype maximum level')[4], tp=changes[3::4],
                  pulse=tracks(fx+'dotareaquake.ani'), damage=tracks(fx+'dotareadamage.ani'),
                  mind=rows(mind, 4), stacks=first(mind, 'static data')[0],
                  head=tracks(fx+'mindflashhead.ani'), thunder=rows(thunder, 4),
                  clock=first(thunder, 'static data'), shock=tracks('common/activestatus/animation/lightning.ani'),
                  bolt=dict(source_ani=lightning, ground_anchored=True, attack_origin_y=-47,
                            independent=True, tracks=tracks(lightning), attacks=[dict(source=attack)],
                            frames=[dict(delay=f['delay'], attack_box=f['attack_box']) for f in frames])))

    base = 'passiveobject/character/swordman/'
    spin = sections('wavespinarea')
    extra = sections('wavespinareaex')
    spin_key = prefix + 'wavespinarea.skl'
    node = effects['skills'][spin_key]
    info = dict(archive.sections(read(base + 'wavespinarea.obj'), 'cp950'))
    bead = base + info['basic motion'][0].lower()
    motions = [base + name.lower() for name in info['etc motion']]
    atks = [base + info[name][0].lower() for name in ('attack info', 'etc attack info')]

    def attack(path, atk):
        read(atk)
        raw_frames = api['ParseAniTool'].parse_ani(read(path))[1]
        return dict(source_ani=path, independent=True, ground_anchored=True,
                    tracks=tracks(path), attacks=[dict(source=atk)],
                    frames=[dict(delay=f['delay'] or 1, attack_box=f['attack_box']) for f in raw_frames])

    ball = attack(bead, atks[0])
    for name in motions[:2]:
        ball['tracks'].extend(tracks(name))
    # 角色图层以原始动作分组。hold 是受控对象标记，不把它贴在施法者身上。
    folder = fx + 'wavespinarea/'
    timing = first(spin, 'static data')
    circle = []
    for name in ('circle', 'circleback', 'circlefront'):
        for track in tracks(folder + name + '.ani'):
            track.update(world=True, loop=True, lifetime_ms=timing[0],
                         layer=10000 if name == 'circlefront' else -10)
            circle.append(track)
    create = tracks(folder + 'create.ani')
    for track in create:
        track['world'] = True
    # 道场阵纹是四象限，前后层各半幅。原 ANI 在这些层把镜像副本标在 flip_type。
    # 同一条爆炸轨道内，前三帧收缩四分图、余帧整图。只扩展该招，不改公共渲染器。
    def mirrored(source):
        result = []
        for track in source:
            masks = {0}
            for frame in track['frames']:
                masks.update(i for i in range(4) if i & frame['flip'] == i)
            for mask in sorted(masks):
                frames = []
                for frame in track['frames']:
                    x, y = frame['rate']
                    frame = dict(frame, flip=0, rate=[-x if mask & 1 else x, -y if mask & 2 else y])
                    if mask:
                        frame['sounds'] = []
                    frames.append(frame)
                for raw, frame in zip(track['frames'], frames):
                    if mask & raw['flip'] != mask:
                        frame['img'] = ''
                result.append(dict(track, frames=frames))
        return result

    circle = mirrored(circle)
    create = mirrored(create)
    # 道场实测为蓝色绕行、紫红收缩、橙红爆炸。爆炸取同技能独立 Bomb1..3 的攻击与 ALS。
    bombs = [attack(base+'animation/wavespinareabomb%d.ani' % i, atks[1]) for i in (1, 2, 3)]
    for bomb in bombs:
        bomb['tracks'] = mirrored(bomb['tracks'])
    node['animations'] = {'wavespinareabomb': circle + create}
    node['effect_mapping'] = 'source_wavespinarea'
    node['controlled_timing_evidence'] = '道场一印与三印，起阵约500ms、周期约900ms。轨迹、连按加速及向二维投影为工程映射。'
    node['spin'] = dict(cast_ms=first(spin, 'casting time')[0], static=timing,
                        count=len(circle), row=rows(spin, 2)[0], tp_max=first(extra, 'growtype maximum level')[4],
                        tp=first(extra, 'special level up')[3::4], bead=ball,
                        hot=[t for name in motions[2:] for t in tracks(name)],
                        bombs=bombs)

    def passive_object(slug):
        cfg = dict(archive.sections(read(base + slug + '.obj'), 'cp950'))
        result = attack(base + cfg['basic motion'][0].lower(), base + cfg['attack info'][0].lower())
        for extra_ani in cfg.get('etc motion', []):
            result['tracks'].extend(tracks(base + extra_ani.lower()))
        return result

    swirl = sections('standalonewave')
    sw_tp = sections('standalonewaveex')
    ability = effects['skills'][prefix + 'standalonewave.skl']
    obj_data = passive_object('standalonewave')
    obj_data['attack_origin_y'] = 0
    ability.update(effect_mapping='source_standalonewave',
                   controlled_timing_evidence='无双波原始冲击波，吸附轨迹和强弱切换时点为工程映射。',
                   vortex=dict(wave=obj_data, row=rows(swirl, 4)[0], static=first(swirl, 'static data'),
                               tp=first(sw_tp, 'special level up')[15], tp_max=first(sw_tp, 'growtype maximum level')[4]))
    # 爆炸本体由原生对象接管。去掉原来挂在身体上的同段替代层。
    tracks_by_body = ability['animations']
    for body, group in tracks_by_body.items():
        tracks_by_body[body] = [t for t in group if not t['ani'].endswith('/blast2.ani')]

    d = effects['skills'][prefix + 'releasewave.skl']
    blast = passive_object('releasewave')
    burst = sections('releasewave')
    burst_tp = sections('releasewaveex')
    blast.update(fixed_damage=rows(burst, 1)[0][0], attack_origin_y=-47,
                 tp=first(burst_tp, 'special level up')[3], tp_max=first(burst_tp, 'growtype maximum level')[4])
    burst_fx = base + 'animation/releasewave/releasewave_eff_'
    # 道场只出现紫色鬼神 A。底层 ALS 还挂有互斥的蓝色 B，不能同时叠在人物身上。
    blast['tracks'] = [track for part in ('bot_00', 'bot_01', 'ghost_a', 'top')
                       for track in tracks(burst_fx + part + '.ani') if '_ghost_b_' not in track['ani']]
    mark = effects['skills'][prefix + 'wavemark.skl']
    script = read('sqr/ui/cutscene/buff_function.nut')
    banner = 'etc/ultimateskillani/sword_asura_neo_buff.ani'
    if banner.encode() not in script.split(b'skillIndex == 47)', 1)[1][:140]:
        raise ValueError('天帝增益立绘映射已变更')
    mark['cutin'] = tracks(banner)
    mark['animations'] = {'basic_throw1': tracks(fx + 'wavemark/cast.ani')}
    for track in mark['animations']['basic_throw1']:
        track['object_space'] = False
    for track in mark['cutin']:
        track.update(layer=-10, start_ms=90)
    mark['cutin_evidence'] = 'buff_function.nut 47，人物x与视口顶边，底层。起点为工程映射。'
    for track in blast['tracks']:
        track['world'] = True
    d.update(effect_mapping='source_releasewave', animations={'basic_throw1': blast.pop('tracks')},
             burst=blast, controlled_timing_evidence='地下城 ReleaseWave.obj。道场首张约175ms已经命中，具体起点为工程映射。')

    g = effects['skills'][prefix + 'grandwave.skl']
    info = sections('grandwave')
    charged = sections('grandwavecharge')
    sword_tp = sections('grandwaveex')
    read('sqr/character/swordman/attack/grandwave.nut')
    projectile = dict(normal=passive_object('grandwave'), charged=passive_object('grandwavefullcharge'),
                      row=rows(info, 2)[0], interval_ms=first(info, 'static data')[0],
                      charge=first(charged, 'static data'), extra=rows(charged, 1)[0][0],
                      tp=first(sword_tp, 'special level up')[3], tp_max=first(sword_tp, 'growtype maximum level')[4])
    for name in ('normal', 'charged'):
        obj_data = projectile[name]
        obj_data['attack_origin_y'] = -47
        for layer in obj_data['tracks']:
            layer['loop'] = True
    charge_fx = [track for name in ('oncharge1', 'oncharge2', 'fullcharge1', 'fullcharge2')
                 for track in tracks(fx + 'grandwave' + name + '.ani')]
    for track in charge_fx:
        track['object_space'] = False
        track['world'] = True
    g.update(effect_mapping='source_grandwave', animations={'wave': charge_fx}, projectile=projectile,
             controlled_timing_evidence='修罗邪光斩按地下城表蓄气加印。实机剑气近身滞留后加速，速度曲线和起点为工程映射。')

    orb_info = sections('reflectguard')
    orb_tp = sections('reflectguardex')
    projectile = passive_object('reflectguardbead')
    finish = dict(archive.sections(read(base + 'reflectguardexplosion.obj'), 'cp950'))
    from posixpath import normpath
    explosion = attack(normpath(base + finish['basic motion'][0].lower()), base + finish['attack info'][0].lower())
    flight, ending = [], []
    for layer in projectile['tracks']:
        if 'eg-ball-end' in layer['ani']:
            ending.extend(mirrored([layer]))
        else:
            layer['loop'] = True
            flight.append(layer)
    projectile['tracks'] = flight
    explosion['tracks'].extend(ending)
    node = effects['skills'][prefix + 'reflectguard.skl']
    cast = []
    for name, start in (('charge', 0), ('chargeup', 220), ('slash', 340)):
        for layer in tracks(fx + 'reflectguard/' + name + '.ani'):
            layer.update(start_ms=start + layer['start_ms'], object_space=False)
            if name in ('charge', 'chargeup'):
                # 道场蓄气圈中心在胸前。原坐标以附着点为中心，SLASH 则以脚下为中心。
                layer['offset'] = [0, -56]
            cast.append(layer)
    node.update(effect_mapping='source_reflectguard', animations={'reflectguard': cast},
                controlled_timing_evidence='鬼印珠原 OBJ 攻击、末段 ALS 和中性爆炸。出手点、减速与贴附时钟按道场映射。',
                orb=dict(row=rows(orb_info, 9)[0], static=first(orb_info, 'static data'),
                         tp=first(orb_tp, 'special level up')[3], tp_max=first(orb_tp, 'growtype maximum level')[4],
                         flight=projectile, explosion=explosion))

    # 四种波动剑都使用 Wave 的 65534 出手帧。只取地下城首个 level info。
    import struct
    table = read('passiveobject/passiveobject.lst')
    def lookup(number):
        index = next(v for _, k, _, v in struct.iter_unpack('<BiBi', table[2:]) if k == number)
        start, end = struct.unpack_from('<II', archive.strings, 4 * index + 4)
        return 'passiveobject/' + archive.strings[start+4:end+4].decode().lower()

    def wave(slug, width):
        info = sections(slug)
        skill = effects['skills'][prefix + slug + '.skl']
        data = dict(row=rows(info, width)[0], static=first(info, 'static data'),
                    cast_ms=first(info, 'casting time')[0], send_frame=send)
        if not slug.endswith('ex'):
            tp = sections(slug + 'exp')
            data.update(tp=first(tp, 'special level up')[3::4], tp_max=first(tp, 'growtype maximum level')[4])
        skill.update(element=data, effect_mapping='source_' + slug,
                     controlled_timing_evidence='Wave 65534。极冰按24328/125，爆炎按flame.act。普通冰距、极炎分层位置、非帧音效时点和异常状态折算为工程映射。')
        return data

    body = api['ParseAniTool'].parse_ani(read('character/swordman/animation/wave.ani'))[1]
    send = next(i for i, frame in enumerate(body) if 65534 in frame['flags'])
    frost = wave('icewave', 7)
    frost['columns'] = [passive_object('icewave%d' % i) for i in range(1, 7)]
    script = read('sqr/character/swordman/wave/wave.nut')
    cut = read('sqr/character/swordman/wave/po_wavecut.nut')
    controller = dict(archive.sections(read(lookup(24328)), 'cp950'))
    if (b'sq_SendCreatePassiveObjectPacket(24328, 0, 75, 1, 0)' not in script or
            b'local maxT = 3000' not in script or b'currentT >= 10' not in cut or
            not controller['etc attack info'][103].lower().endswith('/icewaveex.atk')):
        raise ValueError('极冰脚本或攻击索引发生变化')
    ice = wave('icewaveex', 8)
    ice.update(advance_px=75, depth_px=15, step_ms=10, duration=3000, hold_ms=2000, height=37,
               column=attack('passiveobject/zrr_skill/newswordman/animation/icewave.ani',
                             base + 'attackinfo/icewaveex.atk'),
               layers=[tracks(base+'animation/icewaveex/%d.ani' % i) for i in range(1, 7)],
               shatter=passive_object('icewaveexiceexplosion'))
    ice['shatter']['tracks'].extend(tracks(base+'animation/icewaveexiceexplosionparticle2.ani'))
    for layer in ice['shatter']['tracks'][1:]:
        for frame in layer['frames']:
            frame['rate'] = [2 * x for x in frame['rate']]

    fire = wave('firewave', 2)
    cfg = dict(archive.sections(read(base+'firewavebig.obj'), 'cp950'))
    act = archive.sections(read(base + cfg['basic action'][0].lower()), 'cp950')
    poses = [v for k, v in act if k == 'POS']
    indices = [v[0] for k, v in act if k == 'INDEX']
    if len(set(indices)) != 1 or [v[0] for k, v in act if k == 'FRAME'] != [0, 1, 2]:
        raise ValueError('爆炎 flame.act 触发序列改变')
    effect = dict(archive.sections(read(lookup(indices[0])), 'cp950'))
    flame = attack(base + first(act, 'BASE ANI')[0][3:].lower(), base + cfg['attack info'][0].lower())
    flame['tracks'] = []
    for index, offset in enumerate(poses):
        tick = sum(f['delay'] for f in flame['frames'][:index])
        for track in tracks(base + effect['basic motion'][0].lower()):
            x, y = track.get('offset', [0, 0])
            track.update(offset=[x+offset[0], y+offset[1]-offset[2]], start_ms=tick+track['start_ms'])
            flame['tracks'].append(track)
    flame['pulse_by_frame'] = True
    fire['flame'] = flame

    inferno = wave('firewaveex', 11)
    front = passive_object('firewavebigex')
    field = dict(archive.sections(read(base + 'firewavebigsubex.obj'), 'cp950'))
    atk = base + field['attack info'][0].lower()
    parts = [base + name.lower() for name in field['etc motion']]
    zone = attack(parts[-1], atk)
    zone['frames'] = [dict(delay=inferno['static'][1], attack_box=zone['frames'][0]['attack_box'])]
    zone['tracks'] = [dict(t, loop=True, lifetime_ms=inferno['static'][1]) for p in parts[3:8] for t in tracks(p)]
    zone['hit_interval_ms'] = inferno['static'][2]
    last = attack(base + field['basic motion'][0].lower(), atk)
    for p in parts[:3] + parts[8:9]:
        last['tracks'].extend(tracks(p))
    inferno.update(front=front, zone=zone, last=last, burn=tracks('common/activestatus/animation/activestatus_burndamage_effect.ani'))

    # 邪光波动阵在20021创建后解除角色控制。hold两层不含盒，原生终爆单独有盒。
    shock = sections('shockwavearea')
    logic = read('sqr/character/swordman/shockwavearea/shockwavearea.nut')
    if b'getCollisionObjectIndex() == 20021' not in logic or lookup(20021) != base+'shockwavearea.obj':
        raise ValueError('邪光波动阵控制脚本改变')
    info = dict(archive.sections(read(lookup(20021)), 'cp950'))
    holds = tracks(base + info['basic motion'][0].lower())
    loop = tracks(base + info['etc motion'][0].lower())
    timing = first(shock, 'static data')
    for t in loop:
        t.update(start_ms=425, lifetime_ms=timing[1]-425, loop=True)
    hit = base + info['attack info'][0].lower()
    read(hit)
    explosion = attack(base+info['etc motion'][1].lower(), base+info['etc attack info'][0].lower())
    center = attack('character/swordman/animation/shockwaveareasmash.ani', 'character/swordman/attackinfo/shockwavearea.atk')
    center['tracks'] = []
    node = effects['skills'][prefix+'shockwavearea.skl']
    node.pop('weapon_audio', None)
    node.update(effect_mapping='source_shockwavearea', controlled_timing_evidence='生成20021后收招。环形范围二维投影、声音触发相位与均分七击是工程映射。',
                frame_audio={'shockwaveareacast':[dict(id='SM_JAKYEOL_WAVE_01', frame=0),dict(id='JAKYEOL_SWING', frame=1)],
                             'shockwaveareasmash':[dict(id='SM_JAKYEOL_WAVE_02', frame=0),dict(id='JAKYEOL_LAND', frame=0)]},
                field=dict(row=rows(shock, 5)[0], static=timing, cast_ms=first(shock, 'casting time')[0],
                           smash=center, area=tracks(fx+'shockwavearea/area.ani'), hold=holds + loop, attack=hit, last=explosion))

    # 24370：校验共享对象索引并保留原始类路径，避免把技能同名角色光层当成攻击对象。
    shared = dict(archive.sections(read(lookup(24370)), 'cp950'))
    for script in ('else', 'setstate', 'procappend', 'onendcurrentani'):
        read('sqr/common_object/share_obj/swordman/'+script+'.nut')

    def motion(index):
        return obj + shared['etc motion'][index].lower()

    def feedback(index):
        path = obj + shared['etc attack info'][index].lower()
        read(path)
        return path

    def thunder_skill(name, width):
        slug = 'swordman_' + name
        table = sections(slug)
        node = effects['skills'][prefix + slug + '.skl']
        node.update(effect_mapping='source_'+name, thunder=dict(row=rows(table, width)[0]))
        for filename in (name, 'ap_'+name):
            read('sqr/character/swordman/'+name+'/'+filename+'.nut')
        return node['thunder']

    net = thunder_skill('indaramang', 8)
    folder = fx + 'indaramang/'
    body = api['ParseAniTool'].parse_ani(read('character/swordman/animation/indaramang.ani'))[1]
    net.update(frame=next(i for i, f in enumerate(body) if 1 in f['flags']),
               forward=300, reach=[300, 90, 50], ball_height=90, exp_height=130,
               attack=feedback(27), last=attack(motion(41), feedback(28)),
               area=tracks(folder+'attack_wave.ani'), opening=tracks(folder+'start_electric_ball_start.ani'),
               ball=tracks(folder+'loop_electric_ball.ani'), ring=tracks(folder+'loop_electric_wave.ani'))

    cloud = thunder_skill('vajra', 14)
    folder = obj+'animation/vajra/'
    cloud.update(height=350, forward=165, move_ms=1000, seek_ms=30, volley=3, shot_ms=200,
                 storm_ms=100, spawn=tracks(motion(69)), follow=tracks(motion(70)),
                 flashes=[tracks(folder+'vajra_maincloud_eff_'+k+'.ani') for k in 'ab'],
                 leave=tracks(motion(71)), shards=[attack(motion(i), feedback(29)) for i in (42, 43, 44)],
                 drop=tracks(folder+'vajra_drop_bot_lightning.ani')+tracks(folder+'vajra_bullet_finish.ani'),
                 crack=attack(motion(45), feedback(30)), lance=attack(motion(46), feedback(31)),
                 blast=attack(motion(47), feedback(32)))
    node = effects['skills'][prefix+'swordman_vajra.skl']
    node['animations'] = {'vajracast': tracks(fx+'vajra/vajra_start_06_hand_lightning_b.ani'), 'vajrafinish': []}
    for name in 'abcdef':
        path = fx+'vajra/vajra_start_eff_'+name+'.ani'
        # 由被动对象而非人物产生的落雷不与初始举手叠放。
        read(path)
    for track in node['animations']['vajracast']:
        track['object_space'] = False
    node['frame_audio'] = {'vajracast': [dict(id='SM_VAJRA',frame=0),dict(id='VAJRA_CLOUD',frame=0)]}
    node['controlled_timing_evidence'] = 'vajra.nut 和 24370/243。按地下城表发射，首次寻敌与二维落地相位属于工程映射。'

    god = thunder_skill('lightninggod', 9)
    read('sqr/ui/cutscene/cutin_function.nut')
    god['cutin'] = tracks('common/cutscene/swordman_indaratian.ani')
    god['forward'] = 350
    god['columns'] = [tracks(motion(i)) for i in range(54, 58)]
    # SETSTATE 11 与 ELSE 事件1、2。顺序为锚点、落下批次、回收次序。
    god['order'] = [[-225,70,1,3], [-320,0,2,4], [0,-100,2,6], [315,0,2,0],
                    [-225,-70,3,5], [225,70,3,1], [225,-70,4,7], [0,100,5,2]]
    folder = obj + 'animation/lightninggod/'
    hit = dict(independent=True, ground_anchored=True, attack_origin_y=-47,
               frames=[], tracks=[], attacks=[dict(source=feedback(i)) for i in range(33,37)])
    # 11/13 按子对象完成时刻换段，不用单次循环长度。合并连续的吸附阶段，保留同一命中账本。
    god['starts'] = []
    tick = 0
    for part, index in enumerate([0,1,1,1,2,3]):
        god['starts'].append(tick)
        path = motion(48+part)
        raw = api['ParseAniTool'].parse_ani(read(path))[1]
        total = sum(f['delay'] for f in raw)
        duration = {1:5*120+290, 3:8*100+490+300-980}.get(part, total)
        left = duration
        while left > 0:
            for frame in raw:
                dt = min(left, frame['delay'])
                hit['frames'].append(dict(delay=dt, attack_box=frame['attack_box'], attack_index=index))
                left -= dt
                if not left:
                    break
        floor = 'lightning_create/%d/floor/%d_magic.ani' % (part+1,part+1) if part < 4 else (
            'lightning_create/5/floor/floor_magic.ani' if part == 4 else 'lightning_exp/floor/floor_magic.ani')
        for file in (path, folder+floor):
            for t in tracks(file):
                if part in (1,3):
                    t.update(loop=True, lifetime_ms=max(1,duration-t['start_ms']))
                if file != path:
                    t['layer'] = -10
                t['start_ms'] += tick
                hit['tracks'].append(t)
        tick += duration
    hit['life_ms'] = max([tick]+[t['start_ms']+sum(f['delay'] for f in t['frames']) for t in hit['tracks']])
    hit['pull'] = dict(duration_ms=god['starts'][4], radius=360, step_px=2)
    hit['hit_reset_ms'] = list(range(god['starts'][1]+120,god['starts'][4]+70,120))
    god['main'] = hit
    node = effects['skills'][prefix+'swordman_lightninggod.skl']
    node['frame_audio'] = {'lightninggod': [dict(id='SM_LIGHTNINGGOD_CAST',frame=0)]}
    node['controlled_timing_evidence'] = '24370/244 状态10至15。子剑按事件批次生成、按序号吸收。立绘位置、吸附与二维投影为工程映射。'

    eye = sections('waveeye')
    node = effects['skills'][prefix+'waveeye.skl']
    folder = base+'animation/waveeye_light/'
    body = 'character/swordman/'
    for slug in ('waveeye', 'waveeyeclaw', 'waveeyespear', 'waveeyewheel'):
        read(base+slug+'.obj')
    info = node['eye'] = dict(row=rows(eye, 14)[0], cast_ms=first(eye,'casting time')[0],
                              static=first(eye,'static data'), stages=[])
    node['weapon_audio'] = {}
    node['animations'] = dict(waveeyecast=[], waveeyestart=[])
    node['controlled_timing_evidence'] = '地下城首级表、原始三刀及四类对象。道场 S/A/Q 与 X 连击观察，坐标、时序、刺轮接触间隔及终结镜头为工程映射。'
    for i in range(1,4):
        name = 'waveeyeattack'+str(i)
        path = body+'attackinfo/'+name+'.atk'
        read(path)
        node['animations'][name] = [dict(t,object_space=False) for t in tracks(fx+'waveeye/attack'+str(i)+'.ani')]
        info['stages'].append(dict(animation=name, attack_info=dict(source=path), damage_pct=info['row'][i+1]))
    info['cutin'] = tracks('etc/ultimateskillani/ghost_asura.ani')
    info['circle'] = []
    for i in (1,2):
        track = tracks(fx+'waveeye/aurarange'+str(i)+'.ani')[0]
        hold = track['frames'][-1].copy()
        hold.update(delay=info['row'][13],rate=[1.68,1.68] if i==1 else [0.56,0.56])
        hold['rgba'] = [255,255,255,138]
        track['frames'] = [hold]
        track['layer'] = -10
        hold['flip'] = 3
        info['circle'].extend(mirrored([track]))
    for name in ('claw','spear','wing'):
        motion = 'waveeye'+name
        read(body+'animation/'+motion+'.ani')
    wing = info['wing'] = attack(body+'animation/waveeyewing.ani',body+'attackinfo/waveeyewing.atk')
    wing['tracks'] = tracks(fx+'waveeye/wing1.ani') + tracks(fx+'waveeye/wing2.ani')
    wing['life_ms'] = 601
    for name, atk in [('claw1','claw'),('claw2','clawfinal'),('spearattack','spear'),
                      ('wheelloop','wheelstay'),('finishhit','')]:
        info[name] = attack(folder+name+'.ani',base+'attackinfo/waveeye'+atk+'.atk')
    for name in ('wheelappear','wheelspark','spearappear','spearflash','finisheye1','finisheye2',
                 'finisheyehorror1','finisheyehorror2','finisheyelight','finishglassbreak','finishglass1','finishglass2'):
        info[name] = tracks(folder+name+'.ani')
    moving = base+'attackinfo/waveeyewheelmove.atk'
    read(moving)
    info['wheel_move'] = moving
