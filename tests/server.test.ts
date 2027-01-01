// The running server, from outside: what a stranger, a wrong clock or a broken request can and can't do.
import { spawn, type ChildProcess } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, expect, it } from 'vitest';

const PORT = 5391, at = `http://127.0.0.1:${PORT}`;
let server: ChildProcess;
beforeAll(async () => {
  const env = { ...process.env, PORT: String(PORT), MOCK: '1', APP_PASSWORD: 'test-only', DATA_DIR: fs.mkdtempSync(path.join(os.tmpdir(), 'ammarc-srv-')), SUPABASE_URL: '', SUPABASE_SERVICE_KEY: '', RENDER: '', RATE_PER_MIN: '200' };
  server = spawn(process.execPath, ['--import', 'tsx', 'server/index.ts'], { env, stdio: 'ignore' });
  for (let i = 0; i < 100; i++) {
    if (await fetch(`${at}/api/status`).then((r) => r.ok, () => false)) return;
    await new Promise((ok) => setTimeout(ok, 150));
  }
  throw new Error('server did not start');
}, 30_000);
afterAll(() => void server.kill());

const login = (password: string, ip: string) => fetch(`${at}/api/login`, { method: 'POST', headers: { 'Content-Type': 'application/json', 'cf-connecting-ip': ip }, body: JSON.stringify({ password }) });
let cookie = '';
const put = (url: string, body: unknown) => fetch(at + url, { method: 'PUT', headers: { 'Content-Type': 'application/json', cookie }, body: JSON.stringify(body) }).then((r) => r.json());

it('someone guessing passwords is stopped, and he can still sign in', async () => {
  const tries = await Promise.all(Array.from({ length: 8 }, () => login('nope', '203.0.113.9')));
  expect(tries.every((r) => r.status === 401)).toBe(true);
  expect((await login('test-only', '203.0.113.9')).status).toBe(429);
  const his = await login('test-only', '198.51.100.7');
  expect(his.status).toBe(200);
  cookie = his.headers.get('set-cookie')!.split(';')[0];
}, 15_000);

