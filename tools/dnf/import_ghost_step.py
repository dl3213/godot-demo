"""神迹新生鬼影步系列、冥炎卡洛及鬼斩狂怒。共用 repair-male-job-effects 写入门禁。"""
import hashlib


def build_ghost_step(archive, effects, hashes, weapons, api):
    root = 'character/swordman/'
    fx = root + 'effect/animation/'
    obj = 'passiveobject/' + root
    keys = ['skill/swordman/' + n + '.skl' for n in ('ghoststep', 'ghoststepslash', 'ghostsidewind')]
    step, slash, whip = (effects['skills'][key] for key in keys)

    def read(path):
        raw = archive.read(path)
        hashes[path] = hashlib.sha256(raw).hexdigest()
        return raw

    def sections(path):
        return archive.sections(read(path), 'cp950')

    def frames(path):
        return api['ParseAniTool'].parse_ani(read(path))[1]

    def tracks(path, layer=10000):
        return api['RepairMaleJobEffectsTool'].read_tracks(archive, path, layer=layer, hashes=hashes)

    def layers(directory, filenames):
        return [track for name in filenames for track in tracks(fx + directory + '/' + name + '.ani')]

    def first(data, name):
        return next(v for k, v in data if k == name)

    def level(skill, width):
        data = sections(skill)
        values = first(data, 'level info')
        if values[0] != width:
            raise ValueError('地下城等级表列数变更：' + skill)
        tp = sections(skill[:-4] + 'ex.skl')
        return (values[1:1+width], first(data, 'static data'), first(tp, 'growtype maximum level')[2],
                first(tp, 'special level up'))

    row, timing, tp, changes = level(keys[0], 11)
    if changes[0:3] != [-1, 8, '+'] or changes[4:7] != [-1, 9, '+']:
        raise ValueError('鬼影步 TP 字段变化')
    step.update(batch='native_buff', effect_mapping='source_ghoststep',
                evidence='道场持剑举臂后伸手。投影偏移、透明度、出现/消失声起点及冲刺窗口相位为工程映射。',
                animations={'basic_throw1': [], 'basic_throw2': []},
                frame_audio={'basic_throw1': [dict(frame=0, id='SM_GHOSTSTEP')]})
    ghost = step['ghost'] = dict(cast_ms=first(sections(keys[0]), 'casting time')[0], duration_ms=row[0],
                                dash_ms=row[1], move_pct=row[2] / 10, attack_pct=row[10] / 10,
                                startup_ms=timing[0], recovery_ms=timing[1], tp_max=tp,
                                tp_chance=changes[3], tp_invincible_ms=changes[7], stages=[], missing=[])
    for key, names in [('appear', ['appear1', 'appear2']), ('stay', ['stay1', 'stay2']),
                       ('dash', ['ghost1', 'ghost2', 'ghost3']), ('fade', ['disappear1', 'disappear2']),
                       ('dash_end', ['ghostend'])]:
        ghost[key] = layers('ghoststep', names)
        for track in ghost[key]:
            track['layer'] = 9999
            if key in ('stay', 'dash'):
                track['loop'] = True
    declarations = sections(root + 'swordman.chr')
    # 卡洛的原生等级表最后五列顺序同四段普攻及前冲。不能按文件名末位混合不同动作。
    kpath = 'skill/swordman/kalla.skl'
    kalla = effects['skills'][kpath]
    krow, _, ktp, extra = level(kpath, 13)
    if [extra[i:i+3] for i in range(0, 16, 4)] != [[-1, i, '%'] for i in (0, 2, 3, 4)]:
        raise ValueError('卡洛 TP 字段变化')
    fire = dict(sections(obj + 'kallafire.obj'))
    fire_atk = obj + fire['attack info'][0].lower()
    read(fire_atk)
    body_fx = {'basic_throw1': [], 'basic_throw2': [],
               'kallaland': layers('kalla', ['land%d' % i for i in range(1, 5)]),
               'kallaair': layers('kalla', ['air1', 'air2']),
               'kallafinishready': layers('kalla', ['finishready%d' % i for i in range(1, 5)])}
    final_atks = []
    for n in range(1, 4):
        alias = 'kallafinish%d' % n
        body_fx[alias] = layers('kalla', ['finish%d-%d' % (n, j) for j in range(1, 7)])
        final_atks.append(root + 'attackinfo/' + alias + '.atk')
        read(final_atks[-1])
    kalla.update(batch='native_objects', effect_mapping='source_kalla',
                 evidence='道场 Shift 召唤，再按 Shift 自动三斩。逐段按同名 ANI 分层，分身发射时机、步幅和冥炎附着点为工程映射。',
                 animations=body_fx,
                 frame_audio={'basic_throw1': [dict(frame=0, id='SM_KALRA_01')],
                              'kallafinish1': [dict(frame=0, id='SM_KALRA_ATK')],
                              'kallafinish3': [dict(frame=0, id='SM_KALRA_FIN')]},
                 flame=dict(cast_ms=first(sections(kpath), 'casting time')[0], tp_max=ktp, tp_duration=extra[3],
                            tp_damage=extra[7::4], attacks=final_atks, ticks=krow[5], interval_ms=krow[6],
                            shadow_damage=krow[1], fire_damage=krow[7], fire_atk=fire_atk,
                            tracks=tracks(obj + fire['basic motion'][0].lower()) + tracks(obj + fire['etc motion'][0].lower()),
                            burst=layers('kalla', ['exp1','exp2','exp3','exp4','expeffect1','expeffect2'])))
    motions = first(declarations, 'etc motion')
    attacks = first(declarations, 'etc attack info')
    models = {}
    for path in archive.index:
        if path.startswith('equipment/character/swordman/weapon/') and ('/spirit' in path or '/darkflameslash_' in path) and path.endswith('.ani'):
            models.setdefault(tuple(path.split('/')[-2:]), []).append(path)
    clips, weapon_rows = {}, {}
    for index in range(5):
        name = ('attack%d' % (index + 1)) if index < 4 else 'dashattack'
        alias = 'spirit' + name
        path = root + motions[115 + index].lower()
        attack = root + attacks[79 + index].lower()
        if path != root + 'animation/' + alias + '.ani' or attack != root + 'attackinfo/' + alias + '.atk':
            raise ValueError('鬼影步 CHR 索引变更：' + path)
        read(attack)
        body = frames(path)
        seq = [v['param'] for v in body]
        clips[alias] = dict(pvf_path=path, source_sha256=hashes[path], start=min(seq), count=len(body),
                            frames=seq, delay=[f['delay'] for f in body], loop=False, fps=1.0,
                            image_pos=[body[0]['x'], body[0]['y']], image_pos_frames=[[f['x'], f['y']] for f in body],
                            attack_box={str(i): f['attack_box'] for i, f in enumerate(body)},
                            damage_box={str(i): f['damage_box'] for i, f in enumerate(body)},
                            sounds={str(i): [f['sound']] for i, f in enumerate(body) if f['sound']},
                            native_normal_collision=dict(enabled=True, source=path, damage_pct=row[3 + index]))
        for model in weapons['weapon_dir']:
            found = models.get((model, alias + '.ani'), [])
            if len(found) != 1:
                ghost['missing'].append(dict(animation=alias, model=model, candidates=found))
                continue
            source = found[0]
            weapon = frames(source)
            if [v['param'] for v in weapon] != seq:
                ghost['missing'].append(dict(animation=alias, model=model, mismatch=source))
                continue
            weapon_rows[model, alias] = dict(frames={str(i): f['attack_box'] for i, f in enumerate(weapon)},
                                            pvf_path=source, source_sha256=hashes[source],
                                            source_delays=[f['delay'] for f in weapon])
        stage_tracks = layers('ghoststep/attack', [name + 'normal', name + 'dodge'])
        step['animations'][alias] = stage_tracks
        ghost['stages'].append(dict(animation=alias, attack_info=dict(source=attack), kalla_bonus=krow[8+index],
                                    kalla_tracks=stage_tracks[:1] + layers('ghoststep/attack', [name + 'dodgekalla'])))
    row, distance, tp, changes = level(keys[1], 1)
    if changes[:3] != [-1, 0, '%']:
        raise ValueError('鬼影闪 TP 字段变化')
    desc = dict(sections(obj + 'ghoststepslash.obj'))
    path = obj + desc['basic motion'][0].lower()
    hit = obj + desc['attack info'][0].lower()
    finish = root + attacks[21].lower()
    read(hit)
    read(finish)
    sweep = dict(source_ani=path, ground_anchored=True, attack_origin_y=0, contact_only=True, attacks=[dict(source=hit)],
                 tracks=tracks(path) + tracks(obj + desc['add object effect'][0].lower()),
                 frames=[dict(delay=f['delay'], attack_box=f['attack_box']) for f in frames(path)])
    slash.update(batch='native_objects', effect_mapping='source_ghoststepslash',
                 evidence='PVF 角色与独立对象分离。道场 E 实测穿行时接触，约1.6秒后结算。收招和目标绑定时机为工程映射。',
                 animations={'ghoststepslashready': layers('ghoststep', ['slashready1', 'slashready2']),
                             'ghoststepslashmove': layers('ghoststep', ['slashmove1', 'slashmove2']) +
                             layers('ghoststepslash', ['move'])},
                 flash=dict(sweep=sweep, distance=distance[0], damage_pct=row[0], tp_max=tp,
                            tp_damage=changes[3], finish_atk=finish,
                            skull=layers('ghoststepslash', ['skull']), dust=layers('ghoststepslash', ['dust']),
                            hit=layers('ghoststepslash', ['slash1', 'slash2'])))
    row, static, tp, changes = level(keys[2], 2)
    if changes[0:3] != [-1, 0, '%'] or changes[4:7] != [-1, 1, '%'] or changes[8:11] != [2, 2, '%']:
        raise ValueError('鬼影鞭 TP 字段变化')
    whip.update(whip=dict(damage_pct=row, tp_max=tp, tp_damage=changes[3], tp_range=changes[11],
                          pull_stop=static[0], pull_speed=static[1],
                          range_pct=static[2], hit_atk=root + attacks[84].lower()))
    read(whip['whip']['hit_atk'])

    def attack_row(path):
        data = sections(path)
        return dict(source=path, push=first(data, 'push aside')[0], lift=first(data, 'lift up')[0])

    triple_key = 'skill/swordman/triplestab.skl'
    triple = effects['skills'][triple_key]
    row, _, tp, changes = level(triple_key, 2)
    body_path = root + motions[121].lower()
    body = frames(body_path)
    starts = [i for i, f in enumerate(body) if 9 in f['flags']]
    if starts != [1, 7, 11] or changes[:3] != [-1, 0, '%'] or changes[4:7] != [-1, 1, '%']:
        raise ValueError('鬼影三击剑原始段标记或 TP 字段变化')
    triple.update(batch='native_melee', effect_mapping='source_triplestab', weapon_audio={},
                  evidence='鬼影步生效后道场 D 实测三击。原 ANI 自带三次出刀声，末刺切换 CHR 86 号攻击。',
                  animations={'triplestab': tracks(body_path)[1:]},
                  triple=dict(starts=starts, attacks=[attack_row(root + attacks[i].lower()) for i in (85, 86)],
                              damage_pct=row, tp_max=tp, tp_damage=[changes[3], changes[7]]))

    boom_key = 'skill/swordman/swordman_slashofboom.skl'
    boom = effects['skills'][boom_key]
    source = read('sqr/character/swordman/slashofboom/slashofboom.nut')
    case = read('sqr/common_object/share_obj/swordman/setcustomdata.nut').split(b'case 237:', 1)[1].split(b'break;', 1)[0]
    if not all(k in source for k in (b'sq_SetCurrentAnimation(153)', b'sq_SetCurrentAnimation(154)',
                                    b'sq_SendCreatePassiveObjectPacket(24370, 0, 170, 0, 0)', b', 5, 300)')) \
            or not all(k in case for k in (b'AttackInfoFromCustomIndex(obj, 15)', b'AnimationFromCutomIndex(obj, 29)',
                                           b'sq_SetAttackBoundingBoxSizeRate')):
        raise ValueError('鬼斩狂怒 SQR 状态或独立对象映射变化')
    base = 'passiveobject/script_sqr_nut_qq506807329/swordman/'
    shared = sections(base + 'qq506807329new_swordman_24370.obj')
    ani = base + first(shared, 'etc motion')[29].lower()
    attack = base + first(shared, 'etc attack info')[15].lower()
    info = first(sections(boom_key), 'level info')
    if info[0] != 2 or not ani.endswith('/slashofboom_expl_ghost.ani') or not attack.endswith('/slashofboomexp.atk'):
        raise ValueError('鬼斩狂怒爆炸数据变化')
    boom.update(batch='native_objects', effect_mapping='source_slashofboom',
                evidence='237 状态 1 生成 24370，前方 170px。原生 ANI 29 / ATK 15，镜头振幅 5 持续 300ms。',
                animations={name: tracks(root + motions[i].lower())[1:] for i, name in
                            [(153, 'slashofboom_ready'), (154, 'slashofboom_attack')]},
                explosion=dict(source_ani=ani, forward=170, ground_anchored=True, attack_origin_y=0,
                               size_rate=info[1] / 100, attacks=[attack_row(attack)], damage_multipliers=[info[2] / 100],
                               tracks=tracks(ani), frames=[dict(delay=f['delay'], attack_box=f['attack_box'])
                                                          for f in frames(ani)]))
    key = 'skill/swordman/swordman_slashofhell.skl'
    code = read('sqr/character/swordman/slashofhell/slashofhell.nut')
    hold = read('sqr/character/swordman/slashofhell/ap_slashofhell.nut')
    events = read('sqr/common_object/share_obj/swordman/else.nut')
    case = read('sqr/common_object/share_obj/swordman/setcustomdata.nut').split(b'case 238:', 1)[1].split(b'break;', 1)[0]
    if (b'sq_SendCreatePassiveObjectPacket(24370, 0, 370, 0, 0)' not in code or
            b'AnimationFromCutomIndex(obj, 30)' not in case or b'AttackInfoFromCustomIndex(obj, 16)' not in case
            or b'getDelaySum(2, 10)' not in events or b'slashofhell_boom_dodge.ani' not in events
            or b'slashofhell_debuff_roof_dodge.ani' not in hold):
        raise ValueError('炼狱地裂或强制僵直控制变化')
    path = base + first(shared, 'etc motion')[30].lower()
    strikes = [base + a.lower() for a in first(shared, 'etc attack info')[16:18]]
    read(strikes[0])
    info = first(sections(key), 'level info')
    body_path = root + motions[155].lower()
    body = frames(body_path)
    rows = [dict(delay=f['delay'], flags=f['flags'], attack_box=f['attack_box']) for f in frames(path)]
    if info[0] != 5 or 2 not in rows[2]['flags'] or 1 not in rows[11]['flags']:
        raise ValueError('鬼斩炼狱的关键帧或技能列变化')
    rows[2]['camera_event'] = 'slashofhell_open'
    start = sum(f['delay'] for f in rows[:2])
    step = sum(f['delay'] for f in rows[2:11]) // info[5]
    folder = base + 'animation/slashofhell/'
    effects['skills'][key].update(batch='native_objects', effect_mapping='source_slashofhell',
        evidence='道场近身沙袋 4 Hit。原 238 flag1 生成 24370，动作为30，ATK16，延迟追加 ATK17。立即重置在首采样后1ms执行。',
        animations={'slashofhell': tracks(body_path)[1:]}, weapon_audio={},
        hell=dict(forward=370, camera_ms=body[0]['delay'], spawn_frame=next(i for i,f in enumerate(body) if 1 in f['flags']),
                  melee=attack_row(root + 'attackinfo/slashofhell.atk'), melee_multiplier=info[1]/100,
                  hold_ms=info[4], mark=tracks(folder+'slashofhell_debuff_roof_dodge.ani'),
                  release=tracks(folder+'slashofhell_boom_dodge.ani'), return_atk=attack_row(strikes[1]),
                  return_multiplier=info[3]/100,
                  wave=dict(source_ani=path, frames=rows, tracks=tracks(path), ground_anchored=True,
                            # 地裂贴在脚底，窄 Y 判定按角色中心线补偿，仅限本对象。
                            attack_origin_y=-47, attacks=[dict(source=strikes[0])], damage_multipliers=[info[2]/100],
                            hit_reset_ms=[start + max(1, i * step) for i in range(info[5])])))
    # 240 的施法阵、起跳轨迹、附身和地裂底层由 SQR 创建，身体 ALS 只管随身的剑光。
    native = effects['skills']['skill/swordman/swordman_bladephantomex.skl']
    script = read('sqr/character/swordman/bladephantomex/bladephantomex.nut')
    swamp = read('sqr/character/swordman/tombstoneswamp/tombstoneswamp.nut')
    if not all(t in script for t in (b'getZPos() >', b'STATE_JUMP', b'getDirection(), 300)',
                                     b'= 200;', b'bladephantomex_crack_floor_main.ani')) or not all(
            t in swamp for t in (b'SM_TOMBSTONE', b'flagIndex == 2', b'sq_SetMyShake(obj, 5, 200)')):
        raise ValueError('幽魂降临或冥祭之沼控制脚本变更')
    def phantom_layers(*names):
        files = ['bladephantomex_' + name for name in names]
        if not all((name + '.ani').encode() in script for name in files):
            raise ValueError('幽魂降临独立对象引用变化')
        return layers('bladephantomex', files)

    jumping = first(sections('skill/swordman/swordman_bladephantomex.skl'), 'static data')
    jump_ms = sum(f['delay'] for f in frames(root + motions[157].lower()))
    native.update(batch='native_objects', effect_mapping='source_bladephantomex',
                  evidence='状态240地面156→157→158，空中直接157，斩击flag1生成24370。独立图层由脚本指定。',
                  animations={name: tracks(root + motions[i].lower())[1:] for i, name in
                              [(156, 'bladephantomex_cast_body'), (157, 'bladephantomex_jump_body'),
                               (158, 'bladephantomex_slash_body')]},
                  descent=dict(height=jumping[0], step=jumping[1], max_z=jumping[2], jump_ms=jump_ms,
                               floor=phantom_layers('cast_floor'), dust=phantom_layers('jump_dust'),
                               trail=phantom_layers('jump_pass01', 'jump_pass02'),
                               ghost=phantom_layers('jump_phantom05'),
                               fissure=tracks(base + 'animation/bladephantomex/bladephantomex_crack_floor_main.ani')))
    effects['skills']['skill/swordman/swordman_tombstoneswamp.skl'].update(
        batch='native_objects', effect_mapping='source_tombstoneswamp',
        evidence='状态247起手喊声，flag1生成24370吸附阵，flag2震屏，13状态终爆。',
        frame_audio={'tombstoneswamp_body': [dict(frame=0, id='SM_TOMBSTONE')]})
    field_key = 'skill/swordman/swordman_bladephantom.skl'
    field_src = read('sqr/character/swordman/bladephantom/bladephantom.nut')
    if not all(k in field_src for k in (b'CUSTOM_ANI_SWORDMAN_GRAB', b'== 100', b'24370, 0, 125, 0, 0')):
        raise ValueError('幽魂之布雷德起手脚本变化')
    states = read('sqr/common_object/share_obj/swordman/setstate.nut').split(b'case 239:', 1)[1]
    if not all(k in states for k in (b'/ 8 * 6', b'setSpeedRate(115.0)', b'get_vector(7)')):
        raise ValueError('布雷德计时事件变化')
    info = first(sections(field_key), 'level info')
    grab = frames(root + 'animation/grab.ani')
    spawn = next(i for i, f in enumerate(grab) if 100 in f['flags'])
    if info[0] != 7 or spawn != 8:
        raise ValueError('布雷德召唤帧或等级列变化')
    motion = [base + m.lower() for m in first(shared, 'etc motion')[31:36]]
    atk = [base + m.lower() for m in first(shared, 'etc attack info')[18:21]]
    for path in atk:
        read(path)
    def field_fx(name):
        return tracks(base + 'animation/bladephantom/' + name + '.ani')

    def duration(tree):
        return sum(f['delay'] for f in tree[0]['frames'])

    def strike(index):
        path = motion[index+2]
        rows = [dict(delay=f['delay'], attack_box=f['attack_box'], flags=f['flags']) for f in frames(path)]
        return dict(source_ani=path, tracks=tracks(path), frames=rows, ground_anchored=True,
                    attack_origin_y=0, damage_multipliers=[info[index+2]/100], attacks=[dict(source=atk[index])])

    field = effects['skills'][field_key]
    field.pop('weapon_frame_audio', None)
    field.update(batch='native_objects', effect_mapping='source_bladephantom',
                 animations={'grab': []}, frame_audio={'grab': [dict(frame=spawn, id='SM_PHANTOMBLADE')]},
                 evidence='239 伸手 flag100 生成 24370，事件0范围逐击，事件1或再次施放触发子对象3，34/35两段攻击。')
    rate = info[6] / 240
    y_extent = int(70 * rate)
    opening = tracks(motion[0]) + field_fx('magic_circle_start') + field_fx('slash_before')
    body = tracks(motion[1]) + field_fx('magic_circle_loop')
    ending = tracks(motion[2]) + field_fx('magic_circle_end')
    slash, finish = strike(1), strike(2)
    for f in slash['frames']:
        if 1 in f['flags']:
            f.update(reset_hit=True, camera_event='bladephantom_slash')
    for f in finish['frames']:
        if 2 in f['flags']:
            f.update(camera_event='bladephantom_finish')
    finish['playback_rate'] = 1.15
    field['field'] = dict(spawn_frame=spawn, cast_ms=sum(f['delay'] for f in grab[:spawn]),
                          offset=125, intro_ms=duration(opening), finish_ms=info[5] // 8 * 6,
                          radius_x=info[6]-info[6]//4, radius_y=y_extent-y_extent//3,
                          interval_ms=info[1], stun_ms=info[7], size_rate=int(rate*100)/100,
                          ghost_multiplier=info[2]/100, ghost_atk=atk[0],
                          start=opening, loop=body, dash=field_fx('ghost_dash'), sweep=field_fx('slash_before'),
                          slash=slash, finish=finish, end=ending, end_ms=duration(ending),
                          flash_frame=next(i for i, f in enumerate(finish['frames']) if 2 in f['flags']))
    # 怖拉修原生控制在客户端，SQR 只重置被吞噬鬼神的 CD。保留 OBJ 的顺序和 ANI 插值标记。
    bl_key = 'skill/swordman/blache.skl'
    skill = sections(bl_key)
    info = first(skill, 'level info')
    monster = dict(sections(obj + 'blache.obj'))
    swamp = dict(sections(obj + 'blacheswamp.obj'))
    paths = [obj + n.lower() for n in monster['basic motion'] + monster['etc motion']]
    atks = [obj + n.lower() for n in monster['attack info'] + monster['etc attack info']]
    body = frames(paths[0])
    if (info[0] != 23 or len(paths) != 13 or len(atks) != 2
            or [i for i, f in enumerate(body) if f['attack_box']] != [1, 2, 3, 9]):
        raise ValueError('怖拉修攻击帧或地下城等级列变化')
    rows = [dict(delay=f['delay'] or 1, attack_box=f['attack_box'], flags=f['flags'],
                 sounds=[f['sound']] if f['sound'] else []) for f in body]
    rows[1].update(camera_event='blache_break')
    rows[9].update(camera_event='blache_bite', attack_index=1)
    parts = []
    for i, path in enumerate(paths):
        # 道场无吞噬录像只看到本体与烟雾。OBJ 的额外水柱、咬击闪光和碎片没有独立播放依据。
        if i not in (0, 1, 2, 3, 5):
            continue
        track, = tracks(path, 10000 + i)
        if i < 4:
            if [f['delay'] for f in track['frames']] != [f['delay'] for f in rows]:
                raise ValueError('怖拉修分层时序变化：' + path)
            track.update(clip_ground_y=10, rotate_about_origin=True)
        for dst, src in zip(track['frames'], frames(path), strict=True):
            if src['interpolation']:
                dst['interpolate'] = True
        parts.append(track)
    # AppearLight 的入水声在 450ms 与本体破水同帧，保留音轨，不叠加亮柱。
    enter = tracks(paths[4])[0]['frames']
    if enter[0]['delay'] != rows[0]['delay']:
        raise ValueError('怖拉修入场音轨时序变化')
    for event in enter[1]['sounds']:
        parts[0]['frames'][1]['sounds'].insert(0, event)
        rows[1]['sounds'].insert(0, event)
    folder = obj + 'animation/blache/'
    floor = tracks(folder + 'swampfloor.ani', 9998)
    hold, = [f for f in floor[0]['frames'] if f['delay'] == 10000]
    hold['delay'] = 2800
    # 道场无鬼神 Alt：约 0.5s 砸地，2.1s 破水，3.5s 合颚，约 5.5s 地面消退。
    effects['skills'][bl_key].update(batch='native_objects', effect_mapping='source_blache',
        evidence='地面排布、出场延迟和水线按神迹新生道场映射。两次判定用 Body1 原盒，合颚取无吞噬下限。',
        blache=dict(cast_ms=first(skill, 'casting time')[0], forward=100, delay_ms=1150,
                    cutin=tracks('common/cutscene/ultimateskillani/ghost_soul.ani'),
                    start=tracks(obj + swamp['etc motion'][0].lower(), 9999),
                    floor=floor, splash=tracks(folder + 'swampsplash.ani'),
                    monster=dict(source_ani=paths[0], frames=rows, tracks=parts, ground_anchored=True,
                                 attack_origin_y=0, life_ms=max(t['start_ms'] + duration([t]) for t in parts),
                                 attacks=[attack_row(p) for p in atks], damage_multipliers=[info[4]/100, info[5]/100])))
    from import_ghost_fields import build_ghost_fields
    build_ghost_fields(effects, read, sections, tracks, first, frames)
    # 独立的冥炎剑（249）是五个子状态。与卡洛的再按终结不共享 ANI、ATK 或音轨。
    key = 'skill/swordman/mingyanjian.skl'
    script = read('sqr/character/swordman/guiqi/mingyanjian/mingyanjian.nut')
    if script.count(b'sq_SetCurrentAttackInfo(') != 4 or b'sq_SetMyShake(obj,5,400)' not in script:
        raise ValueError('冥炎剑子状态变化')
    rate = first(sections(key), 'level info')
    if rate[0] != 1:
        raise ValueError('冥炎剑伤害列变化')
    attack_paths = [root + p.lower() for p in attacks[101:105]]
    hits = [attack_row(p) for p in attack_paths]
    mapping = {}
    missing = []
    for raw in motions[171:176]:
        path = root + raw.lower()
        alias = path.split('/')[-1][:-4]
        if not alias.startswith('darkflameslash_'):
            raise ValueError('冥炎剑 CHR 动作变更：' + raw)
        body = frames(path)
        seq = [v['param'] for v in body]
        clips[alias] = dict(pvf_path=path, source_sha256=hashes[path], start=min(seq), count=len(body),
                            frames=seq, delay=[f['delay'] for f in body], loop=False, fps=1.0,
                            image_pos=[body[0]['x'], body[0]['y']], image_pos_frames=[[f['x'], f['y']] for f in body],
                            attack_box={str(i): f['attack_box'] for i, f in enumerate(body)},
                            damage_box={str(i): f['damage_box'] for i, f in enumerate(body)},
                            sounds={str(i): [f['sound']] for i, f in enumerate(body) if f['sound']})
        mapping[alias] = tracks(path)[1:]
        blank = 0
        for model in weapons['weapon_dir']:
            found = models.get((model, alias + '.ani'), [])
            if len(found) != 1:
                missing.append(dict(model=model, animation=alias, candidates=found))
                continue
            source = found[0]
            weapon = frames(source)
            if len(weapon) == 1 and weapon[0]['path'] == '?' and not weapon[0]['attack_box']:
                # 三段刀光由 ALS 绘制。武器 ANI 明确为空，禁止重复叠加装备帧。
                blank += 1
                weapon = weapon * len(body)
            elif [v['param'] for v in weapon] != seq:
                missing.append(dict(model=model, animation=alias, mismatch=source))
                continue
            weapon_rows[model, alias] = dict(frames={str(i): f['attack_box'] for i, f in enumerate(weapon)},
                                            pvf_path=source, source_sha256=hashes[source],
                                            source_delays=[f['delay'] for f in weapon])
        if blank:
            if blank != len(weapons['weapon_dir']):
                raise ValueError('冥炎剑武器显隐需按模型区分：' + alias)
            clips[alias]['hide_weapon'] = True
    effects['skills'][key] = dict(batch='native_melee', effect_mapping='source_mingyanjian',
        evidence='状态249，CHR 171～175 / ATK 101～104。神迹新生道场单按四击，无需开启卡洛。',
        source=dict(pvf=key, sha256=hashes[key]), animations=mapping, weapon_audio={},
        slash=dict(order=list(mapping), attacks=hits, multiplier=rate[1]/100, missing=missing))
    return clips, weapon_rows


def write_weapon_rows(folder, rows, replace):
    path = folder / 'GhostKnight_male_weapon_attack_boxes.json'
    original = text = path.read_text(encoding='utf-8')
    for (model, alias), entry in rows.items():
        text = replace(text, ['weapon_dir', model], alias, entry)
    if text != original:
        path.write_text(text, encoding='utf-8', newline='\n')
