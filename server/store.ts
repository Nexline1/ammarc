// Disk store under DATA_DIR: files/ (images), projects/ (JSON), memory.json, usage.json.
import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { CustomPart, Memory, Project } from '../shared/types.ts';

export const DATA_DIR = path.resolve(process.env.DATA_DIR || 'data');
const FILES = path.join(DATA_DIR, 'files');
const PROJECTS = path.join(DATA_DIR, 'projects');
for (const d of [FILES, PROJECTS]) fs.mkdirSync(d, { recursive: true });

const ID = /^[a-z0-9-]{8,64}(\.(png|jpg|svg|webp))?$/;
export const safeId = (id: string) => ID.test(id);

// ---------- Backup: Supabase Storage (free) ----------
// Render's free plan wipes the disk on every restart, sleep and deploy. The disk stays the working copy; every write
// is also kept in a private Supabase bucket, project data comes back from it at boot and pictures on first request.
const SB = process.env.SUPABASE_URL?.replace(/\/$/, '');
const SB_KEY = process.env.SUPABASE_SERVICE_KEY;
const BUCKET = process.env.SUPABASE_BUCKET || 'ammarc';
export const backedUp = !!(SB && SB_KEY);
// New Supabase keys (sb_secret_…) go in the apikey header only; the old service_role JWT also needs Authorization.
const sb = (p: string, init: RequestInit = {}) =>
  fetch(`${SB}/storage/v1/${p}`, {
    ...init,
    headers: { apikey: SB_KEY!, ...(SB_KEY?.startsWith('sb_') ? {} : { Authorization: `Bearer ${SB_KEY}` }), ...init.headers },
  });
/** Did the last copy to Supabase work? /api/status reports it, so a broken backup shows instead of hiding. */
export let backupOk = backedUp;
const MIME: Record<string, string> = { png: 'image/png', jpg: 'image/jpeg', webp: 'image/webp', svg: 'image/svg+xml', json: 'application/json' };

// Copies of one file go up one after another, and only the newest counts: two at once could land the wrong way
// round (a retry of the older one last), and the next restart would bring the old version back.
const newest = new Map<string, number>();
const lanes = new Map<string, Promise<void>>();
function inLane(rel: string, job: (current: () => boolean) => Promise<void>) {
  const n = (newest.get(rel) ?? 0) + 1;
  newest.set(rel, n);
  const run = (lanes.get(rel) ?? Promise.resolve()).then(() => job(() => newest.get(rel) === n));
  const tail = run.catch(() => {}).then(() => { if (lanes.get(rel) === tail) (lanes.delete(rel), newest.delete(rel)); });
  lanes.set(rel, tail);
  return run;
}
const backup = async (rel: string, buf: Buffer) => { if (backedUp) await inLane(rel, (current) => send(rel, buf, current)); };
const dropBackup = async (rel: string) => { if (backedUp) await inLane(rel, async () => { await sb(`object/${BUCKET}/${rel}`, { method: 'DELETE' }).catch(() => null); }); };

async function send(rel: string, buf: Buffer, current: () => boolean) {
  for (let i = 0; current(); i++) {
    const r = await sb(`object/${BUCKET}/${rel}`, {
      method: 'POST', body: new Uint8Array(buf),
      headers: { 'x-upsert': 'true', 'Content-Type': MIME[rel.split('.').pop()!] ?? 'application/octet-stream' },
    }).catch((e: Error) => ({ ok: false, status: 0, text: async () => e.message }) as Response);
    if (r.ok) return void (backupOk = true);
    if (i === 3) {
      // Never fail his save over the copy: the file is on this disk; the log and /api/status say the copy failed.
      backupOk = false;
      return console.error(`Backup of ${rel} failed: ${r.status} ${await r.text()}`);
    }
    await new Promise((ok) => setTimeout(ok, 500 * 2 ** i));
  }
}
async function fetchBackup(rel: string): Promise<Buffer | null> {
  if (!backedUp) return null;
  const r = await sb(`object/${BUCKET}/${rel}`).catch(() => null);
  return r?.ok ? Buffer.from(await r.arrayBuffer()) : null;
}

