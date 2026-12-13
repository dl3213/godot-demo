"""波动刻印原生数据，供唯一 repair-male-job-effects 入口调用；本模块无 CLI。"""
import hashlib
from pathlib import Path


def build_wavemark(archive, client_root):
    from dnf_tools import ParseAniTool
    hashes = {}

    def raw(path):
        data = archive.read(path)
        hashes[path] = hashlib.sha256(data).hexdigest()
        return data

    common, dungeon = {}, {}
    scope = common
    for tag, values in archive.sections(raw('skill/swordman/wavemark.skl'), 'cp950'):
        if tag == 'dungeon':
            scope = dungeon
        elif tag == '/dungeon':
            scope = common
        elif tag == 'pvp':
            break
        elif not tag.startswith('/'):
            scope[tag] = values
    static = dungeon['static data']
    levels = dungeon['level info']
    row = levels[1:1 + int(levels[0])]
    assert len(row) == 7 and static[1:3] == [30000, 5], (row, static)

    def track(name):
        path = 'character/swordman/effect/animation/wavemark/' + name + '.ani'
        assert path + '.als' not in archive.index, '波动刻印出现新ALS，必须显式递归导入: ' + path
        _, frames = ParseAniTool.parse_ani(raw(path))
        return {'ani': path, 'start_ms': 0, 'layer': 10000, 'object_space': name != 'cast',
                'frames': [{'img': 'sprite/' + f['path'].lower() if f['path'] not in ['', '?'] else '',
                            'index': f['param'], 'delay': max(1, f['delay'] or 1),
                            'pos': [f['x'], f['y']], 'rate': [f['rx'], f['ry']], 'rgba': f['rgba'],
                            'rotation': f['rotation'], 'blend': f['graphic_effect'], 'flip': f['flip_type'],
                            'sounds': [f['sound']] if f['sound'] else []} for f in frames]}

    source_paths = [
        'sqr/character/swordman/appendage/ap_wavemark.nut',
        'sqr/character/swordman/swordman_throw.nut',
        'sqr/character/swordman/wave/wave.nut',
        'sqr/character/swordman/attack/attack.nut',
        'sqr/character/swordman/swordman_common.nut',
        'sqr/character/common/common_common.nut',
        'skill/skill.kor.str',
    ]
    for path in source_paths:
        raw(path)
    result = {
        'schema_version': 1, 'client_root': str(Path(client_root)).replace('\\', '/'),
        'skill_id': 47, 'skill_key': 'skill/swordman/wavemark.skl', 'policy': 'dungeon_level_1',
        'source_values': {'static_data': static, 'level_info_width': int(levels[0]), 'level_1': row,
                          'consume_mp': common['consume MP'], 'maintain_mp': common['maintain MP']},
        'cast_ms': common['casting time'][0], 'initial_seals': 1, 'seal_lifetime_ms': static[1], 'max_seals': static[2],
        'generation_interval_ms': row[2], 'intelligence_per_seal': row[0],
        'cast_speed_percent_per_seal': round(row[1] * .1, 4),
        'maintain_mp_per_second': common['maintain MP'][0],
        'normal_sword_wave_percent': row[3:6], 'basic_skill_damage_bonus_percent': row[6] * .1,
        'cast_tracks': [track('cast')],
        'seals': [{'add': track('addmark' + str(i)), 'remove': track('removemark' + str(i))}
                  for i in range(1, 6)],
        'confirmed_generation_skills': ['skill/swordman/normalwave.skl', 'skill/swordman/releasewave.skl',
            'skill/swordman/icewave.skl', 'skill/swordman/firewave.skl',
            'skill/swordman/icewaveex.skl', 'skill/swordman/firewaveex.skl', 'skill/swordman/swordman_indaramang.skl'],
        'source_mapping': {
            'initial_and_periodic': 'Skill/Skill.kor.str wave_mark_explain; dungeon level_info[2]',
            'ttl_and_cap': 'dungeon static_data[1:3] + wave_mark_level_property',
            'attributes': 'dungeon level_info[0:2]; level_property display scales 1.0/0.1',
            'release_seal': 'skill/swordman/releasewave.skl explain，施放时生成波动印',
            'extra_seal': 'sqr/character/swordman/wave/wave.nut onAfterSetState_WaveSword sqx_WaveMarkPush(obj,1,1)',
            'project_skill_alias': '源状态WaveSword → skill/swordman/normalwave.skl（地裂·波动剑；项目身体basic_wave）',
            'manual_off': '当前客户端用户实测不能手关；ap_wavemark存在关闭分支，但throw47无条件重挂，原机调用顺序未闭合。',
        },
        'engineering_mapping': [
            '重复施放保留已有印与计时，不关闭也不额外赠送首印。',
            'MP维护按maintain MP首级作为每秒值连续扣除；原机扣除tick相位未取证。',
            '五种源字体的出现动画结束保持最后帧；绕头椭圆轨道/周期为工程摆位，不冒充原机轨道。',
            '已确认地裂生成映射到skill_used（成功起手），未精确复刻源onAfterSetState回调相位。',
        ],
        'limits': ['INT14/印保存在状态快照；当前无独立智力属性系统。',
                   '单印到期当前直接清理；源removemark已导入，消散动画尚未接播放。',
                   '普通攻击/上挑追加剑气24370/47未接；对象50ms生成与PTL轨迹需后续闭环。',
                   '源基本/技能攻击增伤10%仅保留数值，未扩大现有伤害体系。',
                   '其他技能加印/消耗尚未闭合，不把全部技能硬设加印。'],
    }
    pack = Path(client_root) / 'ImagePacks2/sprite_character_swordman_effect_wavemark.NPK'
    result['image_packs'] = [{'filename': pack.name, 'sha256': hashlib.sha256(pack.read_bytes()).hexdigest(),
                              'imgs': ['sprite/character/swordman/effect/wavemark/font.img',
                                       'sprite/character/swordman/effect/wavemark/wave.img']}]
    result['files_sha256'] = hashes
    return result
