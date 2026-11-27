const fs = require('fs');
const SK = 'main/player/GhostKnight_male/GhostKnight_male_skills.json';
const raw = fs.readFileSync(SK, 'utf8');
const Q = String.fromCharCode(34);
const key = Q + 'skill/swordman/weaponcombo.skl' + Q;
const ki = raw.indexOf(key);
if (ki < 0) { console.error('skill not found'); process.exit(1); }
if (raw.slice(ki, ki + 2000).includes('segment_effects_by_weapon')) { console.log('SKIP: already present'); process.exit(0); }

const katana = JSON.parse(fs.readFileSync('main/player/GhostKnight_male/weaponcombo/weaponcombo_katana_effects.json', 'utf8'));

const effect = {
  dir: 'assets/dnf/GhostKnight_male/effect/weaponcombo/',
  _note: '权威来源：sqr/character/swordman/attack/attack.nut 的 weaponcombo_* (男鬼，普攻扩展)。目前仅太刀(katana)，其余武器待补。',
  segment_effects_by_weapon: { katana: katana }
};

// 在该条目 "sound" 字段之前插入 effect
const si = raw.indexOf(Q + 'sound' + Q, ki);
if (si < 0) { console.error('sound field not found'); process.exit(1); }
const lineStart = raw.lastIndexOf('\n', si);
const body = JSON.stringify(effect, null, ' ').replace(/^/gm, '  ');
const insert = '\n  ' + Q + 'effect' + Q + ': ' + JSON.stringify(effect, null, ' ').replace(/\n/g, '\n  ') + ',';
const out = raw.slice(0, lineStart) + insert + raw.slice(lineStart);

const obj = JSON.parse(out);
const e = obj['skill/swordman/weaponcombo.skl'];
if (!e.effect || !e.effect.segment_effects_by_weapon || !e.effect.segment_effects_by_weapon.katana) { console.error('FAIL'); process.exit(1); }
console.log('OK effect added. katana segs =', e.effect.segment_effects_by_weapon.katana.length);
fs.writeFileSync(SK, out);
console.log('size', raw.length, '->', out.length);