/** At boot: bring projects, memory, parts and usage back from the backup. Pictures come back lazily (restoreFile). */
export async function restore() {
  if (!backedUp) return 0;
  let n = 0;
  const failed: string[] = [];
  for (const prefix of ['', 'projects']) { // Supabase lists one folder at a time, named without a slash
    const r = await sb(`object/list/${BUCKET}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ prefix, limit: 10000 }) });
    if (!r.ok) throw new Error(`Backup list failed: ${r.status} ${await r.text()}`);
    for (const o of (await r.json()) as { name: string }[]) {
      if (!o.name.endsWith('.json')) continue;
      const rel = prefix ? `${prefix}/${o.name}` : o.name;
      let buf = await fetchBackup(rel);
      for (let i = 0; !buf && i < 3; i++) {
        await new Promise((ok) => setTimeout(ok, 400 * 2 ** i));
        buf = await fetchBackup(rel);
      }
      if (buf) (fs.writeFileSync(path.join(DATA_DIR, rel), buf), n++);
      else failed.push(rel);
    }
  }
  if (failed.length) console.error(`Backup: could not fetch ${failed.join(', ')}`);
  // His rules, parts and tables: carrying on without one would start it empty and save that over the good copy.
  // (One idea missing is only missing until the next start; counters start again.)
  const vital = failed.filter((f) => !f.includes('/') && f !== 'usage.json' && f !== 'events.json');
  if (vital.length) throw new Error(`Backup: could not fetch ${vital.join(', ')}`);
  return n;
}

/** Supabase pauses a free project after 7 quiet days: one tiny request a day keeps it awake. */
export const ping = () => backedUp && sb(`object/list/${BUCKET}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ prefix: '', limit: 1 }) }).catch(() => null);

export async function saveFile(buf: Buffer, ext: 'png' | 'jpg' | 'svg' | 'webp'): Promise<string> {
  const name = `${randomUUID()}.${ext}`;
  fs.writeFileSync(path.join(FILES, name), buf);
  await backup(`files/${name}`, buf); // answered only once it's safe: a picture in the chat must never vanish
  return name;
}
export const filePath = (name: string) => (safeId(name) ? path.join(FILES, name) : null);
/** The local copy of a picture, fetched back from the backup if this disk was wiped. */
export async function restoreFile(name: string) {
  const p = filePath(name);
  if (!p || fs.existsSync(p)) return p;
  const buf = await fetchBackup(`files/${name}`);
  if (buf) fs.writeFileSync(p, buf);
  return buf ? p : null;
}

const readJson = <T>(file: string, fallback: T): T => {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')) as T; } catch { return fallback; }
};
const writeJson = (file: string, data: unknown) => {
  const tmp = `${file}.tmp`, buf = Buffer.from(JSON.stringify(data));
  fs.writeFileSync(tmp, buf);
  fs.renameSync(tmp, file); // atomic swap, so a crash never leaves half a project
  return backup(path.relative(DATA_DIR, file).replaceAll('\\', '/'), buf);
};

const allProjects = () => fs.readdirSync(PROJECTS).filter((f) => f.endsWith('.json'))
  .map((f) => readJson<Project | null>(path.join(PROJECTS, f), null))
  .filter((p): p is Project => !!p);
export function listProjects() {
  return allProjects().filter((p) => !p.deletedAt)
    .map(({ id, name, folder, pinned, updatedAt, versions, current }) => ({ id, name, folder, pinned, updatedAt, thumb: ((v) => (v && v.note !== 'blank' ? v.file : null))(versions.find((v) => v.id === current)) }))
    .sort((a, b) => Number(b.pinned ?? false) - Number(a.pinned ?? false) || b.updatedAt - a.updatedAt);
}
export const getProject = (id: string) => (safeId(id) ? readJson<Project | null>(path.join(PROJECTS, `${id}.json`), null) : null);

