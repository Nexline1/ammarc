// Sketch-to-3D check against the real Claude (spends money): npx tsx evals/sketch.ts <dir> [name] [--fix]
// Reads <dir>/*.jpg, writes <name>.model.json. Then, from mobile/: flutter test --dart-define=OUT=<dir> test/sketch_test.dart
// draws <name>.png. Run again with --fix for the second pass (sketch + picture of the first model).
import '../server/env.ts';
import fs from 'node:fs';
import path from 'node:path';
import { sketchTo3D } from '../server/claude.ts';
import type { Model3D } from '../shared/types.ts';

const [dir, name] = process.argv.slice(2).filter((a) => !a.startsWith('--')), fix = process.argv.includes('--fix');
if (!dir) throw new Error('Give the folder with the sketches.');
const url = (f: string, type: string) => `data:image/${type};base64,${fs.readFileSync(f).toString('base64')}`;
for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.jpg') && (!name || x === `${name}.jpg`))) {
  const base = path.join(dir, f.slice(0, -4)), out = `${base}.model.json`, t = Date.now();
  const second = fix ? { draft: JSON.parse(fs.readFileSync(out, 'utf8')) as Model3D, render: url(`${base}.png`, 'png') } : {};
  try {
    const m = await sketchTo3D({ image: url(`${base}.jpg`, 'jpeg'), hint: '', lang: 'en', ...second });
    fs.writeFileSync(out, JSON.stringify(m, null, 1));
    console.log(`${f}: ${m.en}, ${m.blocks.length} blocks, ${m.walls.length} walls, ${m.pipes.length} pipes, ${m.parts.length} parts, sizes ${m.sizes}, ${Math.round((Date.now() - t) / 1000)} s. ${m.reply}`);
  } catch (e) {
    console.log(`${f}: FAILED ${(e as Error).message.slice(0, 300)}`);
  }
}
