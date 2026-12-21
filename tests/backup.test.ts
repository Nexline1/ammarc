// Render's free disk is wiped on every restart: everything must come back from the Supabase backup.
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, expect, it, vi } from 'vitest';

const bucket = new Map<string, Buffer>(); // a tiny stand-in for Supabase Storage's three endpoints
const fake = http.createServer((req, res) => {
  const chunks: Buffer[] = [];
  req.on('data', (c) => chunks.push(c)).on('end', () => {
    const url = decodeURIComponent(req.url!);
    if (req.headers.authorization !== 'Bearer k') return res.writeHead(401).end();
    if (url.startsWith('/storage/v1/object/list/ammarc')) {
      const { prefix } = JSON.parse(Buffer.concat(chunks).toString());
      const pre = prefix ? `${prefix}/` : '';
      const names = [...bucket.keys()].filter((k) => k.startsWith(pre) && !k.slice(pre.length).includes('/')).map((k) => ({ name: k.slice(pre.length) }));
      return res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(names));
    }
    const key = url.replace('/storage/v1/object/ammarc/', '');
    if (req.method === 'POST') return (bucket.set(key, Buffer.concat(chunks)), res.writeHead(200).end('{}'));
    if (req.method === 'DELETE') return (bucket.delete(key), res.writeHead(200).end('{}'));
    const b = bucket.get(key);
    return b ? res.writeHead(200).end(b) : res.writeHead(404).end();
  });
});

let dir: string;
beforeAll(async () => {
  await new Promise<void>((ok) => fake.listen(0, ok));
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'armature-backup-'));
  Object.assign(process.env, { DATA_DIR: dir, SUPABASE_URL: `http://127.0.0.1:${(fake.address() as { port: number }).port}`, SUPABASE_SERVICE_KEY: 'k' });
});
afterAll(() => fake.close());

it('a wiped disk gets every picture and project back', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const png = Buffer.from('fake-png-bytes');
  const name = await store.saveFile(png, 'png');
  const project = { id: 'proj-0001', name: 'Door', updatedAt: 1, versions: [{ id: 'v1abcdef', file: name, note: 'photo', parent: null, at: 1 }], current: 'v1abcdef', messages: [], scene: { elements: [], marks: [] } };
  await store.putProject(project as never);
  expect(bucket.has(`files/${name}`) && bucket.has('projects/proj-0001.json')).toBe(true);

  fs.rmSync(dir, { recursive: true, force: true }); // the restart
  vi.resetModules();
  const fresh = await import('../server/store.ts');
  expect(fresh.getProject('proj-0001')).toBeNull();
  expect(await fresh.restore()).toBe(1);
  expect(fresh.getProject('proj-0001')?.versions[0].file).toBe(name);
  expect(fs.readFileSync((await fresh.restoreFile(name))!)).toEqual(png);
  expect(await fresh.restoreFile('missing-file.png')).toBeNull();
});

it('learns a rule from a correction once, and keeps his own rules', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const before = store.getMemory().rules.length;
  await store.learnRule('Keep the handrail yellow.');
  expect(store.learnRule('keep the handrail  YELLOW')).toBeNull(); // same rule, other spelling
  expect(store.getMemory().rules).toHaveLength(before + 1);
  for (let i = 0; i < 45; i++) await store.learnRule(`Learned rule number ${i}`);
  const rules = store.getMemory().rules;
  expect(rules.filter((r) => r.id.startsWith('L'))).toHaveLength(40);
  expect(rules.filter((r) => !r.id.startsWith('L'))).toHaveLength(before); // seeded rules all still there
});

