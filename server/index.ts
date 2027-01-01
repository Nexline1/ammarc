import './env.ts';
import { createHmac, timingSafeEqual } from 'node:crypto';
import path from 'node:path';
import express, { type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { CheckRequest, CustomPart, PartFromPhotoRequest, SketchRequest, LocateRequest, CutoutRequest, RecogniseRequest, EmailRequest, Memory, PitchRequest, Plan, Project, RenderRequest, TurnRequest, BRAND } from '../shared/types.ts';
import { compilePrompt } from './compile.ts';
import { settle } from './prompts.ts';
import * as store from './store.ts';
import * as mock from './mock.ts';
import { downloads } from './download.ts';
import * as ops from './ops.ts';
import { CATEGORIES, ITEMS } from '../src/elements/catalog.ts';

const DEV = process.argv.includes('--dev');
const PORT = Number(process.env.PORT || 5180);
export const MOCK = process.env.MOCK === '1' || !process.env.ANTHROPIC_API_KEY || !process.env.OPENAI_API_KEY;
const PASSWORD = process.env.APP_PASSWORD || '';
const DAILY_IMAGE_CAP = Number(process.env.DAILY_IMAGE_CAP || 60);
const DAILY_CLAUDE_CAP = Number(process.env.DAILY_CLAUDE_CAP || 300);
const RATE_PER_MIN = Number(process.env.RATE_PER_MIN || 20);
// With real keys and no password, only this computer may reach it (paid endpoints must never be open on the network).
const HOST = process.env.HOST || (!MOCK && !PASSWORD ? '127.0.0.1' : '0.0.0.0');
// On a public host his plant photos and the paid endpoints must never be open: no password, no start.
if (process.env.RENDER && !PASSWORD) {
  console.error('Refusing to start: set APP_PASSWORD in the Render dashboard (Environment).');
  process.exit(1);
}

// Real clients load only when keys exist, so demo mode never touches the network.
const claude = MOCK ? null : await import('./claude.ts');
const images = MOCK ? null : await import('./images.ts');

const app = express();
app.disable('x-powered-by');
app.use((_req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'same-origin');
  res.setHeader('X-Frame-Options', 'SAMEORIGIN'); // no other site can show the app inside its own page
  next();
});

// ---------- Password gate (single user) ----------
const SECRET = process.env.SESSION_SECRET || createHmac('sha256', 'armature').update(PASSWORD).digest('hex');
const TOKEN = createHmac('sha256', SECRET).update('armature-session-v1').digest('hex');
const cookieToken = (req: Request) => /(?:^|;\s*)arm=([a-f0-9]{64})/.exec(req.headers.cookie || '')?.[1] || '';
const same = (a: string, b: string) => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));
const authed = (req: Request) => !PASSWORD || same(cookieToken(req), TOKEN);

// Wrong passwords are counted per address, so a stranger guessing can't lock him out; the higher total stops a
// crowd of addresses. Cloudflare (in front of Render) sets cf-connecting-ip itself.
const failures: { at: number; ip: string }[] = [];
/** His devices' clocks can be wrong: a time in the future would make every later save look old and be dropped. */
const notAhead = (at: number) => Math.min(at, Date.now());
app.post('/api/login', express.json(), async (req, res) => {
  const now = Date.now();
  const ip = String(req.headers['cf-connecting-ip'] || req.socket.remoteAddress || '');
  while (failures.length && now - failures[0].at > 15 * 60_000) failures.shift();
  if (failures.length >= 100 || failures.filter((f) => f.ip === ip).length >= 8) return res.status(429).json({ error: 'Too many wrong passwords — try again in 15 minutes.' });
  const pw = String(req.body?.password || '');
  if (!PASSWORD || same(createHmac('sha256', SECRET).update(pw).digest('hex'), createHmac('sha256', SECRET).update(PASSWORD).digest('hex'))) {
    const secure = req.secure || req.headers['x-forwarded-proto'] === 'https' ? '; Secure' : '';
    res.setHeader('Set-Cookie', `arm=${TOKEN}; HttpOnly; SameSite=Lax; Path=/; Max-Age=2592000${secure}`);
    return res.json({ ok: true });
  }
  failures.push({ at: now, ip });
  await new Promise((r) => setTimeout(r, 600));
  res.status(401).json({ error: 'Wrong password' });
});

