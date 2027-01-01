// The real request code against a stand-in for Claude that thinks for a long time: thinking counts towards the limit,
// so a low limit cut the answer off and he got an error after a minute (1 Jan 2027).
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, expect, it } from 'vitest';

let thinks = 30000, server: http.Server, sketchTo3D: typeof import('../server/claude.ts').sketchTo3D;
const ANSWER = JSON.stringify({ can_make: true, reply: 'A box.', en: 'Box', ar: 'صندوق', sizes: 'guess', blocks: [], walls: [], roof: 'none', pipes: [], parts: [] });

beforeAll(async () => {
  server = http.createServer((q, s) => {
    let body = '';
    q.on('data', (d) => (body += d));
    q.on('end', () => {
      const r = JSON.parse(body), cut = r.max_tokens <= thinks, text = cut ? '' : ANSWER, stop_reason = cut ? 'max_tokens' : 'end_turn';
      const message = { id: 'm', type: 'message', role: 'assistant', model: r.model, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } };
      if (!r.stream) return s.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ ...message, content: [{ type: 'text', text }], stop_reason }));
      s.writeHead(200, { 'content-type': 'text/event-stream' });
      for (const e of [
        { type: 'message_start', message: { ...message, content: [], stop_reason: null } },
        { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } },
        { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text } },
        { type: 'content_block_stop', index: 0 },
        { type: 'message_delta', delta: { stop_reason, stop_sequence: null }, usage: { output_tokens: 1 } },
        { type: 'message_stop' },
      ]) s.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
      s.end();
    });
  }).listen(0, '127.0.0.1');
  await new Promise((r) => server.once('listening', r));
  process.env.ANTHROPIC_BASE_URL = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  process.env.ANTHROPIC_API_KEY = 'stand-in';
  ({ sketchTo3D } = await import('../server/claude.ts'));
});
afterAll(() => server.close());

const ask = { image: null, hint: 'a big machine', lang: 'en' as const };
it('a long think leaves room for the answer', async () => {
  expect((await sketchTo3D(ask)).en).toBe('Box');
  expect((await sketchTo3D(ask, () => {})).en).toBe('Box');
});
it('an answer that is cut off anyway says so plainly', async () => {
  thinks = 1e9;
  await expect(sketchTo3D(ask, () => {})).rejects.toThrow(/too long/);
});
