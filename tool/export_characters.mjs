// Regenerate the Flutter catalog from the existing source; never rewrite artwork.
import fs from 'node:fs';
import vm from 'node:vm';
const source = fs.readFileSync(new URL('../src/constants/characters.ts', import.meta.url), 'utf8');
const extract = (name, ending) => {
  const match = source.match(new RegExp(`export const ${name}[^=]*= ([\\s\\S]*?)${ending}`));
  if (!match) throw Error(`Missing ${name}`);
  return vm.runInNewContext(`(${match[1]})`, Object.create(null), {timeout: 1000});
};
const characters = extract('CHARACTERS', ';\\s*export const SPEECH_SETS');
const speech = extract('SPEECH_SETS', ';\\s*$');
if (characters.length !== 20 || !speech.leon || !speech.hana) throw Error('Unexpected catalog');
const target = new URL('../flutter_app/assets/characters.json', import.meta.url);
fs.writeFileSync(target, JSON.stringify({characters, speech}, null, 2) + '\n');
console.log(`Exported ${characters.length} characters; ${Object.keys(speech).length} speech sets.`);

const packaged = new URL('../flutter_app/assets/characters/', import.meta.url);
fs.mkdirSync(packaged, {recursive:true});
for (const character of characters) {
  for (const expression of ['normal','happy','worry']) {
    const name = `${character.id}_${expression}.png`;
    fs.copyFileSync(new URL(`../assets/characters/${name}`, import.meta.url), new URL(name, packaged));
  }
}
console.log('Packaged 60 unchanged character images for both native bundles.');