app.get('/api/status', (req, res) => res.json({ mock: MOCK, auth: !!PASSWORD, authed: authed(req), brand: BRAND, cloudBackup: store.backedUp && store.backupOk }));

app.get('/api/health', (_req, res) => res.json({ ...ops.health(), lastBuild: claude?.lastBuild ?? null }));
app.post('/api/logout', (_req, res) => (res.setHeader('Set-Cookie', 'arm=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0'), res.json({ ok: true })));
app.use(['/api', '/files'], (req, res, next) => (authed(req) ? next() : res.status(401).json({ error: 'Sign in first' })));
downloads(app); // /app and /app/Ammarc.apk stay public: the phone app holds no secrets

// ---------- Rate + spend guards ----------
const hits: number[] = [];
const rate = (_req: Request, res: Response, next: NextFunction) => {
  const now = Date.now();
  while (hits.length && now - hits[0] > 60_000) hits.shift();
  if (hits.length >= RATE_PER_MIN) return res.status(429).json({ error: 'Too many requests — wait a minute.' });
  hits.push(now);
  next();
};
/** Daily spend guard. Call it after the body is validated, so malformed requests never use up a slot. */
class CapReached extends Error {}
function spend(kind: 'images' | 'claude') {
  if (MOCK) return;
  const cap = kind === 'images' ? DAILY_IMAGE_CAP : DAILY_CLAUDE_CAP;
  if (!store.takeSlot(kind, cap)) throw new CapReached(`Daily ${kind === 'images' ? 'image' : 'assistant'} limit (${cap}) reached — it resets at midnight UTC.`);
}

const json = express.json({ limit: '60mb' });
const body = <T extends z.ZodType>(schema: T, req: Request): z.infer<T> => schema.parse(req.body);

// ---------- Workshop tables ----------
const slot = (s: string) => (store.WORKSHOP_SLOTS as readonly string[]).includes(s) ? (s as (typeof store.WORKSHOP_SLOTS)[number]) : null;
app.get('/api/workshop/:slot', (req, res) => {
  const s = slot(req.params.slot);
  return s ? res.json(store.getWorkshop(s)) : res.status(404).json({ error: 'No such table' });
});
app.put('/api/workshop/:slot', json, async (req, res) => {
  const s = slot(req.params.slot), at = notAhead(Number(req.body?.at));
  if (!s || !Number.isFinite(at)) return res.status(400).json({ error: 'Bad table' });
  if (notAhead(store.getWorkshop(s)?.at ?? 0) > at) return res.json({ ok: true, kept: 'newer' }); // an older device never overwrites newer work
  await store.putWorkshop(s, { ...req.body, at });
  res.json({ ok: true });
});

// ---------- Backup file (Settings → Backup) ----------
app.get('/api/backup', async (_req, res) => {
  const day = new Date().toISOString().slice(0, 10);
  res.setHeader('Content-Disposition', `attachment; filename="ammarc-backup-${day}.json"`);
  res.json(await store.exportAll());
});
app.post('/api/backup', express.json({ limit: '1gb' }), async (req, res) => {
  try { res.json(await store.importAll(req.body)); } catch (e) { res.status(400).json({ error: (e as Error).message }); }
});

// ---------- Files ----------
app.get('/files/:name', async (req, res) => {
  const p = await store.restoreFile(req.params.name);
  if (!p) return res.status(404).end();
  res.setHeader('Cache-Control', 'private, max-age=31536000, immutable');
  res.setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'"); // an SVG opened directly can't run anything
  // dotfiles: 'allow' because DATA_DIR may sit in a dot-folder; the name itself is already validated by safeId.
  res.sendFile(p, { dotfiles: 'allow' }, (err) => err && !res.headersSent && res.status(404).end());
});
app.post('/api/files', json, async (req, res) => {
  const { dataUrl } = body(z.object({ dataUrl: z.string().regex(/^data:image\/(png|jpeg|webp);base64,/) }), req);
  const ext = dataUrl.startsWith('data:image/png') ? 'png' : dataUrl.startsWith('data:image/webp') ? 'webp' : 'jpg';
  res.json({ file: await store.saveFile(Buffer.from(dataUrl.slice(dataUrl.indexOf(',') + 1), 'base64'), ext) });
});

