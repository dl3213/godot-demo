const fs = require('fs');
const SK = 'main/player/GhostKnight_male/GhostKnight_male_skills.json';
const raw = fs.readFileSync(SK, 'utf8');
const v3 = JSON.parse(fs.readFileSync('main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_v3.json', 'utf8'));

const key = '"skill/swordman/weaponcombo.skl"';
const ki = raw.indexOf(key);
const mi = raw.indexOf('"segment_effects_by_weapon"', ki);
if (mi < 0) { console.error('marker not found'); process.exit(1); }
const colon = raw.indexOf(':', mi);
const os2 = raw.indexOf('{', colon);
let d = 0, end = -1;
for (let p = os2; p < raw.length; p++) {
  const c = raw[p];
  if (c === '{' || c === '[') d++;
  else if (c === '}' || c === ']') { d--; if (d === 0) { end = p; break; } }
}
const body = JSON.stringify(v3, null, ' ').replace(/^/gm, '   ');
const out = raw.slice(0, os2) + body + raw.slice(end + 1);
const o = JSON.parse(out);
const sv = o['skill/swordman/weaponcombo.skl'].effect.segment_effects_by_weapon;
console.log('katana seg0:', JSON.stringify(sv.katana[0]));
if (!sv.katana[0].segments) { console.error('FAIL'); process.exit(1); }
fs.writeFileSync(SK, out);
console.log('size ' + raw.length + ' -> ' + out.length);
