// Regenerate the Flutter catalog from the existing source; never rewrite artwork.
import {additions} from './additional_characters.mjs';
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
const originalIds = characters.map(c=>c.id).sort();
const portraits = JSON.parse(fs.readFileSync(new URL('./flutter_portraits.json', import.meta.url), 'utf8'));
const metadata = JSON.parse(fs.readFileSync(new URL('./flutter_character_metadata.json', import.meta.url), 'utf8'));
for (const c of additions) {
  if (speech[c.id] || metadata[c.id] || curated[c.id]) throw Error('Reserved ID '+c.id);
  const {id,name,description,personalityType,fallbackCharacterId} = c;
  characters.push({id,name,description,personalityType,unlockedByDefault:false,unlockType:'reward_ad',sortOrder:characters.length+1,lockedDescription:'広告を見て7日間解放'});
  metadata[id] = {description,fallbackCharacterId};
  curated[id] = c.speech;
}
const ids = characters.map(c=>c.id).sort();
if (new Set(ids).size !== 82 || new Set(characters.map(c=>c.name)).size !== 82) throw Error('Cast collision');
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
const expectedKeys = [...Object.keys(speech.leon), 'askDiaryContentChoice'].sort();
const newPhrases = new Set();
let candidates = 0;
for (const id of ids) {
  if (originalIds.includes(id) && JSON.stringify([...Object.keys(speech[id]), 'askDiaryContentChoice'].sort()) !== JSON.stringify(expectedKeys)) throw Error('Legacy category mismatch '+id);
  if (JSON.stringify(Object.keys(curated[id]).sort()) !== JSON.stringify(expectedKeys)) throw Error(`Speech keys changed: ${id}`);
  for (const [key, values] of Object.entries(curated[id])) {
    // Removing the introduction leaves an existing standalone line in these sets.
    const standalone = ['askContent','saveCompleteMessages','idleComments','alreadyWrittenComments','askDiaryContentChoice'];
    const count = (key === 'askDiaryContentChoice' ? 5 : 8) -
      Number(!originalIds.includes(id) && standalone.includes(key));
    if (!Array.isArray(values) || values.length !== count) throw Error(`Candidate coverage changed: ${id}/${key}`);
    if (new Set(values).size !== values.length) throw Error(`Duplicate candidate: ${id}/${key}`);
    for (const text of values) {
      if (typeof text !== 'string' || /[、。\r]|[？?！!][^\n]/u.test(text)) throw Error(`Invalid punctuation: ${id}/${key}`);
      if (key === 'askDiaryContentChoice' && !text.includes('？')) throw Error('Missing question: '+text);
      if (/Reactions$/.test(key) && (!text.includes('\n') || /聞かせ|話して|教えて|残して|書いて|書こう/.test(text))) throw Error('Invalid result: '+text);
      if (/Reactions$|^ask(YesterdayScore|Content|DiaryContentChoice)$/.test(key) && /今日|本日|今夜|今宵/.test(text)) throw Error('Date mismatch: '+text);
      const lines = text.split('\n');
      if (lines.length > 2 || lines.some(line => !line || line.trim() !== line || [...segmenter.segment(line)].length > 18)) throw Error(`Invalid meaning lines: ${id}/${key}`);
      if (!originalIds.includes(id)) {
        const phrase = text.replaceAll('\n','');
        if (newPhrases.has(phrase)) throw Error('Repeated new dialogue: '+text);
        newPhrases.add(phrase);
      }
      candidates++;
    }
  }
  speech[id] = curated[id];
}
if (candidates !== 7972 || speech.kaito.askDiaryContentChoice[0] !== '日記の中身も書いていく？\nゆっくりでいいよ') throw Error('Approved copy contract changed');
const target = new URL('../flutter_app/assets/characters.json', import.meta.url);
const output = JSON.stringify({characters, speech}, null, 2) + '\n';
// Both the archival PNGs and generated WebP files are pinned by hash.
const masters = JSON.parse(fs.readFileSync(new URL('../artwork/portraits/manifest.json', import.meta.url)));
if (JSON.stringify(Object.keys(masters.characters).sort()) !== JSON.stringify(ids)) throw Error('Original portrait coverage changed');
// Verify all artwork before writing the generated catalog.
const expressions = ['normal', 'joy', 'anger', 'concern', 'content'];
if (portraits.version !== 2 || portraits.encoder !== "WebPEncodeRGBA" || portraits.quality !== 80 || JSON.stringify(Object.keys(portraits.characters).sort()) !== JSON.stringify(ids)) throw Error('Approved portrait coverage changed');
const approvedPaths = new Set();
for (const id of ids) {
  const entries = portraits.characters[id];
  if (JSON.stringify(Object.keys(entries).sort()) !== JSON.stringify([...expressions].sort())) throw Error(`Portrait expressions changed: ${id}`);
  for (const expression of expressions) {
    const entry = entries[expression];
    const directory = id === 'miria' ? 'miria-approved' : 'portraits';
    const expectedPath = `assets/characters/${directory}/${id}_${expression}.webp`;
    if (entry.path !== expectedPath) throw Error(`Unexpected portrait path: ${id}/${expression}`);
    const bytes = fs.readFileSync(new URL(`../flutter_app/${entry.path}`, import.meta.url));
    if (bytes.length !== entry.bytes || createHash('sha256').update(bytes).digest('hex') !== entry.sha256) throw Error(`Approved artwork changed: ${entry.path}`);
    approvedPaths.add(entry.path.slice('assets/characters/'.length));
    const master = masters.characters[id][expression];
    const png = fs.readFileSync(new URL(`../artwork/portraits/${id}_${expression}.png`, import.meta.url));
    if (png.length !== master.bytes || createHash('sha256').update(png).digest('hex') !== master.sha256) throw Error('Original changed: '+master.path);
    if (id === 'miria') {
      const original = expression === 'normal' ? '../prototypes/miria-normal-transparent-v1/miria-normal-transparent.png' : `../prototypes/miria-four-expressions-v1/miria-${expression}.png`;
      if (!png.equals(fs.readFileSync(new URL(original, import.meta.url)))) throw Error(`Original Miria changed: ${expression}`);
    }
  }
  for (const old of ['normal','happy','worry']) {
    if (fs.existsSync(new URL(`../flutter_app/assets/characters/${id}_${old}.png`, import.meta.url))) throw Error(`Obsolete Flutter image returned: ${id}/${old}`);
  }
}
const actualPaths = fs.readdirSync(new URL('../flutter_app/assets/characters/', import.meta.url), {recursive:true}).filter(p => /\.(webp|png|jpe?g)$/i.test(p));
if (actualPaths.length !== ids.length * 5 || actualPaths.some(p => !approvedPaths.has(p))) throw Error('Unexpected packaged portrait set');
// Keep the app's access, home and analysis lookups synchronized with the catalog.
const generated = new URL('../flutter_app/lib/domain/additional_cast.dart', import.meta.url);
const quoted = v => JSON.stringify(v);
const entries = fn => additions.map(c=>'  '+quoted(c.id)+': '+fn(c)+',').join('\n');
const dart = `// Generated by tool/export_characters.mjs. Edit the character sources instead.
// dart format off
import 'home_line.dart';

const availableCharacterCount = ${ids.length};
const additionalFallbacks = <String,String>{
${entries(c=>quoted(c.fallbackCharacterId))}
};
const additionalHome = <String,Map<HomeLine,List<String>>>{
${entries(c=>'{\n'+Object.entries(c.home).map(([k,v])=>'    HomeLine.'+k+': '+quoted(v)+',').join('\n')+'\n  }')}
};
const additionalAnalysis = <String,({String intro,String ending,String question,String finish})>{
${entries(c=>'('+Object.entries(c.analysis).map(([k,v])=>k+': '+quoted(v)).join(', ')+')')}
};
`;
for(const [path, value] of [[target,output],[generated,dart]]){
  if(process.argv.includes('--check')){
    if(fs.readFileSync(path,'utf8')!==value) throw Error('Non-reproducible '+path);
  } else fs.writeFileSync(path,value);
}
console.log(`${ids.length} characters / ${candidates} candidates / ${actualPaths.length} portraits / ${ids.length} selectable`);