// ---------- Projects + memory ----------
app.get('/api/projects', (_req, res) => res.json(store.listProjects()));
app.get('/api/projects/:id', (req, res) => {
  const p = store.getProject(req.params.id);
  return p ? res.json(p) : res.status(404).json({ error: 'Not found' });
});
app.put('/api/projects/:id', json, async (req, res) => {
  const p = body(Project, req);
  if (p.id !== req.params.id) return res.status(400).json({ error: 'id mismatch' });
  // A late, older save must never overwrite a newer one (it would drop the newest pictures from the chat).
  p.updatedAt = notAhead(p.updatedAt);
  const had = store.getProject(p.id);
  if (had?.deletedAt) return res.json({ ok: true, stale: true }); // a late save must not pull it out of the bin
  if (had && notAhead(had.updatedAt) > p.updatedAt) return res.json({ ok: true, stale: true });
  await store.putProject(p);
  res.json({ ok: true });
});
// Delete moves to the recycle bin; ?forever=1 (from the bin) removes it and its pictures.
app.delete('/api/projects/:id', async (req, res) => {
  await (req.query.forever ? store.deleteProject(req.params.id) : store.trashProject(req.params.id));
  res.json({ ok: true });
});
app.post('/api/projects/:id/restore', async (req, res) => {
  res.status((await store.restoreProject(req.params.id)) ? 200 : 404).json({ ok: true });
});
app.get('/api/trash', async (_req, res) => res.json(await store.listTrash()));
app.get('/api/memory', (_req, res) => res.json(store.getMemory()));
app.put('/api/memory', json, async (req, res) => {
  await store.putMemory(body(Memory, req));
  res.json({ ok: true });
});

// ---------- The loop: plan -> render -> check ----------
app.post('/api/turn', rate, json, async (req, res) => {
  const turn = body(TurnRequest, req);
  spend('claude');
  const plan = settle(turn, claude ? await claude.planTurn(turn, store.getMemory()) : mock.mockPlan(turn));
  res.json({ plan, prompt: compilePrompt(plan, turn.scene) });
});

app.post('/api/render', rate, json, async (req, res) => {
  const r = body(RenderRequest, req);
  spend('images');
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  const send = (ev: object) => res.write(`data: ${JSON.stringify(ev)}\n\n`);
  try {
    const events = images ? images.render(r.plan, compilePrompt(r.plan, r.scene, r.refs.length), r.image, r.mask, r.refs, r.size) : mock.mockRender(r.image);
    for await (const ev of events) send(ev);
  } catch (e) {
    ops.fail('render', e);
    send({ type: 'error', message: (e as Error).message });
  }
  res.end();
});