// ---------- Recycle bin: a deleted idea keeps its file and pictures for 30 days ----------
const BIN_MS = 30 * 864e5;
export async function trashProject(id: string) {
  const p = getProject(id);
  if (p) await putProject({ ...p, deletedAt: Date.now() });
}
export async function restoreProject(id: string) {
  const p = getProject(id);
  if (!p) return false;
  delete p.deletedAt;
  await putProject(p);
  return true;
}
/** What is in the bin, newest first. Anything past 30 days is removed for good on the way. */
export async function listTrash() {
  const binned = allProjects().filter((p) => p.deletedAt);
  const old = binned.filter((p) => Date.now() - p.deletedAt! > BIN_MS);
  for (const p of old) await deleteProject(p.id);
  return binned.filter((p) => !old.includes(p)).sort((a, b) => b.deletedAt! - a.deletedAt!)
    .map(({ id, name, deletedAt }) => ({ id, name, deletedAt }));
}
export async function deleteProject(id: string) {
  if (!safeId(id)) throw new Error('bad id');
  const own = new Set(JSON.stringify(getProject(id) ?? {}).match(PIC) ?? []);
  fs.rmSync(path.join(PROJECTS, `${id}.json`), { force: true });
  // Its pictures go too, unless another idea, a part or the Workshop still uses one.
  const others = [...fs.readdirSync(PROJECTS).map((f) => path.join(PROJECTS, f)), ...fs.readdirSync(DATA_DIR).map((f) => path.join(DATA_DIR, f))]
    .filter((f) => f.endsWith('.json')).map((f) => fs.readFileSync(f, 'utf8')).join();
  const gone = [...own].filter((n) => !others.includes(n));
  for (const n of gone) fs.rmSync(path.join(FILES, n), { force: true });
  // Also from the backup, or the next restart would bring it back.
  await Promise.all([`projects/${id}.json`, ...gone.map((n) => `files/${n}`)].map(dropBackup));
}
export function putProject(p: Project) {
  if (!safeId(p.id)) throw new Error('bad id');
  return writeJson(path.join(PROJECTS, `${p.id}.json`), Project.parse(p));
}

// ---------- Memory: seeded from his ChatGPT profile ----------
const SEED: Memory = {
  rules: [
    'Make only the requested change. Keep every unmentioned element exactly as it is: geometry, doors, windows, pipes, grating, handrails and plates.',
    'If asked to remove a marked item, remove only that item, never nearby components.',
    'Never guess a door hinge side or opening side; follow the latest instruction or the dropped element.',
    '"Make it 3D" means a convincing 3D industrial rendering that keeps the original geometry and the requested details.',
    'When moving a duct or pipe by a stated amount, keep its shape and routing and apply exactly that movement.',
    'Preserve identifiers and spelling exactly as written (e.g. MEC0-1721-TT1).',
    'Default look: clean white background, steel for industrial parts, realistic rendering unless asked otherwise.',
    'For a future-proposal concept marked "no colour", do not add colour emphasis.',
    'Do not invent dimensions, load ratings or compliance claims.',
  ].map((text, i) => ({ id: `r${i + 1}`, text })),
  specs: [
    ['Inspection door', '90 × 60 cm (confirm units if critical)'],
    ['Cylinders', 'keep 5 cm between cylinders when adding more'],
    ['Alumina mesh / basket', 'opening 8 mm, wire thickness 1 mm; mesh on top when requested'],
    ['Structure tube', 'square tube 40 × 40'],
    ['Steel parts', 'steel, 5 mm thickness where specified'],
    ['Trolley', 'light/white structure, motor for the wheel, rotating wheels at the front only, cast-iron wheels'],
    ['Lifting trolley', 'centre lifting with a gearbox, lifting height reduced by 60 cm, hand bar for pushing'],
    ['Safety wire rope', 'about 15 cm long, smaller than first drawn'],
    ['Gas hose', 'main gas hose routed under the burner ramp, away from underneath the panel'],
    ['Safety grating', 'between platform and duct, along all sides when asked; keep existing solid plates'],
  ].map(([part, spec], i) => ({ id: `s${i + 1}`, part, spec })),
  glossary: [
    ['metal door', 'a hinged steel inspection/access door unless he says sliding'],
    ['grating', 'open steel bar grating for walkways and steps'],
    ['make it 3D', 'industrial 3D render keeping geometry'],
    ['باب حديد', 'hinged steel door'],
  ].map(([says, means], i) => ({ id: `g${i + 1}`, says, means })),
};
const MEMORY = path.join(DATA_DIR, 'memory.json');
export const getMemory = (): Memory => readJson<Memory>(MEMORY, SEED);
export const putMemory = (m: Memory) => writeJson(MEMORY, Memory.parse(m));

