const fs = require('fs');
const strip = s => s.charCodeAt(0) === 0xFEFF ? s.slice(1) : s;
const atlas = JSON.parse(fs.readFileSync('main/player/GhostKnight_male/effect/weaponcombo/weaponcombo_atlas.json', 'utf8'));

// 权威映射（来自 .als 原文）
const AUTHORITATIVE = {
  _note: "来源：character/swordman/animation/weaponcombo*.ani.als 原文（pvfUtility 明文）",
  _legend: "add = {frame, layer}; follow_parent = [create draw only object follow parent]",
  blade1: { seg: 'weaponcomboblade1', layers: [
    { anim: 'katananew_1_1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_1_2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_1-1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'ura_katana_eff', img: 'ura_katana_plus01', follow_parent: true }
  ]},
  blade2: { seg: 'weaponcomboblade2', layers: [
    { anim: 'katananew_2_1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_2_2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_2-1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_2-2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katana_new1_under_effect', img: 'do_jumpchainattack_ldodge_under', follow_parent: true },
    { anim: 'katana_new1_upper_effect', img: 'do_jumpchainattack_ldodge_upper', follow_parent: true }
  ]},
  blade3: { seg: 'weaponcomboblade3', layers: [
    { anim: 'katananew_1_1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_1_2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_1-1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'ura_katana_eff', img: 'ura_katana_plus01', follow_parent: true }
  ]},
  blade4: { seg: 'weaponcomboblade4', layers: [
    { anim: 'katananew_3_1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_3_2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_3-1', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katananew_3-2', img: 'ura_katana_plus02', add: [0, 10000] },
    { anim: 'katana_new2_under_effect', img: 'do_jumpchainattack_ldodge_under', follow_parent: true },
    { anim: 'katana_new2_upper_effect', img: 'do_jumpchainattack_ldodge_upper', follow_parent: true }
  ]},
  blunt1: { seg: 'weaponcomboblunt1', layers: [{ anim: 'reslash_blunt00_wind_front', img: 'regi_frame_blade01', add: [1, 10001] }] },
  blunt2: { seg: 'weaponcomboblunt2', layers: [
    { anim: 'reslash_blunt01_wind_back', img: 'regi_frame_blade01', add: [0, -1] },
    { anim: 'reslash_blunt01_wind_front', img: 'regi_frame_blade01', add: [1, 10001] }] },
  blunt3: { seg: 'weaponcomboblunt3', layers: [
    { anim: 'reslash_blunt02_wind_back', img: 'regi_frame_blade02', add: [3, -1] },
    { anim: 'reslash_blunt02_wind_front', img: 'regi_frame_blade02', add: [0, 10001] },
    { anim: 'reslash_blunt02_slash03', img: 'regi_frame_blade02', add: [1, 10002] },
    { anim: 'reslash_blunt02_slash02', img: 'regi_frame_blade02', add: [2, 10003] },
    { anim: 'reslash_blunt02_slash01', img: 'regi_frame_blade02', add: [3, 10004] }] },
  blunt4: { seg: 'weaponcomboblunt4', layers: [{ anim: 'reslash_blunt03_wind_front', img: 'regi_frame_blade02', add: [0, 10001] }] }
};

// 校验 img 是否在项目 atlas 里
const inAtlas = {};
for (const [k,v] of Object.entries(atlas.anims)) inAtlas[k]=v;
console.log('=== 权威特效映射（.als 原文）+ 项目打包状态 ===');
for (const [seg, d] of Object.entries(AUTHORITATIVE)) {
  if (seg.startsWith('_')) continue;
  console.log('\n' + seg + ' -> ' + d.seg);
  for (const l of d.layers) {
    const packed = inAtlas[l.img] ? ('OK(start=' + inAtlas[l.img].start + ',count=' + inAtlas[l.img].count + ')') : '*** 未打包 ***';
    console.log('   ' + l.anim.padEnd(28) + ' img=' + String(l.img).padEnd(34) +
      (l.add ? ('add f' + l.add[0] + '/层' + l.add[1]) : 'follow_parent').padEnd(28) + ' [' + packed + ']');
  }
}

// 音效（.nut + .ani + audio.xml 权威）
const SOUND = {
  _note: "来源：weaponcombo.nut sq_PlaySound + atanimation/*.ani [PLAY SOUND] + audio.xml",
  weapon_subtype: { '0': '短剑', '1': '太刀', '2': '钝器', '3': '巨剑' },
  nut_sq_PlaySound: "subtype==3||1 && sub<3 → R_SW_{sub+1}ATK; subtype==2 && sub<2 → R_SW_{sub+1}ATK",
  ani_play_sound: {
    'weaponcomboshortsword1': [['R_SW_1ATK', 1]],
    'weaponcomboshortsword2': [['R_SW_2ATK', 2]],
    'weaponcomboshortsword3': [],
    'weaponcomboshortsword4': [['R_SW_LIFTSLASH', 1]],
    'weaponcombokatana1_body': [['R_FENCING_SWDA', 1]],
    'weaponcombokatana2_body': [['R_FENCING_SWDA', 1]],
    'weaponcombokatana3_body': [['R_FENCING_SWDA', 1]],
    'weaponcomboclub1_body': [['FENCING_BLUNT_01', 1]],
    'weaponcomboclub2_body': [['FENCING_BLUNT_02', 1]],
    'weaponcomboclub3_body': [['R_SW_3ATK', 1]],
    'weaponcomboheavy1_body': [['FENCING_SWDC_01', 0]],
    'weaponcomboheavy2_body': [['FENCING_SWDC_02', 1]]
  },
  id_to_ogg: {
    'R_SW_1ATK': ['swordman_f/sw_1atk_01.ogg', 'swordman_f/sw_1atk_02.ogg'],
    'R_SW_2ATK': ['swordman_f/sw_2atk_01.ogg', 'swordman_f/sw_2atk_02.ogg', 'swordman_f/sw_2atk_03.ogg'],
    'R_SW_3ATK': ['swordman_f/sw_3atk_01.ogg', 'swordman_f/sw_3atk_02.ogg', 'swordman_f/sw_3atk_03.ogg'],
    'R_SW_LIFTSLASH': ['swordman_f/sw_liftslash_01.ogg', 'swordman_f/sw_liftslash_02.ogg'],
    'R_FENCING_SWDA': ['swordman_f/effect/fencing_swda_01.ogg', 'swordman_f/effect/fencing_swda_02.ogg', 'swordman_f/effect/fencing_swda_03.ogg'],
    'FENCING_BLUNT_01': ['swordman_f/effect/fencing_blunt_01.ogg'],
    'FENCING_BLUNT_02': ['swordman_f/effect/fencing_blunt_02.ogg'],
    'FENCING_BLUNT_03': ['swordman_f/effect/fencing_blunt_03.ogg'],
    'FENCING_SWDC_01': ['swordman_f/effect/fencing_swdc_01.ogg'],
    'FENCING_SWDC_02': ['swordman_f/effect/fencing_swdc_02.ogg']
  },
  _sound_pack: "全部在 swordman_f（女鬼）SoundPacks；项目 GhostKnight_male/sound 无，GhostKnight_female 已有"
};

fs.writeFileSync('main/player/GhostKnight_male/weaponcombo/weaponcombo_authoritative.json',
  JSON.stringify({ effects: AUTHORITATIVE, sounds: SOUND }, null, '\t'), 'utf8');
console.log('\n[saved] main/player/GhostKnight_male/weaponcombo/weaponcombo_authoritative.json');
console.log('\n=== 音效权威 ===');
console.log(JSON.stringify(SOUND.weapon_subtype));
console.log('nut:', SOUND.nut_sq_PlaySound);