// ---------- Jobs: long calls the phone can walk away from ----------
// The phone starts a job and polls it. Switching apps, a call or a dropped connection only pauses the polling;
// the work carries on here and the result waits (30 minutes) until the phone comes back for it.
type Job = { state: 'running' | 'done' | 'error'; n: number; partial?: string; result?: unknown; error?: string; at: number };
const jobs = new Map<string, Job>();
const JOB_RUNNERS = {
  turn: (b: unknown) => {
    const turn = TurnRequest.parse(b);
    spend('claude');
    return async () => {
      const plan = settle(turn, claude ? await claude.planTurn(turn, store.getMemory()) : mock.mockPlan(turn));
      // Installed apps up to 1.6.0 jump to the sketch page on any reply without choices. One choice keeps him in
      // the chat, so the fix reaches his phone without a reinstall. ponytail: drop once everyone has 1.6.1+.
      if (plan.action === 'reply' && plan.assumptions.length === 0) {
        const ar = (claude ? claude.langOf(turn.sentence, turn.lang) : turn.lang) === 'ar', asks = plan.reply.trim().endsWith('?') || plan.reply.trim().endsWith('؟');
        const t = asks ? (ar ? 'مو متأكد، اختار انت' : "Not sure, you choose") : (ar ? 'تمام' : 'Got it');
        plan.assumptions.push({ text: t, alt: t });
      }
      const saving = plan.rule_suggestion ? store.learnRule(plan.rule_suggestion) : null; // null: nothing new to learn
      const learned = saving ? await saving.then(() => true, () => false) : false;
      return { plan, prompt: compilePrompt(plan, turn.scene), learned };
    };
  },
  render: (b: unknown, job: Job) => {
    const r = RenderRequest.parse(b);
    spend('images');
    return async () => {
      const events = images ? images.render(r.plan, compilePrompt(r.plan, r.scene, r.refs.length), r.image, r.mask, r.refs, r.size) : mock.mockRender(r.image);
      let final: string | undefined;
      for await (const ev of events) {
        if (ev.type === 'error') throw new Error(ev.message);
        if (ev.type === 'partial') (job.partial = ev.b64, job.n++);
        else final = ev.b64;
      }
      if (!final) throw new Error('No image came back.');
      return { b64: final };
    };
  },
  sketch: (b: unknown, job: Job) => {
    const r = SketchRequest.parse(b);
    spend('claude');
    return async () => (claude ? claude.sketchTo3D(r, (m) => (job.partial = JSON.stringify(m), job.n++), (n) => { while (n--) spend('claude'); }) : mock.mockSketch(r));
  },
};
app.post('/api/jobs/:kind', rate, json, (req, res) => {
  const kind = req.params.kind as keyof typeof JOB_RUNNERS;
  const id = String(req.body?.id ?? '');
  if (!Object.hasOwn(JOB_RUNNERS, kind) || !store.safeId(id)) return res.status(400).json({ error: 'Invalid request' });
  if (jobs.has(id)) return res.json({ id }); // a retried start (the first one did arrive): same job, not a second bill
  for (const [k, j] of jobs) if (Date.now() - j.at > 30 * 60_000) jobs.delete(k);
  const job: Job = { state: 'running', n: 0, at: Date.now() };
  const run = JOB_RUNNERS[kind](req.body.body, job); // bad input and spend caps answer now, before the job exists
  jobs.set(id, job);
  ops.timed<unknown>(kind, run).then(
    (r) => Object.assign(job, { state: 'done', result: r, partial: undefined }),
    (e: Error) => (ops.fail(`job ${kind}`, e), Object.assign(job, { state: 'error', error: e.message, partial: undefined })),
  );
  res.json({ id });
});
app.get('/api/jobs/:id', (req, res) => {
  const j = jobs.get(req.params.id);
  if (!j) return res.status(404).json({ error: 'gone' });
  const seen = Number(req.query.seen ?? -1);
  res.json({ state: j.state, n: j.n, partial: j.n > seen ? j.partial : undefined, result: j.result, error: j.error });
});

// What failed lately, with messages (signed in only), and the usage log summary.
app.get('/api/failures', (_req, res) => res.json(ops.failures()));
app.get('/api/usage-log', (_req, res) => {
  const ev = store.getEvents(), by: Record<string, { n: number; failed: number; avgS: number }> = {};
  for (const e of ev) {
    const k = (by[e.kind] ??= { n: 0, failed: 0, avgS: 0 });
    k.avgS = (k.avgS * k.n + e.ms / 1000) / (k.n + 1);
    k.n++;
    if (!e.ok) k.failed++;
  }
  res.json({ since: ev[0]?.at ?? null, by });
});

// Project instructions (Projects page → Instructions).
app.get('/api/folders', (_req, res) => res.json(store.getFolders()));
app.put('/api/folders', json, async (req, res) => {
  const { name, instructions } = body(z.object({ name: z.string().min(1).max(80), instructions: z.string().max(4000) }), req);
  await store.putFolder(name, instructions);
  res.json({ ok: true });
});

// His own Workshop parts. Photo → shapes is one Claude call; saving is separate, after he has seen it.
app.get('/api/models', (_req, res) => res.json(store.getModels()));
app.post('/api/models', json, async (req, res) => {
  await store.putModel(body(CustomPart, req));
  res.json({ ok: true });
});
app.post('/api/part-from-photo', rate, json, async (req, res) => {
  const r = body(PartFromPhotoRequest, req);
  spend('claude');
  res.json(claude ? await claude.partFromPhoto(r.image, r.hint, r.lang) : mock.mockPartFromPhoto(r.hint, r.lang));
});

app.post('/api/sketch', rate, json, async (req, res) => {
  // Apps up to 1.8.0 ask here and wait; newer ones start a 'sketch' job, which a dropped connection can't lose.
  const r = body(SketchRequest, req);
  spend('claude');
  res.json(claude ? await claude.sketchTo3D(r) : mock.mockSketch(r));
});

