// What Claude needs to change a build instead of redrawing it: the real sizes of the library parts, the table in
// words, and the merge. Claude sends back only what is new or different; everything else is kept here, exactly.
import { readFileSync } from 'node:fs';
import type { Edit3D, Layout, Model3D, OnTable } from '../shared/types.ts';

/** One line per library part: its real box and pipe ends. Written by mobile/test/catalogue_test.dart. */
export const CATALOGUE = readFileSync(new URL('./catalogue.txt', import.meta.url), 'utf8');

const LISTS = ['walls', 'blocks', 'pipes', 'parts'] as const;

/** The build he is changing, each piece with the label Claude drops or replaces it by. */
export const labelled = (m: Model3D) =>
  [...LISTS.flatMap((l) => (m[l] as unknown[]).map((p, i) => `${l} ${i}: ${JSON.stringify(p)}`)), `roof: ${m.roof}`].join('\n');

const r = (n: number) => Math.round(n * 10) / 10;
export const tableText = (t: OnTable[]) =>
  t.map((p) => `${p.uid}: ${p.name}${p.colour ? `, ${p.colour}` : ''} | x ${r(p.lo[0])} to ${r(p.hi[0])}, y ${r(p.lo[1])} to ${r(p.hi[1])}, z ${r(p.lo[2])} to ${r(p.hi[2])}`).join('\n');

/** [old] without what was dropped, plus what is new. [drop] keeps only the pieces that are on the table itself. */
export function applyEdit(old: Model3D | undefined, { drop, ...e }: Edit3D): Model3D & { drop: string[] } {
  const gone = new Set(drop.map((d) => d.trim()));
  const keep = <T>(l: (typeof LISTS)[number], now: T[]) => [...((old?.[l] ?? []) as T[]).filter((_, i) => !gone.has(`${l} ${i}`)), ...now];
  return {
    ...e, en: old?.en ?? e.en, ar: old?.ar ?? e.ar,
    walls: keep('walls', e.walls), blocks: keep('blocks', e.blocks), pipes: keep('pipes', e.pipes), parts: keep('parts', e.parts),
    drop: [...gone].filter((d) => !/^(walls|blocks|pipes|parts) \d+$/.test(d)),
  };
}

/** What is complete so far in an answer that is still being written: whole fields and whole list items only. */
export function soFar(text: string): Partial<Edit3D> | null {
  const open: string[] = [];
  let quoted = false, cut = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) { if (c === '\\') i++; else if (c === '"') quoted = false; continue; }
    if (c === '"') quoted = true;
    else if (c === '{' || c === '[') open.push(c);
    else if (c === '}' || c === ']') { open.pop(); if (c === '}' && open.join('') === '{[') cut = text.slice(0, i + 1) + ']}'; }
    else if (c === ',' && open.length === 1) cut = text.slice(0, i) + '}';
  }
  try { return cut ? JSON.parse(cut) : null; } catch { return null; }
}

export const pieces = (m?: Partial<Model3D>) => LISTS.reduce((k, l) => k + (m?.[l]?.length ?? 0), 0);

/** Machines built apart, put together on his table. */
export const together = (old: Model3D | undefined, l: Layout, made: (Model3D | undefined)[], reply = l.reply) =>
  applyEdit(old, {
    drop: l.drop, can_make: true, reply, en: l.en, ar: l.ar, sizes: 'guess', roof: old?.roof ?? 'none',
    walls: made.flatMap((m) => m?.walls ?? []), blocks: made.flatMap((m) => m?.blocks ?? []),
    pipes: made.flatMap((m) => m?.pipes ?? []), parts: made.flatMap((m) => m?.parts ?? []),
  });

/** Turns the growing text into builds he can watch: calls [show] when another piece is complete, at most once per [every] ms. */
export function watch(old: Model3D | undefined, show: (m: Model3D & { drop: string[] }) => void, every = 0) {
  let had = -1, at = 0;
  return (delta: string, text: string) => {
    if (!/[},]/.test(delta) || Date.now() - at < every) return;
    at = Date.now();
    const m = soFar(text);
    if (!m?.can_make || m.reply === undefined) return;
    const n = pieces(m);
    if (n === had) return;
    had = n;
    show(applyEdit(old, { en: '', ar: '', sizes: 'guess', roof: old?.roof ?? 'none', walls: [], blocks: [], pipes: [], parts: [], drop: [], ...m } as Edit3D));
  };
}
