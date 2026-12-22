// The running server, from outside: what a stranger, a wrong clock or a broken request can and can't do.
import { spawn, type ChildProcess } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, expect, it } from 'vitest';

const PORT = 5391, at = `http://127.0.0.1:${PORT}`;
let server: ChildProcess;
beforeAll(async () => {
  const env = { ...process.env, PORT: String(PORT), MOCK: '1', APP_PASSWORD: 'test-only', DATA_DIR: fs.mkdtempSync(path.join(os.tmpdir(), 'ammarc-srv-')), SUPABASE_URL: '', SUPABASE_SERVICE_KEY: '', RENDER: '' };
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