app.post('/api/locate', rate, json, async (req, res) => {
  const l = body(LocateRequest, req);
  spend('claude');
  res.json(claude ? await claude.locate(l.image, l.x, l.y, l.lang) : mock.mockLocate(l.x, l.y, l.lang));
});

app.post('/api/check', rate, json, async (req, res) => {
  const c = body(CheckRequest, req);
  spend('claude');
  const lang = claude ? claude.langOf(c.sentence, c.lang) : c.lang;
  const r = claude ? await claude.checkResult(c.sentence, c.plan, c.before, c.after, lang) : mock.mockCheck();
  // Never redraw on its own: the app auto-fixes whenever fix is set, and that redrew good pictures and overrode him.
  // He gets the honest note and decides; "fix it" works because the note is in the conversation.
  if (!r.ok && r.issue) res.json({ ...r, issue: `${r.issue} ${lang === 'ar' ? 'قول «صلّحها» وأعيدها.' : 'Say "fix it" and I\'ll redo it.'}`, fix: '' });
  else res.json(r);
});

app.post('/api/pitch', rate, json, async (req, res) => {
  const p = body(PitchRequest, req);
  spend('claude');
  res.json(claude ? await claude.draftPitch(p.lang, p.history, p.before, p.after) : mock.mockPitch(p.lang, p.history));
});

app.post('/api/email', rate, json, async (req, res) => {
  const e = body(EmailRequest, req);
  spend('claude');
  res.json(claude ? await claude.draftEmail(e.lang, e.pitches) : mock.mockEmail(e.lang, e.pitches));
});

// One piece of equipment, marked by a red dot, cut out onto a transparent background.
app.post('/api/cutout', rate, json, async (req, res) => {
  const c = body(CutoutRequest, req);
  if (!images) return res.status(409).json({ error: 'demo' }); // demo mode: the client falls back to the lasso
  spend('images');
  res.json({ b64: await images.cutout(c.image, c.size) });
});

// His photo -> the Workshop parts it shows.
app.post('/api/recognise', rate, json, async (req, res) => {
  const r = body(RecogniseRequest, req);
  spend('claude');
  res.json(claude ? await claude.recogniseParts(r.image, r.lang) : mock.mockRecognise(r.lang));
});

// The element library for the native app (the website bundles the same list).
app.get('/api/catalog', (_req, res) => res.json({ categories: CATEGORIES, items: ITEMS }));

app.get('/api/parts',(_req, res) => res.json(store.getParts()));
app.post('/api/parts', json, async (req, res) => {
  await store.addPart(body(z.object({ file: z.string(), name: z.string().min(1).max(60) }), req));
  res.json({ ok: true });
});
app.delete('/api/parts/:file', async (req, res) => {
  await store.removePart(req.params.file);
  res.json({ ok: true });
});
app.post('/api/part', rate, json, async (req, res) => {
  const { plan, photo } = body(z.object({ plan: Plan, photo: z.string().startsWith('data:image/').max(30_000_000).nullish() }), req);
  spend('images');
  const name = (plan.part_name || plan.items[0]?.what || 'Part').slice(0, 60);
  const file = images ? await store.saveFile(await images.makePart(plan, photo), 'png') : await store.saveFile(Buffer.from(mock.mockPartSvg(name)), 'svg');
  await store.addPart({ file, name });
  res.json({ file, name });
});

// Key check, for a phone: sign in to the app, then open /api/keycheck. A tick or a cross per key and model, with the reason.
app.get('/api/keycheck', rate, async (_req, res) => {
  const rows = MOCK
    ? [['Demo mode: one or both keys are missing in Render', 'ANTHROPIC_API_KEY and OPENAI_API_KEY must both be set'] as const]
    : [...(await claude!.checkModels()), ...(await images!.checkModels())];
  const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
  res.type('html').send(`<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><title>Ammarc key check</title>
<body style="font:16px/1.5 system-ui;background:#F4EEDF;color:#16191D;padding:20px;max-width:560px;margin:auto"><h2>Ammarc key check</h2>
${rows.map(([name, err]) => `<p style="padding:12px 14px;border-radius:12px;background:${err ? '#F9DCD5' : '#DDEFD9'}">${err ? '✗' : '✓'} <b>${esc(name)}</b>${err ? `<br><small>${esc(err)}</small>` : ''}</p>`).join('')}
<p><small>✓ = the key works and can use that model. ✗ = see the reason; images and voice need OpenAI, planning needs Claude.</small></p>`);
});

