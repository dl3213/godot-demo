const fs = require('fs');
const CHAR = 'main/player/GhostKnight_male/GhostKnight_male.json';
const SRC = 'main/player/GhostKnight_male/weaponcombo/weaponcombo_anim_clips.json';

const raw = fs.readFileSync(CHAR, 'utf8');
const entries = JSON.parse(fs.readFileSync(SRC, 'utf8'));
const order = Object.keys(entries);
const block = order.map(k =>
  '\t\t"' + k + '": ' + JSON.stringify(entries[k], null, '\t').replace(/\n/g, '\n\t\t')
).join(',\n');

const ANCHOR = '待目视微调"\n\t\t}\n\t},\n\t"anim_descriptor"';

if (raw.includes('"weaponcomboshort1"')) { console.log('SKIP: already present'); process.exit(0); }
if (!raw.includes(ANCHOR)) { console.error('ANCHOR NOT FOUND'); process.exit(1); }

const replaced = '待目视微调"\n\t\t},\n' + block + '\n\t},\n\t"anim_descriptor"';
const out = raw.replace(ANCHOR, replaced);

// validate JSON parses
const obj = JSON.parse(out);
const wc = Object.keys(obj.anim_clips).filter(k => k.toLowerCase().startsWith('weaponcombo'));
if (wc.length !== 16) { console.error('VALIDATION FAIL: weaponcombo clips=' + wc.length); process.exit(1); }

fs.writeFileSync(CHAR, out);
console.log('OK: inserted ' + order.length + ' entries');
console.log('anim_clips total = ' + Object.keys(obj.anim_clips).length);
console.log('weaponcombo clips = ' + wc.length);
console.log('size ' + raw.length + ' -> ' + out.length);
