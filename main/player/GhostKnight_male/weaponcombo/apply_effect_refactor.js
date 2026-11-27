const fs = require('fs');
const SK = 'main/player/GhostKnight_male/GhostKnight_male_skills.json';
const REFAC = 'main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_refactor.json';

const raw = fs.readFileSync(SK, 'utf8');
const refac = JSON.parse(fs.readFileSync(REFAC, 'utf8'));

const key = '"skill/swordman/weaponcombo.skl"';
const ki = raw.indexOf(key);
if (ki < 0) { console.error('skill key not found'); process.exit(1); }
if (raw.slice(ki, ki + 6000).includes('segment_effects_by_weapon')) {
  console.log('SKIP: already present'); process.exit(0);
}

const eff = raw.indexOf('"effect"', ki);
const cs = raw.indexOf('"command_seq"', eff);
// effect closes at the "\n  }," immediately before command_seq line
const closeIdx = raw.lastIndexOf('  },\n  "command_seq"', cs);
if (closeIdx < 0) { console.error('effect close anchor not found'); process.exit(1); }

// build segment_effects_by_weapon with 2-space indent (this file uses 2-space style)
const body = JSON.stringify(refac, null, ' ').replace(/^/gm, '   ');  // 3-space base indent to match "dir" level
const inject = '\n   "segment_effects_by_weapon": ' + body + '\n';

// insert right before the closing "  }" (which is closeIdx) -> insert after last member + comma
// closeIdx points at beginning of "  },\n  \"command_seq\"" ; we need to add a comma to previous member end
// previous char before closeIdx is part of frame_delays closing. Insert: ",\n <new>\n  },\n  \"command_seq\""
const before = raw.slice(0, closeIdx);
const after = raw.slice(closeIdx);
const out = before + ',\n   "segment_effects_by_weapon": ' + body + '\n' + after;

const obj = JSON.parse(out);
const got = obj['skill/swordman/weaponcombo.skl'].effect.segment_effects_by_weapon;
if (!got || Object.keys(got).length !== 5) { console.error('VALIDATION FAIL'); process.exit(1); }
fs.writeFileSync(SK, out);
console.log('OK: injected segment_effects_by_weapon, weapons=' + Object.keys(got).join(','));
console.log('size ' + raw.length + ' -> ' + out.length);
