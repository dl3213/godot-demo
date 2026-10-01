const fs = require('fs');
const CHAR = 'main/player/GhostKnight_male/GhostKnight_male.json';
const raw = fs.readFileSync(CHAR, 'utf8');

// weaponcomboblunt2 的 delay 数组（6 项，第 5 项 null）→ 修 null 为前一帧 50
const anchor = '"weaponcomboblunt2"';
const ai = raw.indexOf(anchor);
if (ai < 0) { console.error('anchor not found'); process.exit(1); }
const di = raw.indexOf('"delay"', ai);
const arrStart = raw.indexOf('[', di);
const arrEnd = raw.indexOf(']', arrStart);
console.log('before:', JSON.stringify(raw.slice(arrStart, arrEnd + 1)));
const fixed = raw.slice(0, arrStart) + '[50, 50, 50, 50, 50, 200]' + raw.slice(arrEnd + 1);
const obj = JSON.parse(fixed);
const d = obj.anim_clips.weaponcomboblunt2.delay;
console.log('after:', JSON.stringify(d));
if (d.includes(null)) { console.error('FAIL: still null'); process.exit(1); }
fs.writeFileSync(CHAR, fixed);
console.log('OK size ' + raw.length + ' -> ' + fixed.length);