app.post('/api/transcribe', rate, express.raw({ type: 'audio/*', limit: '15mb' }), async (req, res) => {
  const lang = String(req.query.lang || 'en');
  if (!Buffer.isBuffer(req.body) || !req.body.length) return res.status(400).json({ error: 'No audio' });
  spend('claude');
  const audio = req.body, mime = req.headers['content-type'] || 'audio/webm';
  res.json({ text: images ? await ops.timed('transcribe', () => images.transcribe(audio, mime)) : mock.mockTranscribe(lang) });
});

app.use('/api', (_req, res) => res.status(404).json({ error: 'Not found' }));

// ---------- Client ----------
if (DEV) {
  const { createServer } = await import('vite');
  const vite = await createServer({ server: { middlewareMode: true }, appType: 'spa' });
  app.use(vite.middlewares);
} else {
  const dist = path.resolve('dist');
  // The native Flutter app's web build (iPhone: Safari → Add to Home Screen). Built by mobile/tool/build-web.sh.
  // The app used to be cached offline-first by a service worker, so a phone's home-screen app could keep
  // showing an old version. This replacement worker clears that cache, removes itself and reloads the page once.
  app.get('/m/flutter_service_worker.js', (_req, res) => {
    res.setHeader('Cache-Control', 'no-cache');
    res.type('application/javascript').send(`self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil((async () => {
  for (const k of await caches.keys()) await caches.delete(k);
  await self.registration.unregister();
  for (const c of await self.clients.matchAll({ type: 'window' })) c.navigate(c.url);
})()));`);
  });
  app.use('/m', express.static(path.join(dist, 'm'), { maxAge: 0 })); // revalidate: Flutter's file names don't change between builds
  // The main address opens the new app; the older desktop editor stays at /classic (temporary redirect, easy to undo).
  app.get('/', (_req, res) => res.redirect(302, '/m/'));
  app.use(express.static(dist, { index: false, maxAge: '1h' }));
  app.get('/{*splat}', (_req, res) => res.sendFile(path.join(dist, 'index.html')));
}

app.use((err: Error, req: Request, res: Response, _next: NextFunction) => {
  // A request that is broken or too big is the sender's mistake (Express says so in err.status): not a failure of
  // ours, so it must not raise the alarm. Our own failures are logged in full and answered without details.
  // Claude's and OpenAI's errors carry a status too (no credit, too busy), and a requestID: those are ours to hear about.
  const theirs = 'requestID' in err ? 500 : (err as { status?: number }).status ?? 500;
  const status = err instanceof z.ZodError ? 400 : err instanceof CapReached ? 429 : theirs >= 400 && theirs < 500 ? theirs : 500;
  if (status === 500) ops.fail(`${req.method} ${req.path}`, err);
  if (!res.headersSent) res.status(status).json({ error: status === 429 ? err.message : status === 500 ? 'Something went wrong on the server.' : 'Invalid request' });
});

// A stray failed promise (a backup, a log write) must never take the server down mid-job: log it and carry on.
process.on('unhandledRejection', (e) => ops.fail('unhandled', e));

if (store.backedUp) {
  // Without his saved work the app must not open: it would start empty and save that over the good copy. Stopping
  // lets Render start it again; an older version keeps answering meanwhile.
  for (let i = 1; ; i++) {
    try {
      console.log(`Backup: restored ${await store.restore()} project files from Supabase`);
      break;
    } catch (e) {
      ops.fail('backup restore', e);
      if (i === 5) process.exit(1);
      await new Promise((ok) => setTimeout(ok, 5000 * i));
    }
  }
  setInterval(store.ping, 24 * 3600 * 1000).unref();
}
else if (process.env.RENDER) console.error('No SUPABASE_URL / SUPABASE_SERVICE_KEY: pictures and projects are lost on every restart.');

app.listen(PORT, HOST, () => {
  console.log(`${BRAND.name} on http://localhost:${PORT}${MOCK ? '  (demo mode: no API keys)' : ''}`);
  if (HOST === '127.0.0.1') console.log('  Real API keys and no APP_PASSWORD: only this computer can open it. Set APP_PASSWORD to use it from a phone.');
});