it('the backup file brings everything back after a wipe, with no cloud set up, and never overwrites newer work', async () => {
  const { SUPABASE_URL, SUPABASE_SERVICE_KEY } = process.env;
  delete process.env.SUPABASE_URL;
  delete process.env.SUPABASE_SERVICE_KEY;
  try {
    vi.resetModules();
    const store = await import('../server/store.ts');
    const png = Buffer.from('another-png');
    const name = await store.saveFile(png, 'png');
    const project = { id: 'proj-0002', name: 'Tank', updatedAt: 5, versions: [{ id: 'v2abcdef', file: name, note: 'photo', parent: null, at: 1 }], current: 'v2abcdef', messages: [], scene: { elements: [], marks: [] } };
    await store.putProject(project as never);
    await store.learnRule('Tanks stay grey.');
    await store.putWorkshop('free', { at: 7, a: { parts: ['pipe'] } } as never);
    const file = JSON.parse(JSON.stringify(await store.exportAll())); // what the phone downloads

    fs.rmSync(dir, { recursive: true, force: true }); // the wipe
    vi.resetModules();
    const fresh = await import('../server/store.ts');
    expect(fresh.getProject('proj-0002')).toBeNull();
    const got = await fresh.importAll(file);
    expect(got.ideas).toBeGreaterThanOrEqual(1);
    expect(fresh.getProject('proj-0002')?.name).toBe('Tank');
    expect(fs.readFileSync(fresh.filePath(name)!)).toEqual(png);
    expect(fresh.getMemory().rules.some((r) => r.text === 'Tanks stay grey.')).toBe(true);
    expect(fresh.getWorkshop('free')?.at).toBe(7); // his Workshop table comes back too

    await fresh.putProject({ ...project, name: 'Tank v2', updatedAt: 9 } as never); // newer work since the backup
    await fresh.importAll(file);
    expect(fresh.getProject('proj-0002')?.name).toBe('Tank v2');
    await expect(fresh.importAll({ hello: 1 })).rejects.toThrow('not an Ammarc backup');
  } finally {
    Object.assign(process.env, { SUPABASE_URL, SUPABASE_SERVICE_KEY });
  }
});

it('his own Workshop parts come back after a wipe, and a backup file carries them', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const pump = { id: 'my-pump-1234', en: 'Pump', ar: 'مضخة', w: 120, h: 70, d: 50, shapes: [{ shape: 'box', axis: 'y', at: [0, 35, 0], size: [120, 70, 50], colour: 'blue' }], nozzles: [], hidden: false, at: 1 } as const;
  await store.putModel(pump as never);
  await store.putModel({ ...pump, en: 'Feed pump', at: 2 } as never); // same id: replaced, not doubled
  expect(store.getModels().map((m) => m.en)).toEqual(['Feed pump']);
  const file = await store.exportAll();
  fs.rmSync(dir, { recursive: true, force: true });
  vi.resetModules();
  const fresh = await import('../server/store.ts');
  await fresh.restore();
  expect(fresh.getModels()[0]?.en).toBe('Feed pump');
  await fresh.importAll(file);
  expect(fresh.getModels().length).toBe(1);
});

it('a cylinder written as [diameter, length, 0] is a valid part', async () => {
  const { CustomPart } = await import('../shared/types.ts');
  expect(CustomPart.safeParse({ id: 'my-pump-5678', en: 'Pump', ar: 'مضخة', w: 100, h: 50, d: 50, shapes: [{ shape: 'cylinder', axis: 'x', at: [0, 25, 0], size: [40, 80, 0], colour: 'blue' }], nozzles: [] }).success).toBe(true);
});

it('deleting an idea removes it and its own pictures for good, but not a picture another idea uses', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const mine = await store.saveFile(Buffer.from('mine'), 'png'), shared = await store.saveFile(Buffer.from('shared'), 'png');
  const idea = (id: string, files: string[]) => ({ id, name: id, updatedAt: 1, versions: files.map((file, i) => ({ id: `v${i}abcdef`, file, note: 'photo', parent: null, at: 1 })), current: 'v0abcdef', messages: [], scene: { elements: [], marks: [] } });
  await store.putProject(idea('gone-0001', [mine, shared]) as never);
  await store.putProject(idea('kept-0001', [shared]) as never);
  await store.deleteProject('gone-0001');
  expect(store.getProject('gone-0001')).toBeNull();
  expect(bucket.has('projects/gone-0001.json') || bucket.has(`files/${mine}`)).toBe(false);
  expect(fs.existsSync(store.filePath(mine)!)).toBe(false);
  expect(bucket.has(`files/${shared}`) && fs.existsSync(store.filePath(shared)!)).toBe(true);
});
