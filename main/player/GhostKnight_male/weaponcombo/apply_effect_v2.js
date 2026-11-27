const fs = require('fs');
const SK = 'main/player/GhostKnight_male/GhostKnight_male_skills.json';
const V2 = 'main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v2.json';
const raw = fs.readFileSync(SK, 'utf8');
const v2 = JSON.parse(fs.readFileSync(V2, 'utf8'));

const key = '"skill/swordman/weaponcombo.skl"';
const ki = raw.indexOf(key);
const marker = '"segment_effects_by_weapon"';
const mi = raw.indexOf(marker, ki);
if (mi < 0) { console.error('marker not found'); process.exit(1); }

// 找该行的值结束：从 marker 后第一个 ':' 起，匹配到与之配对的结束位置
const colon = raw.indexOf(':', mi);
let i = raw.indexOf('[', colon);          // v2 是对象 {..}，但这里 json 顶层是对象
// 实际值是对象 -> 找 '{'
let objStart = raw.indexOf('{', colon);
// 用括号配平找结束
let depth = 0, end = -1;
for (let p = objStart; p < raw.length; p++) {
  const ch = raw[p];
  if (ch === '{' || ch === '[') depth++;
  else if (ch === '}' || ch === ']') { depth--; if (depth === 0) { end = p; break; } }
}
if (end < 0) { console.error('end not found'); process.exit(1); }

const body = JSON.stringify(v2, null, ' ').replace(/^/gm, '   ');
const out = raw.slice(0, objStart) + body + raw.slice(end + 1);

const obj = JSON.parse(out);
const sv = obj['skill/swordman/weaponcombo.skl'].effect.segment_effects_by_weapon;
const check = sv.katana[0];
console.log('OK katana seg0:', JSON.stringify(check.anims), JSON.stringify(check.frame_picks));
if (!check.frame_picks) { console.error('FAIL: no frame_picks'); process.exit(1); }
fs.writeFileSync(SK, out);
console.log('size ' + raw.length + ' -> ' + out.length);