/** Learning: a rule drawn from one of his corrections joins his rules at once (the planner reads them on every turn).
 *  Duplicates are skipped; past 40 learned rules the oldest learned one goes, his own seeded rules always stay. */
export function learnRule(text: string) {
  const t = text.trim().slice(0, 300), m = getMemory();
  const norm = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N} ]/gu, '').replace(/\s+/g, ' ').trim();
  if (!t || m.rules.some((r) => norm(r.text) === norm(t))) return null;
  const learned = m.rules.filter((r) => r.id.startsWith('L'));
  const drop = learned.length >= 40 ? learned[0].id : null;
  return putMemory({ ...m, rules: [...m.rules.filter((r) => r.id !== drop), { id: `L${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`, text: t }] });
}

// ---------- My parts (shared across projects) ----------
const PARTS = path.join(DATA_DIR, 'parts.json');
export type Part = { file: string; name: string };
export const getParts = (): Part[] => readJson<Part[]>(PARTS, []);
export function addPart(p: Part) {
  if (!safeId(p.file)) throw new Error('bad file');
  return writeJson(PARTS, [{ file: p.file, name: p.name.slice(0, 60) }, ...getParts().filter((x) => x.file !== p.file)].slice(0, 300));
}
export const removePart = (file: string) => writeJson(PARTS, getParts().filter((x) => x.file !== file));

// ---------- Spend guard: paid calls per day ----------
const USAGE = path.join(DATA_DIR, 'usage.json');
type Usage = { day: string; images: number; claude: number };
export function takeSlot(kind: 'images' | 'claude', cap: number, now = new Date()): boolean {
  const day = now.toISOString().slice(0, 10);
  const saved = readJson<Partial<Usage>>(USAGE, {});
  const u: Usage = saved.day === day ? { day, images: saved.images ?? 0, claude: saved.claude ?? 0 } : { day, images: 0, claude: 0 };
  if (u[kind] >= cap) return false;
  u[kind]++;
  writeJson(USAGE, u).catch((e: Error) => console.error(e.message)); // the count is best effort
  return true;
}

// ---------- Usage log: what was asked, how long it took, whether it worked (no content) ----------
const EVENTS = path.join(DATA_DIR, 'events.json');
export type UsageEvent = { at: number; kind: string; ms: number; ok: boolean };
export const getEvents = () => readJson<UsageEvent[]>(EVENTS, []);
export function logEvent(e: UsageEvent) {
  writeJson(EVENTS, [...getEvents(), e].slice(-2000)).catch(() => {}); // best effort, never blocks his work
}

// ---------- Workshop tables: the build on his table follows him to any device ----------
export const WORKSHOP_SLOTS = ['free', 'photo'] as const;
type Slot = (typeof WORKSHOP_SLOTS)[number];
const wsFile = (slot: Slot) => path.join(DATA_DIR, `workshop-${slot}.json`);
export const getWorkshop = (slot: Slot) => readJson<{ at: number } | null>(wsFile(slot), null);
export const putWorkshop = (slot: Slot, d: { at: number }) => writeJson(wsFile(slot), d);

// ---------- His own Workshop parts (from photos): merged by id, never deleted (hidden), so a placed one still draws ----------
const MODELS = path.join(DATA_DIR, 'workshop-models.json');
export const getModels = (): CustomPart[] => readJson<CustomPart[]>(MODELS, []);

