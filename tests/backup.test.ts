// Render's free disk is wiped on every restart: everything must come back from the Supabase backup.
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, expect, it, vi } from 'vitest';

let slow = (_key: string, _body: Buffer) => 0; // ms before a copy lands
let broken = ''; // a file whose download fails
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
    if (req.method === 'POST') {
      const b = Buffer.concat(chunks);
      return void setTimeout(() => (bucket.set(key, b), res.writeHead(200).end('{}')), slow(key, b));
    }
    if (req.method === 'DELETE') return (bucket.delete(key), res.writeHead(200).end('{}'));
    if (key === broken) return res.writeHead(503).end();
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

it('a deleted idea waits in the bin with its pictures, comes back, and is gone after 30 days', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const file = await store.saveFile(Buffer.from('binned'), 'png');
  await store.putProject({ id: 'bin-00001', name: 'bin', updatedAt: 1, versions: [{ id: 'v0abcdef', file, note: 'photo', parent: null, at: 1 }], current: 'v0abcdef', messages: [], scene: { elements: [], marks: [] } } as never);
  const listed = () => store.listProjects().some((p) => p.id === 'bin-00001');
  await store.trashProject('bin-00001');
  expect(listed()).toBe(false);
  expect((await store.listTrash()).map((p) => p.id)).toContain('bin-00001');
  expect(bucket.has(`files/${file}`)).toBe(true);
  expect(await store.restoreProject('bin-00001')).toBe(true);
  expect(listed()).toBe(true);
  await store.putProject({ ...store.getProject('bin-00001')!, deletedAt: Date.now() - 31 * 864e5 });
  expect(await store.listTrash()).toEqual([]);
  expect(store.getProject('bin-00001')).toBeNull();
  expect(bucket.has(`files/${file}`)).toBe(false);
});

it('two quick saves reach the backup in order, and a deleted idea stays deleted', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  const p = (n: number) => ({ id: 'proj-0009', name: `save ${n}`, updatedAt: n, versions: [], current: null, messages: [], scene: { elements: [], marks: [] } }) as never;
  slow = (_k, b) => (b.includes('save 1') ? 80 : 0); // the older copy is the slow one
  try {
    await Promise.all([store.putProject(p(1)), store.putProject(p(2))]);
    expect(bucket.get('projects/proj-0009.json')!.toString()).toContain('save 2');
    slow = () => 60;
    const late = store.putProject(p(3));
    await Promise.all([late, store.deleteProject('proj-0009')]);
    expect(bucket.has('projects/proj-0009.json')).toBe(false);
  } finally {
    slow = () => 0;
  }
});

it('a start without his rules is refused, not saved over the good copy', async () => {
  vi.resetModules();
  const store = await import('../server/store.ts');
  await store.learnRule('Handles are always red.');
  broken = 'memory.json';
  try {
    await expect(store.restore()).rejects.toThrow('memory.json');
  } finally {
    broken = '';
  }
}, 15_000);
