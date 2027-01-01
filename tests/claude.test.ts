// The real request code against a stand-in for Claude. Two faults he met on 1 Jan 2027: thinking counts towards the
// limit, so a low limit cut the answer off; and a whole plant in one request showed nothing for minutes.
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, beforeEach, expect, it } from 'vitest';

type Said = { thinks?: number; text: string; ms?: number; cutAt?: number; status?: number };
let claude: typeof import('../server/claude.ts'), server: http.Server, answer: (r: any, ask: string, kind: 'layout' | 'build' | 'edit') => Said;
let asked: string[] = [], now = 0, most = 0;

const box = (n: string) => ({ en: n, ar: n, base: 'box', outline: [], at: [0, 0, 0], w: 10, h: 10, d: 10, lying: 'no', top: 'straight', colour: 'grey', holes: [] });
const build = (...names: string[]) => JSON.stringify({ can_make: true, reply: 'Built.', en: 'Box', ar: 'صندوق', sizes: 'guess', blocks: names.map(box), walls: [], roof: 'none', pipes: [], parts: [] });
const layout = (...names: string[]) => JSON.stringify({ reply: 'Here is the plan.', en: 'Line', ar: 'خط', drop: [], machines: names.map((n, i) => ({ en: n, ar: n, does: 'x', at: [i * 300, 0, 0], w: 200, h: 200, d: 200 })), joins: [] });

beforeAll(async () => {
  server = http.createServer((q, s) => {
    let body = '';
    q.on('data', (d) => (body += d));
    q.on('end', async () => {
      const r = JSON.parse(body), props = r.output_config.format.schema.properties;
      const kind = props.machines ? 'layout' : props.drop ? 'edit' : 'build';
      asked.push(kind); most = Math.max(most, ++now);
      const a = answer(r, r.messages[0].content.map((c: any) => c.text ?? '').join('\n'), kind);
      if (a.status) { now--; return s.writeHead(a.status, { 'content-type': 'application/json' }).end(JSON.stringify({ type: 'error', error: { type: 'x', message: 'broken' } })); }
      const cut = a.cutAt !== undefined || (a.thinks ?? 0) >= r.max_tokens, text = a.cutAt !== undefined ? a.text.slice(0, a.cutAt) : cut ? '' : a.text;
      const half = Math.ceil(text.length / 2), send = (e: any) => s.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
      s.writeHead(200, { 'content-type': 'text/event-stream' });
      send({ type: 'message_start', message: { id: 'm', type: 'message', role: 'assistant', model: r.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } });
      send({ type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
      for (const t of [text.slice(0, half), text.slice(half)]) { send({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: t } }); await new Promise((d) => setTimeout(d, a.ms ?? 0)); }
      send({ type: 'content_block_stop', index: 0 });
      send({ type: 'message_delta', delta: { stop_reason: cut ? 'max_tokens' : 'end_turn', stop_sequence: null }, usage: { output_tokens: 5 } });
      send({ type: 'message_stop' });
      now--; s.end();
    });
  }).listen(0, '127.0.0.1');
  await new Promise((r) => server.once('listening', r));
  process.env.ANTHROPIC_BASE_URL = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  process.env.ANTHROPIC_API_KEY = 'stand-in';
  claude = await import('../server/claude.ts');
});
beforeEach(() => { asked = []; now = most = 0; });
afterAll(() => server.close());

const ask = { image: null, hint: 'a big machine', lang: 'en' as const };
const names = (m: { blocks: { en: string }[] }) => m.blocks.map((b) => b.en);

it('a long think leaves room for the answer', async () => {
  answer = (_r, _a, kind) => (kind === 'layout' ? { text: layout() } : { text: build('A'), thinks: 30000 });
  expect(names(await claude.sketchTo3D(ask))).toEqual(['A']);
});

it('an answer cut off before its first piece says so plainly; cut off later, what was built stays', async () => {
  answer = (_r, _a, kind) => (kind === 'layout' ? { text: layout() } : { text: '', thinks: 1e9 });
  await expect(claude.sketchTo3D(ask, () => {})).rejects.toThrow(/too long/);
  const text = build('A', 'B', 'C');
  answer = (_r, _a, kind) => (kind === 'layout' ? { text: layout() } : { text, cutAt: text.indexOf('"C"'), ms: 450 });
  const m = await claude.sketchTo3D(ask, () => {});
  expect(names(m).length).toBeGreaterThan(0);
  expect(m.reply).toMatch(/Tell me to finish/);
});

it('a whole line: the plan first, then every machine at the same time, on top of what stands there', async () => {
  const draft = JSON.parse(build('Pot'));
  answer = (_r, a, kind) => (kind === 'layout' ? { text: layout('M1', 'M2', 'M3', 'M4') } : { text: build(`${/number (\d)/.exec(a)![1]}a`, 'b'), ms: 200 });
  const seen: { reply: string; n: number }[] = [];
  let calls = 0;
  const m = await claude.sketchTo3D({ ...ask, draft }, (s) => seen.push({ reply: s.reply, n: s.blocks.length }), (n) => (calls += n));
  expect(seen[0]).toEqual({ reply: 'Here is the plan.', n: 1 }); // at once, with his pot still there
  expect(asked).toEqual(['layout', 'build', 'build', 'build', 'build']);
  expect(most).toBe(4);
  expect(calls).toBe(4);
  expect(names(m)).toEqual(['Pot', '1a', 'b', '2a', 'b', '3a', 'b', '4a', 'b']);
  expect(claude.lastBuild).toMatchObject({ app: 'new', ok: true, machines: 4, pieces: 9, tokens: 25 });
});

it('one machine failing keeps the others and names it; a failed layout builds in one piece', async () => {
  answer = (_r, a, kind) => (kind === 'layout' ? { text: layout('M1', 'M2') } : /number 2/.test(a) ? { text: '', status: 400 } : { text: build('ok') });
  const m = await claude.sketchTo3D(ask, () => {});
  expect(names(m)).toEqual(['ok']);
  expect(m.reply).toBe('Not finished: M2. Tell me to finish it.');
  answer = (_r, _a, kind) => (kind === 'layout' ? { text: '', status: 400 } : { text: build('one') });
  expect(names(await claude.sketchTo3D(ask, () => {}))).toEqual(['one']);
});