// ---------- Project instructions: one standing prompt per project (folder name → text) ----------
const FOLDERS = path.join(DATA_DIR, 'folders.json');
export const getFolders = (): Record<string, string> => readJson<Record<string, string>>(FOLDERS, {});
export function putFolder(name: string, instructions: string) {
  const all = getFolders();
  if (instructions.trim()) all[name] = instructions;
  else delete all[name];
  return writeJson(FOLDERS, all);
}
export function putModel(m: CustomPart) {
  const rest = getModels().filter((x) => x.id !== m.id);
  return writeJson(MODELS, [...rest, m].slice(-200));
}

// ---------- Backup file: everything in one download, and back ----------
// ponytail: one JSON with pictures as base64, built in memory; fine to a few hundred MB, stream a zip past that.
const PIC = /[0-9a-f-]{36}\.(?:png|jpg|webp|svg)/g;
export async function exportAll() {
  const projects = fs.readdirSync(PROJECTS).filter((f) => f.endsWith('.json'))
    .map((f) => readJson<Project | null>(path.join(PROJECTS, f), null)).filter((p): p is Project => !!p);
  const parts = getParts();
  // Every picture on this disk, plus any the projects name that only the cloud copy still has.
  const names = new Set([...fs.readdirSync(FILES).filter(safeId), ...(JSON.stringify([projects, parts]).match(PIC) ?? [])]);
  const files: Record<string, string> = {};
  for (const n of names) {
    const p = await restoreFile(n);
    if (p) files[n] = fs.readFileSync(p).toString('base64');
  }
  const workshop = Object.fromEntries(WORKSHOP_SLOTS.map((s) => [s, getWorkshop(s)]));
  return { app: 'ammarc', version: 1, at: Date.now(), projects, memory: getMemory(), parts, workshop, models: getModels(), folders: getFolders(), files };
}

/** Puts a backup file back. Adds what is missing and keeps whichever copy of an idea is newer: it never deletes. */
export async function importAll(data: unknown) {
  const d = data as { app?: string; projects?: unknown[]; memory?: Memory; parts?: Part[]; models?: unknown[]; folders?: Record<string, string>; workshop?: Record<string, { at: number } | null>; files?: Record<string, string> };
  if (d?.app !== 'ammarc') throw new Error('That is not an Ammarc backup file.');
  let pictures = 0, ideas = 0;
  for (const [name, b64] of Object.entries(d.files ?? {})) {
    const p = filePath(name);
    if (!p || fs.existsSync(p)) continue;
    const buf = Buffer.from(b64, 'base64');
    fs.writeFileSync(p, buf);
    await backup(`files/${name}`, buf);
    pictures++;
  }
  for (const raw of d.models ?? []) {
    const m = CustomPart.safeParse(raw);
    if (m.success && !getModels().some((x) => x.id === m.data.id && x.at >= m.data.at)) await putModel(m.data);
  }
  for (const raw of d.projects ?? []) {
    const p = Project.safeParse(raw);
    if (!p.success) continue;
    const here = getProject(p.data.id);
    if (here && here.updatedAt >= p.data.updatedAt) continue;
    await putProject(p.data);
    ideas++;
  }
  if (d.memory) {
    const m = getMemory(), add = <T extends { id: string }>(a: T[], b: T[] = []) => [...a, ...b.filter((x) => !a.some((y) => y.id === x.id))];
    await putMemory({ rules: add(m.rules, d.memory.rules), specs: add(m.specs, d.memory.specs), glossary: add(m.glossary, d.memory.glossary) });
  }
  for (const [n, text] of Object.entries(d.folders ?? {})) if (typeof text === 'string' && !getFolders()[n]) await putFolder(n.slice(0, 80), text.slice(0, 4000));
  for (const s of WORKSHOP_SLOTS) {
    const w = d.workshop?.[s];
    if (w && typeof w.at === 'number' && (getWorkshop(s)?.at ?? 0) < w.at) await putWorkshop(s, w);
  }
  const mine = getParts();
  const more = (d.parts ?? []).filter((x) => safeId(x.file) && !mine.some((y) => y.file === x.file));
  if (more.length) await writeJson(PARTS, [...mine, ...more].slice(0, 300));
  return { ideas, pictures, parts: more.length };
}
