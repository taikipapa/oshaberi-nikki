// Regenerate the Flutter catalog from the existing source; never rewrite artwork.
import fs from 'node:fs';
import vm from 'node:vm';
import {createHash} from 'node:crypto';
const source = fs.readFileSync(new URL('../src/constants/characters.ts', import.meta.url), 'utf8');
const extract = (name, ending) => {
  const match = source.match(new RegExp(`export const ${name}[^=]*= ([\\s\\S]*?)${ending}`));
  if (!match) throw Error(`Missing ${name}`);
  return vm.runInNewContext(`(${match[1]})`, Object.create(null), {timeout: 1000});
};
const characters = extract('CHARACTERS', ';\\s*export const SPEECH_SETS');
const speech = extract('SPEECH_SETS', ';\\s*$');
if (characters.length !== 20 || !speech.leon || !speech.hana) throw Error('Unexpected catalog');
// Flutter's approved copy is independent of the unchanged Expo release copy.
// Validate the complete input before opening any generated file for writing.
const curated = JSON.parse(fs.readFileSync(new URL('./flutter_speech.json', import.meta.url), 'utf8'));
const segmenter = new Intl.Segmenter('ja', {granularity: 'grapheme'});
const ids = characters.map(c => c.id).sort();
const metadata = JSON.parse(fs.readFileSync(new URL('./flutter_character_metadata.json', import.meta.url), 'utf8'));
if (JSON.stringify(Object.keys(metadata).sort()) !== JSON.stringify(ids)) throw Error('Character metadata coverage changed');
for (const character of characters) {
  const override = metadata[character.id];
  const description = override.description;
  if (typeof description !== 'string' || !description || description.trim() !== description || /[、。！？!?\r\n]/u.test(description) || description.endsWith('キャラクター') || [...segmenter.segment(description)].length > 12) throw Error(`Invalid short description: ${character.id}`);
  if (!['leon','miria','himari','chiyobaa'].includes(override.fallbackCharacterId)) throw Error('Invalid character fallback');
  character.description = description;
  character.fallbackCharacterId = override.fallbackCharacterId;
}
if (JSON.stringify(Object.keys(curated).sort()) !== JSON.stringify(ids)) throw Error('Curated active character coverage changed');
let candidates = 0;
for (const id of ids) {
  const expectedKeys = [...Object.keys(speech[id]), 'askDiaryContentChoice'].sort();
  if (JSON.stringify(Object.keys(curated[id]).sort()) !== JSON.stringify(expectedKeys)) throw Error(`Speech keys changed: ${id}`);
  for (const [key, values] of Object.entries(curated[id])) {
    const count = key === 'askDiaryContentChoice' ? 5 : 8;
    if (!Array.isArray(values) || values.length !== count) throw Error(`Candidate coverage changed: ${id}/${key}`);
    if (new Set(values).size !== values.length) throw Error(`Duplicate candidate: ${id}/${key}`);
    for (const text of values) {
      if (typeof text !== 'string' || /[、。\r]/u.test(text)) throw Error(`Invalid punctuation: ${id}/${key}`);
      const lines = text.split('\n');
      if (lines.length > 2 || lines.some(line => !line || line.trim() !== line || [...segmenter.segment(line)].length > 18)) throw Error(`Invalid meaning lines: ${id}/${key}`);
      candidates++;
    }
  }
  speech[id] = curated[id];
}
if (candidates !== 2020 || speech.kaito.askDiaryContentChoice[0] !== '日記の中身も書いていく？\nゆっくりでいいよ') throw Error('Approved copy contract changed');
const target = new URL('../flutter_app/assets/characters.json', import.meta.url);
const output = JSON.stringify({characters, speech}, null, 2) + '\n';
// Approved portraits are checked-in inputs, not regenerated from Expo's old three.
// Verify all artwork before writing the generated catalog.
const portraits = JSON.parse(fs.readFileSync(new URL('./flutter_portraits.json', import.meta.url), 'utf8'));
const expressions = ['normal', 'joy', 'anger', 'concern', 'content'];
if (portraits.version !== 1 || JSON.stringify(Object.keys(portraits.characters).sort()) !== JSON.stringify(ids)) throw Error('Approved portrait coverage changed');
const approvedPaths = new Set();
for (const id of ids) {
  const entries = portraits.characters[id];
  if (JSON.stringify(Object.keys(entries).sort()) !== JSON.stringify([...expressions].sort())) throw Error(`Portrait expressions changed: ${id}`);
  for (const expression of expressions) {
    const entry = entries[expression];
    const directory = id === 'miria' ? 'miria-approved' : 'portraits';
    const expectedPath = `assets/characters/${directory}/${id}_${expression}.png`;
    if (entry.path !== expectedPath) throw Error(`Unexpected portrait path: ${id}/${expression}`);
    const bytes = fs.readFileSync(new URL(`../flutter_app/${entry.path}`, import.meta.url));
    if (bytes.length !== entry.bytes || createHash('sha256').update(bytes).digest('hex') !== entry.sha256) throw Error(`Approved artwork changed: ${entry.path}`);
    approvedPaths.add(entry.path.slice('assets/characters/'.length));
    if (id === 'miria') {
      const original = expression === 'normal' ? '../prototypes/miria-normal-transparent-v1/miria-normal-transparent.png' : `../prototypes/miria-four-expressions-v1/miria-${expression}.png`;
      if (!bytes.equals(fs.readFileSync(new URL(original, import.meta.url)))) throw Error(`Original Miria changed: ${expression}`);
    }
  }
  for (const old of ['normal','happy','worry']) {
    if (fs.existsSync(new URL(`../flutter_app/assets/characters/${id}_${old}.png`, import.meta.url))) throw Error(`Obsolete Flutter image returned: ${id}/${old}`);
  }
}
const actualPaths = fs.readdirSync(new URL('../flutter_app/assets/characters/', import.meta.url), {recursive:true}).filter(p => p.endsWith('.png'));
if (actualPaths.length !== 100 || actualPaths.some(p => !approvedPaths.has(p))) throw Error('Unexpected packaged portrait set');
if (process.argv.includes('--check')) {
  if (fs.readFileSync(target, 'utf8') !== output) throw Error('Flutter catalog is not reproducible');
  console.log(`Verified ${characters.length} active characters / ${candidates} candidates / 100 approved portraits; legacy speech retained.`);
  process.exit(0);
}
fs.writeFileSync(target, output);
console.log(`Exported ${characters.length} characters; ${Object.keys(speech).length} speech sets.`);

console.log('Preserved the 100 checked-in approved portraits; no legacy artwork recopied.');