it('a broken request is not our failure, and nothing opens without signing in', async () => {
  const r = await fetch(`${at}/api/login`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{nope' });
  expect(r.status).toBe(400);
  expect((await (await fetch(`${at}/api/health`)).json()).failures24h).toBe(0);
  for (const u of ['/api/projects', '/api/backup', '/api/memory', '/files/12345678.png']) expect((await fetch(at + u)).status).toBe(401);
  const odd = await fetch(`${at}/api/jobs/toString`, { method: 'POST', headers: { 'Content-Type': 'application/json', cookie }, body: '{"id":"job-00001"}' });
  expect(odd.status).toBe(400);
});

it('a device with its clock years ahead does not block later saves', async () => {
  const p = (name: string, updatedAt: number) => ({ id: 'proj-clock', name, updatedAt, versions: [], current: null, messages: [], scene: { elements: [], marks: [] } });
  await put('/api/projects/proj-clock', p('ahead', Date.now() + 9e10));
  await new Promise((ok) => setTimeout(ok, 5));
  await put('/api/projects/proj-clock', p('later', Date.now()));
  expect((await (await fetch(`${at}/api/projects/proj-clock`, { headers: { cookie } })).json()).name).toBe('later');
  await put('/api/workshop/free', { at: Date.now() + 9e10, a: 1 });
  await new Promise((ok) => setTimeout(ok, 5));
  expect(await put('/api/workshop/free', { at: Date.now(), a: 2 })).toEqual({ ok: true });
});

it('building on top of a build: the change comes back through a job, and the old pieces stay exact', async () => {
  const job = async (id: string, body: unknown) => {
    const start = await fetch(`${at}/api/jobs/sketch`, { method: 'POST', headers: { 'Content-Type': 'application/json', cookie }, body: JSON.stringify({ id, body }) });
    expect(start.status).toBe(200);
    for (;;) {
      const j = await (await fetch(`${at}/api/jobs/${id}`, { headers: { cookie } })).json();
      if (j.state !== 'running') return j;
      await new Promise((ok) => setTimeout(ok, 50));
    }
  };
  const first = (await job('sketch-job-1', { image: null, hint: 'a pump house', lang: 'en' })).result;
  // A plant of 60 pieces, 30 m long, with a long name: more than the first version of this accepted.
  const big = { ...first, blocks: Array.from({ length: 60 }, (_, i) => ({ ...first.blocks[1], en: `Cooling water circulation pump base frame ${i}`, at: [i * 50, 0, 0] })) };
  const table = [{ uid: 'p7', name: 'Ladder', lo: [0, 0, 0], hi: [46, 302, 15] }];
  const j = await job('sketch-job-2', { image: null, hint: 'put a tank on top, with a ladder beside it. '.repeat(25), lang: 'en', draft: big, table });
  expect(j.state).toBe('done');
  expect(j.result.blocks.slice(0, 60)).toEqual(big.blocks);
  expect(j.result.blocks.length).toBe(61);
  expect(j.result.walls).toEqual(first.walls);
});

it('every other door: once the right way, once the wrong way', async () => {
  const call = async (method: string, url: string, b?: unknown) => {
    const r = await fetch(at + url, { method, headers: { cookie, ...(b === undefined ? {} : { 'Content-Type': 'application/json' }) }, body: b === undefined ? undefined : JSON.stringify(b) });
    const t = await r.text();
    return { status: r.status, body: t.startsWith('{') || t.startsWith('[') ? JSON.parse(t) : t };
  };
  const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
  const spoken = 'put a yellow handrail on the left side of the platform. '.repeat(50); // three minutes of talking
  const scene = { elements: [], marks: [] };
  const turn = { sentence: spoken, lang: 'en', base: png, overlay: null, w: 100, h: 100, scene, history: [{ role: 'user', text: spoken }], refs: [] };

  // Pictures go in and come back; only real pictures.
  const { file } = (await call('POST', '/api/files', { dataUrl: png })).body;
  expect((await fetch(`${at}/files/${file}`, { headers: { cookie } })).headers.get('content-type')).toContain('image/png');
  expect((await call('POST', '/api/files', { dataUrl: 'data:text/html;base64,AAAA' })).status).toBe(400);

  // A sentence becomes a plan, the plan a picture.
  const planned = await call('POST', '/api/turn', turn);
  expect(planned.status).toBe(200);
  const plan = planned.body.plan;
  const drawn = await call('POST', '/api/render', { plan, scene, image: png, mask: null, refs: [], size: '1024x1024' });
  expect(drawn.body).toContain('"type":"image"');
  expect((await call('POST', '/api/check', { sentence: spoken, plan, before: png, after: png, lang: 'en' })).body).toHaveProperty('ok');
  expect((await call('POST', '/api/part', { plan })).body.file).toMatch(/\.svg$/);

  // The Workshop's helpers.
  expect((await call('POST', '/api/sketch', { image: null, hint: spoken, lang: 'ar' })).body.can_make).toBe(true); // installed 1.8.0 asks here
  expect((await call('POST', '/api/part-from-photo', { image: png, hint: spoken.slice(0, 500), lang: 'en' })).status).toBe(200);
  expect((await call('POST', '/api/locate', { image: png, x: 50, y: 50, lang: 'en' })).body.found).toBe(true);
  expect((await call('POST', '/api/recognise', { image: png, lang: 'en' })).body).toHaveProperty('parts');
  expect((await call('POST', '/api/cutout', { image: png, size: '1024x1024' })).status).toBe(409); // demo: the app cuts by hand
  const pitch = await call('POST', '/api/pitch', { lang: 'en', history: [], before: null, after: null });
  expect(pitch.status).toBe(200);
  expect((await call('POST', '/api/email', { lang: 'en', pitches: [pitch.body] })).body).toHaveProperty('subject');
  for (const u of ['turn', 'render', 'check', 'part', 'sketch', 'part-from-photo', 'locate', 'recognise', 'cutout', 'pitch', 'email', 'models', 'parts'])
    expect((await call('POST', `/api/${u}`, { nonsense: 1 })).status, u).toBe(400);

  // What he saves is there afterwards, and gone when he removes it.
  await call('POST', '/api/parts', { file, name: 'My valve' });
  expect(JSON.stringify((await call('GET', '/api/parts')).body)).toContain('My valve');
  await call('DELETE', `/api/parts/${file}`);
  expect(JSON.stringify((await call('GET', '/api/parts')).body)).not.toContain('My valve');
  await call('PUT', '/api/folders', { name: 'Pump house', instructions: 'always DN100' });
  expect(JSON.stringify((await call('GET', '/api/folders')).body)).toContain('always DN100');
  expect((await call('GET', '/api/catalog')).body.items.length).toBeGreaterThan(10);
  expect((await call('GET', '/api/models')).status).toBe(200);

  // Deleted to the bin, brought back, then gone for good.
  const id = 'proj-bin', p = { id, name: 'Bin me', updatedAt: Date.now(), versions: [], current: null, messages: [], scene };
  const listed = async (u: string) => JSON.stringify((await call('GET', u)).body).includes(id);
  await call('PUT', `/api/projects/${id}`, p);
  await call('DELETE', `/api/projects/${id}`);
  expect([await listed('/api/projects'), await listed('/api/trash')]).toEqual([false, true]);
  expect((await call('POST', `/api/projects/${id}/restore`)).status).toBe(200);
  expect([await listed('/api/projects'), await listed('/api/trash')]).toEqual([true, false]);
  await call('DELETE', `/api/projects/${id}?forever=1`);
  expect([await listed('/api/projects'), await listed('/api/trash')]).toEqual([false, false]);
  expect((await call('POST', `/api/projects/${id}/restore`)).status).toBe(404);

  // Looking after it: nothing above counted as our failure, and the key check says it is a demo.
  expect((await call('GET', '/api/failures')).body).toEqual([]);
  expect((await call('GET', '/api/usage-log')).body.by.sketch.n).toBeGreaterThan(0);
  expect((await call('GET', '/api/keycheck')).body).toContain('Demo mode');
  expect((await fetch(`${at}/api/logout`, { method: 'POST' })).headers.get('set-cookie')).toContain('Max-Age=0');
}, 30_000);
