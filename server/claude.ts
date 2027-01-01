// Claude = the brain. It reads one sentence + the board and returns a Plan;
// it also checks results and drafts pitch slides. It never writes the image prompt itself.
import Anthropic from '@anthropic-ai/sdk';
import { betaZodOutputFormat } from '@anthropic-ai/sdk/helpers/beta/zod';
import type { z } from 'zod';
import { checkPrompt, jobOf, systemFor, trailText } from './prompts.ts';
import { type DrawPlan, Check, Email, Located, PartFromPhoto, Pitch, Plan, Recognised, type Memory, type Scene, type TurnRequest, Model3D, Edit3D, Layout, type SketchRequest } from '../shared/types.ts';
import { CATALOGUE, applyEdit, labelled, pieces, tableText, together, watch } from './model3d.ts';

const MODEL = process.env.CLAUDE_MODEL || 'claude-opus-5-6';
const EFFORT = (process.env.CLAUDE_EFFORT || 'medium') as 'low' | 'medium' | 'high';

let client: Anthropic | null = null;
const api = () => (client ??= new Anthropic());

/** Key check: does the key work and can it use each model? Free: it only looks the models up. */
export const checkModels = () =>
  Promise.all(
    [MODEL].map((m) =>
      api().models.retrieve(m).then(() => [`Claude · ${m}`, null] as const, (e: Error) => [`Claude · ${m}`, e.message] as const),
    ),
  );

const pct = (v: number, of: number) => `${Math.round((v / of) * 1000) / 10}%`;

/// The fitted corners in image %, TL TR BR BL (rotation and flip applied), so Claude sees the plane it sits on.
function quadText(e: Scene['elements'][number], w: number, h: number): string {
  const a = (e.rotation * Math.PI) / 180, f = e.flipX ? -1 : 1;
  return (e.quad ?? []).map(([qx, qy]) => {
    const lx = qx * e.w * f, ly = qy * e.h;
    return `(${pct(e.x + lx * Math.cos(a) - ly * Math.sin(a), w)}, ${pct(e.y + lx * Math.sin(a) + ly * Math.cos(a), h)})`;
  }).join(' ');
}

export function describeScene(scene: Scene, w: number, h: number): string {
  const lines = [`Image: ${w}×${h}px`];
  if (scene.scale) lines.push(`Scale he set from a known dimension: about ${scene.scale.pxPerCm.toFixed(2)} px per cm near that spot (approximate; perspective applies). Use it to keep new objects to their real size.`);
  if (scene.drawing) lines.push('THE IMAGE IS HIS OWN HAND DRAWING on blank paper, not a photo.');
  const drawn = scene.marks.filter((m) => m.type === 'sketch');
  if (drawn.length) {
    const xs = drawn.flatMap((m) => m.points.map((p) => p[0])), ys = drawn.flatMap((m) => m.points.map((p) => p[1]));
    const [x0, x1, y0, y1] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
    lines.push(`HIS DRAWING on the picture: ${drawn.length} pencil line${drawn.length > 1 ? 's' : ''} (${[...new Set(drawn.map((m) => m.color ?? 'black'))].join(', ')}), untagged, centre ${pct((x0 + x1) / 2, w)} across, ${pct((y0 + y1) / 2, h)} down; size ${pct(x1 - x0, w)}×${pct(y1 - y0, h)}. These lines are the thing he wants there.`);
  }
  scene.elements.forEach((e, i) => {
    lines.push(`E${i + 1}: ${e.name} (${e.prompt}); centre ${pct(e.x, w)} across, ${pct(e.y, h)} down; size ${pct(e.w, w)}×${pct(e.h, h)}; rotation ${Math.round(e.rotation)}°` +
      (e.hinge ? `; hinge ${e.hinge}` : '') + (e.sizeCm ? `; size ${e.sizeCm[0]}×${e.sizeCm[1]} cm` : '') +
      (e.ref === 'workshop' ? '; WORKSHOP ASSEMBLY: exact geometry to keep' : '') + (e.quad ? `; fitted to perspective, corners ${quadText(e, w, h)}` : ''));
  });
  scene.marks.forEach((m, i) => {
    if (m.type === 'sketch') return;
    const kind = { pen: 'red circle/scribble', point: 'red dot', arrow: 'red arrow pointing from→to', dimension: 'dimension line', text: 'note', erase: 'BLUE ERASER strokes: remove the object under them' }[m.type];
    let where: string;
    if (m.type === 'pen' || m.type === 'erase') {
      const xs = m.points.map((p) => p[0]), ys = m.points.map((p) => p[1]);
      const [x0, x1, y0, y1] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
      where = `around centre ${pct((x0 + x1) / 2, w)} across, ${pct((y0 + y1) / 2, h)} down; size ${pct(x1 - x0, w)}×${pct(y1 - y0, h)}`;
    } else {
      const [a, b] = [m.points[0] ?? [0, 0], m.points[1]];
      where = `at ${pct(a[0], w)} across, ${pct(a[1], h)} down` + (b ? ` to ${pct(b[0], w)}, ${pct(b[1], h)}` : '');
    }
    const painted = m.type === 'pen' && m.width ? ' (painted with a brush: the painted area itself is the spot)' : '';
    lines.push(`M${i + 1}: ${kind}${painted} ${where}${m.text ? ` — "${m.text}"` : ''}`);
  });
  if (!scene.elements.length && !scene.marks.length) lines.push('(no elements or marks)');
  return lines.join('\n');
}

type Img = Anthropic.Beta.BetaImageBlockParam;
function imageBlock(dataUrl: string): Img {
  const [head, data] = dataUrl.split(',', 2);
  const media = head.slice(5, head.indexOf(';')) as 'image/jpeg' | 'image/png' | 'image/webp';
  return { type: 'image', source: { type: 'base64', media_type: media, data } };
}

class TooLong extends Error {}

async function ask<T extends z.ZodType>(model: string, schema: T, system: string | string[], content: Anthropic.Beta.BetaContentBlockParam[], effort = EFFORT, { onText, used, max = 64000 }: { onText?: (delta: string, all: string) => void; used?: (tokens: number) => void; max?: number } = {}): Promise<z.infer<T>> {
  let cut = false;
  const call = (m: string) => {
   // Thinking counts towards the limit: at 21000 a big build was cut off before a word of it was written. Only what is
   // used is paid for. So much room needs a streamed answer.
   const q = {
    model: m,
    max_tokens: max,
    betas: ['server-side-fallback-2026-07-01'], fallbacks: 'default' as const, // a declined request goes to another model instead of failing
    system: [system].flat().map((text) => ({ type: 'text' as const, text, cache_control: { type: 'ephemeral' as const } })),
    output_config: { effort, format: betaZodOutputFormat(schema) },
    messages: [{ role: 'user' as const, content }],
   };
   const s = api().beta.messages.stream(q).on('streamEvent', (e) => { if (e.type === 'message_delta') cut = e.delta.stop_reason === 'max_tokens'; });
   if (onText) s.on('text', onText);
   return s.finalMessage();
  };
  const msg = await call(model).catch((e: { status?: number; message: string }) => {
    if (cut) throw new TooLong('The answer was too long.');
    // 5.6 needs a data-retention setting some accounts don't have: 5.5 answers then. (No credit fails the same on both.)
    if (model !== 'claude-opus-5-6' || ![400, 403, 404].includes(e.status ?? 0) || /credit/i.test(e.message)) throw e;
    console.error(`${model} refused (${e.message}); using 5.5`);
    return call('claude-opus-5-5');
  });
  used?.(msg.usage.output_tokens);
  if (msg.stop_reason === 'refusal') throw new Error('Claude declined this request.');
  if (!msg.parsed_output) throw new Error(`Claude returned no plan (stop: ${msg.stop_reason}).`);
  return msg.parsed_output as z.infer<T>;
}

/** The language of what he actually wrote (the app setting can differ): any Arabic letter makes it Arabic. */
export const langOf = (text: string, fallback: 'en' | 'ar'): 'en' | 'ar' => (/[\u0600-\u06FF]/.test(text) ? 'ar' : /[a-z]/i.test(text) ? 'en' : fallback);

export async function planTurn(req: TurnRequest, memory: Memory): Promise<Plan> {
  const content: Anthropic.Beta.BetaContentBlockParam[] = [];
  let n = 0;
  // Each picture is introduced by its number and its role, so an old one is never taken for the one being edited.
  const show = (role: string, img: string | null) => { if (img) content.push({ type: 'text', text: `Image ${++n}: ${role}` }, imageBlock(img)); };
  show('FIRST PICTURE, how this idea started.', req.first);
  show('PREVIOUS PICTURE, before the last change.', req.previous);
  for (const r of req.refs) show('PHOTO HE SENT earlier, not the picture being edited. If his words point at it, this is the object to copy.', r);
  show('CURRENT PICTURE, the one that changes now.', req.base);
  if (req.scene.elements.length || req.scene.marks.length) show('THE CURRENT PICTURE WITH HIS MARKS, drawing and placed elements on it.', req.overlay);
  const history = req.history.map((l) => `${l.role === 'user' ? 'Him' : 'You'}: ${l.text}`).join('\n');
  content.push({
    type: 'text',
    text: `${req.base ? '' : 'The board is empty: there is no picture yet.\n\n'}SCENE\n${describeScene(req.scene, req.w, req.h)}\n\n${trailText(req)}\n\nRECENT CONVERSATION\n${history || '(start)'}\n\nHIS SENTENCE NOW: ${req.sentence}\n\nWrite reply, and every assumptions text and alt, in ${langOf(req.sentence, req.lang) === 'ar' ? 'Bahraini Arabic' : 'simple English'}. Everything else is in English.`,
  });
  return Plan.parse(await ask(MODEL, Plan, systemFor(jobOf(req), memory, req.instructions), content));
}

export async function checkResult(sentence: string, plan: DrawPlan, before: string, after: string, lang: 'en' | 'ar'): Promise<Check> {
  return Check.parse(await ask(MODEL, Check, checkPrompt(plan.job, plan.design, lang), [
    { type: 'text', text: 'Image 1: BEFORE' }, imageBlock(before), { type: 'text', text: 'Image 2: AFTER' }, imageBlock(after),
    { type: 'text', text: `He asked: ${sentence}\nThe brief: ${plan.change}\nHinge or direction: ${plan.items.map((i) => i.orientation).filter(Boolean).join('; ') || 'n/a'}` },
  ], 'low'));
}

export async function locate(image: string, x: number, y: number, lang: 'en' | 'ar'): Promise<Located> {
  const system = `An engineer at an aluminium smelter tapped a photo to pick one object he wants to change. Find the single physical object at the tap point: the whole object (a whole valve, tank, door, handrail run, pipe section, plate), not a sub-part, unless the tap is clearly on a separate component (a handle, a flange, a bolt). Return a tight box around ALL of it in % of the image (0–100), its outline (the exact shape of the object, traced point by point along its visible edge, so a highlight covers only this object and nothing behind it), and its name in ${lang === 'ar' ? 'Bahraini Arabic' : 'English'}, 2–4 words with its colour or material. found=false only when the tap is on open floor, wall or sky.`;
  // The main model: tracing an object's edge needs its sharper eye; a few seconds while "Finding it…" shows.
  return Located.parse(await ask(MODEL, Located, system, [imageBlock(image), { type: 'text', text: `Tap at ${x.toFixed(1)}% across, ${y.toFixed(1)}% down.` }], 'low'));
}

/** His machine, from a photo, as Workshop shapes + pipe connections (the app turns these into a snappable part). */
export async function partFromPhoto(image: string, hint: string, lang: 'en' | 'ar'): Promise<PartFromPhoto> {
  const system = `An engineer at an aluminium smelter photographed a machine or piece of equipment (a pump, motor, fan, tank, hopper, cabinet, compressor, valve body) to use it as a part in his Workshop, a drawing table where parts are simple, clean, flat-shaded shapes at real size and pipes snap on.
Model it the Workshop way: 3 to 16 boxes and cylinders that give its real silhouette (body, motor, base frame, legs, housing, hood, guard), in its real colours. Real size in cm: use his hint when he gives one, otherwise judge from things you know (a door ~200 cm, a handrail ~110 cm, a DN100 pipe ~11 cm across). The part stands on the floor (y = 0 is the floor, y up) centred on x = 0, z = 0; w, h, d are its overall size and every shape stays inside -w/2..w/2, 0..h, -d/2..d/2. Its longest horizontal side runs along x.
nozzles: every pipe connection you can SEE (inlet, outlet, flanged nozzle), on the side face it leaves from (Workshop pipes run level, so one pointing up goes on the side it is nearest, high up: up near 1), with its size by eye (DN50 ~6 cm, DN100 ~11 cm, DN150 ~17 cm across). No guessed hidden ones. A machine with no pipe connections has none.
can_make=false when the photo shows no single clear piece of equipment (a whole room, a person, a blur); then say so in reply and suggest a closer photo of just the machine.
en: 1–3 words in English; ar: the same in Bahraini Arabic; reply: one short sentence in ${lang === 'ar' ? 'Bahraini Arabic' : 'simple English'}.`;
  const text = hint ? `His note about it: "${hint}"` : 'No size note from him.';
  return PartFromPhoto.parse(await ask(MODEL, PartFromPhoto, system, [imageBlock(image), { type: 'text', text }], 'medium'));
}

// Nobody drew it, so Claude is the designer too.
const DESIGN = `There is no drawing, so you design it. Before placing anything, settle what it is for, how it works, and the order things happen in it (what flows or moves, from where, through what, to where). Then build what a real one has, not a symbol of it: the base or frame it stands on, the body in its real proportions, what drives it, its guards and supports, its inlet and outlet, and the access a person needs. Equipment that works together is connected: a pipe starts and ends exactly on the pipe ends listed for the parts, in their bore, and long runs are held up. Leave about 100 cm to walk between machines. A single simple object needs only a few pieces; a machine usually needs 8 to 20. He watches them arrive in the order you write them: the base and the largest pieces first, details last.`;

// A whole plant thought out in one go took minutes before its first piece. So first a quick layout, then every machine at once.
const SPLIT = `First step only: decide how to split the work, at once, without designing anything. Other draughtsmen build each machine in detail afterwards, all at the same time, and see only this layout.
- One object, one machine, or a change to what is there: machines = [], joins = []. Just write the reply.
- Several machines, a line, a process or a whole plant: list its real main machines, at most 8, in the order the material goes through. What is already on his table and does one of these jobs stays: don't list it, build round it and join to it.
- Give each its real overall size in cm and its own floor space: set them out along x in process order (two rows if it gets long), about 100 cm clear of each other and of everything on the table. Boxes never overlap.
- joins: each handover, as the exact point where the one ends and the next begins.`;
const ONE = (l: Layout, i: number) => `Each machine of this layout is being built by someone else at the same time. YOU BUILD ONLY number ${i + 1}: ${l.machines[i].en}.
${JSON.stringify({ machines: l.machines.map((m, n) => ({ n: n + 1, ...m, ar: undefined })), joins: l.joins })}
Use the layout's own coordinates; centring on 0 does not apply. Stay inside your machine's box, except that you also build the pipe, duct or conveyor from your machine to each join where it is the 'from', ending exactly on that point. Your inlet sits on the joins where it is the 'to'. 6 to 14 pieces: use library parts for whole equipment where they fit, the base and largest pieces first.`;

/** How long the last build took: the only way to see the real speed from outside. No words of his. */
export let lastBuild: { app: 'new' | 'old'; ok: boolean; planMs: number | null; firstPieceMs: number | null; totalMs: number; machines: number; pieces: number; tokens: number } | null = null;

// He already has something there: change it, don't draw it again.
const CHANGE = `All of this is in one set of coordinates, and so is your answer: centring on 0 does not apply now.
Return ONLY the pieces that are new or different. Everything you don't name in drop stays exactly as it is, so never repeat it.
- To change a piece: put its label in drop and give the new version. To take one away: put its label in drop.
- "On top of", "next to", "behind", "connected to": work the place out from the boxes. On top means the new piece's lowest point equals the top (the highest y) of what carries it, inside its edges. If the thing is too small or too weak to carry it, add the platform, frame or supports a real one would have.
- If he doesn't say where, put it where it would stand in a real plant: near what it works with, about 100 cm clear of everything else, touching nothing by accident.
- Connect it when it belongs to the same system.
- roof: the roof the build should have afterwards.
- can_make = false only if his words ask for nothing that can be built, changed or taken away.`;

/** His hand sketch, photo or words, as an editable 3D model. With a draft and its picture: compare and correct it. */
export async function sketchTo3D(r: SketchRequest, show?: (m: Model3D) => void, more?: (calls: number) => void): Promise<Model3D & { drop?: string[] }> {
  const t = Date.now(), b: NonNullable<typeof lastBuild> = { app: show ? 'new' : 'old', ok: false, planMs: null, firstPieceMs: null, totalMs: 0, machines: 1, pieces: 0, tokens: 0 };
  const used = (n: number) => { b.tokens += n; };
  const saw = (m: Model3D & { drop?: string[] }) => {
    if (b.firstPieceMs === null && pieces(m) > pieces(r.draft)) b.firstPieceMs = Date.now() - t;
    show?.(m);
  };
  try {
    const m = await build(r, saw, more, used, (machines) => Object.assign(b, { planMs: Date.now() - t, machines }));
    Object.assign(b, { ok: true, pieces: pieces(m) });
    return m;
  } finally {
    b.totalMs = Date.now() - t;
    lastBuild = b;
  }
}

async function build(r: SketchRequest, show: (m: Model3D & { drop?: string[] }) => void, more: ((calls: number) => void) | undefined, used: (n: number) => void, planned: (machines: number) => void): Promise<Model3D & { drop?: string[] }> {
  const system = `An engineer at an aluminium smelter shows you a hand sketch, a photo of a thing, or describes it. Rebuild it as a simple, clean 3D model from the building blocks below. He then edits it by hand, so choose the few blocks a draughtsman would: right proportions and right connections matter more than small detail.

Axes: x to the right, y up, z towards the viewer. Everything in cm. The floor is y = 0. Centre the model on x = 0, z = 0.

Blocks
- blocks: a solid pulled along one direction. base 'box' or 'round' (a cylinder), or 'outline' for any other flat shape (L, T, triangle, plate with a slope). Standing (lying 'no'): the outline is seen from above as [x, z]. Lying along 'x' or 'z': the outline is seen from the end as [across, up], where up is measured from its lowest point (y = 0 there). w, h, d are always the real overall sizes along x, y, z whichever way it lies. top 'narrower' (hopper, chimney) or 'point' (cone, pyramid) only when standing. holes go right through along the pull direction, with positions in the outline's own axes: a bolt hole through a plate that stands upright needs that plate made lying along the direction of the hole.
- walls: one per straight wall, from [x, z] to [x, z] along its middle line, square to the axes. Neighbouring walls share the same corner point exactly. openings: along = distance from 'from' to the middle of the opening; sill = height of its bottom (0 for a door).
- roof 'gable' puts a pitched roof over all the walls. Never make that roof from blocks as well.
- pipes: a run through points, each stretch along one axis only, with elbows put in for you at the corners.
- parts: real equipment from the library, by id, at = where its base stands, turns = quarter turns. Use one whenever the sketch shows that thing (a pump, a gate valve, a ladder, a handrail) instead of imitating it with blocks.

How to work
1. Say to yourself what the thing is and what each line in the sketch stands for. A single sketch hides the back: complete it the way such a thing is normally made (four legs, not the two you can see).
2. Sizes: every number he wrote is exact, whatever the drawing's proportions (mm and m become cm). For the rest, use real-life sizes: a door 90 x 210, a wall 240 to 300 high and 15 to 20 thick, a table 75 high, a plate 1 to 2 thick, a handrail 110. sizes = 'his' only if he gave sizes.
3. Place each block so it touches what holds it: a leg reaches from the floor to the underside of the top; a bracket's plate is flush with its arm. Nothing floats, nothing is buried in something else. Check the sums: at[1] + h of the lower one = at[1] of the one resting on it.
4. Colours as drawn or as the real thing usually is.
- can_make = false only when there is nothing to build (a person, text only, an unreadable scribble); say in reply what would help.
- Leave lists you don't need empty. outline is [] unless base is 'outline'.
en: 1-4 words; ar: the same in Bahraini Arabic; each block's names likewise. reply: one short sentence in ${r.lang === 'ar' ? 'Bahraini Arabic' : 'simple English'}, naming the main size you guessed if you guessed.`;
  const content: Anthropic.Beta.BetaContentBlockParam[] = [];
  if (r.image) content.push(imageBlock(r.image));
  if (r.render) content.push(imageBlock(r.render));
  const words = r.hint.trim() ? `His words: "${r.hint.trim()}"` : 'He wrote nothing with it.';
  content.push({
    type: 'text',
    text: r.draft && r.render
      ? `${r.image ? 'Image 1 is what he gave you. Image 2' : 'The image'} is how your first model looks when built, seen from the front right and above.\n${words}\nYour first model:\n${JSON.stringify(r.draft)}\n\nCompare them piece by piece: is anything missing, floating, buried, turned the wrong way, or out of proportion? Return the whole corrected model. If it is already right, return it unchanged.`
      : r.image ? words : `${words}\n\n${DESIGN}`,
  });
  const facts = `The library parts at their real size in cm, unturned, standing at [0, 0, 0]: the box each fills, then its pipe ends (bore, position, the way it faces). Add the part's own position to get the place on the table. One quarter turn takes the side facing +x to +z, +z to -x, -x to -z and -z to +x.\n${CATALOGUE}`;
  const change = !r.render && (r.draft || r.table?.length);
  const wordsOnly = !r.image && !r.render, ar = r.lang === 'ar';
  const there = !change ? '' : `${r.draft ? `THE BUILD YOU MADE, which his words are most likely about:\n${labelled(r.draft)}\n\n` : ''}${r.table?.length ? `${r.draft ? 'ALSO ' : ''}ON HIS TABLE, each piece as the box it fills:\n${tableText(r.table)}\n\n` : ''}`;
  if (wordsOnly) {
    const l = await ask(MODEL, Layout, [system, facts], [{ type: 'text', text: `${words}\n\n${there}${SPLIT}` }], 'low', { used, max: 8000 })
      .catch((e: Error) => (console.error(`layout: ${e.message}`), null)); // then in one piece, as before
    const n = l ? Math.min(l.machines.length, 8) : 1;
    planned(Math.max(1, n));
    if (l) show(together(r.draft, { ...l, drop: n > 1 ? l.drop : [] }, [])); // he reads at once what is coming
    if (l && n > 1) {
      more?.(n);
      l.machines.length = n;
      const made: (Model3D | undefined)[] = Array(n).fill(undefined);
      const put = (i: number) => (m: Model3D) => { made[i] = m; show(together(r.draft, l, made)); };
      const ends = await Promise.allSettled(l.machines.map((_, i) =>
        ask(MODEL, Model3D, [system, facts], [{ type: 'text', text: `${words}\n\n${there}${ONE(l, i)}` }], 'low', { used, max: 16000, onText: watch(undefined, put(i), 400) }).then(put(i))));
      if (!made.some((m) => pieces(m))) throw (ends.find((e) => e.status === 'rejected') as PromiseRejectedResult | undefined)?.reason ?? new Error('Nothing was built.');
      const short = l.machines.filter((_, i) => ends[i].status === 'rejected').map((m) => (ar ? m.ar : m.en));
      for (const e of ends) if (e.status === 'rejected') console.error(`machine: ${e.reason?.message}`);
      return together(r.draft, l, made, short.length ? (ar ? `ما خلصت: ${short.join('، ')}. قول لي أكملها.` : `Not finished: ${short.join(', ')}. Tell me to finish it.`) : l.reply);
    }
  }
  let last: (Model3D & { drop: string[] }) | undefined;
  const onText = watch(change ? r.draft : undefined, (m) => show((last = m)), 400);
  // Words alone: he is watching the table, so less thinking first.
  const o = { onText, used, max: wordsOnly ? 32000 : 64000 }, effort = wordsOnly ? 'low' : 'high';
  if (change) content.push({ type: 'text', text: there + CHANGE });
  try {
    return change ? applyEdit(r.draft, await ask(MODEL, Edit3D, [system, facts], content, effort, o)) : Model3D.parse(await ask(MODEL, Model3D, [system, facts], content, effort, o));
  } catch (e) {
    // Cut off after he watched it grow: what stands stays. (Not for a correction: that one replaces the whole build.)
    if (!(e instanceof TooLong) || r.render || !last || pieces(last) <= pieces(r.draft)) throw e;
    return { ...last, reply: ar ? 'وقفت هني، صارت طويلة. قول لي أكملها.' : 'I stopped here, it got long. Tell me to finish it.' };
  }
}

export async function recogniseParts(image: string, lang: 'en' | 'ar'): Promise<Recognised> {
  const system = `You look at a photo from an aluminium smelter and list which of these Workshop parts appear in it, so an engineer can rebuild what he sees and then improve it: straight pipe, 90° pipe elbow, flange pair, gate valve, straight duct (60×60 cm), duct elbow, inspection door, floor grating panel (100 cm), handrail section (100 cm), handrail post, fixed ladder, chain hoist, runway beam with trolley, steel tank. Only list what you can actually see; never guess hidden parts. For pipe parts judge DN50 (about 6 cm across), DN100 (about 11 cm) or DN150 (about 17 cm) from nearby objects; use "default" for other parts. Count each kind, at most 6. Write seen and reply in ${lang === 'ar' ? 'Bahraini Arabic' : 'simple English'}.`;
  return Recognised.parse(await ask(MODEL, Recognised, system, [imageBlock(image), { type: 'text', text: 'Which parts are in this photo?' }], 'low'));
}

export async function draftEmail(lang: 'en' | 'ar', pitches: Pitch[]): Promise<Email> {
  const system = `You write a short, plain email from an engineer at an aluminium smelter to his supervisor, proposing the plant improvement(s) below. Subject max 10 words. Body: a one-line greeting, one or two sentences per proposal (hazard, why it matters, the proposed solution), a line saying concept images and a slide are attached, and a polite closing asking for a short meeting or site visit. No invented figures, standards, costs or approvals. Write it in ${lang === 'ar' ? 'formal Gulf-workplace Arabic' : 'English'}. Leave the signature as just "Ammar".`;
  const list = pitches.map((p, i) => `${i + 1}. ${p.title}\nHazard: ${p.hazard}\nConsequence: ${p.consequence}\nSolution: ${p.solution}`).join('\n\n');
  return Email.parse(await ask(MODEL, Email, system, [{ type: 'text', text: list }], 'low'));
}

export async function draftPitch(lang: 'en' | 'ar', history: { role: string; text: string }[], before: string | null, after: string | null): Promise<Pitch> {
  const system = `You write one PowerPoint pitch slide for an engineer at an aluminium smelter proposing a plant improvement to his boss. Fields: title (max 8 words), hazard (the source of the risk or inefficiency), consequence (what can happen), solution (the proposed change shown in the image). Each field max 22 words, concrete, plain, in ${lang === 'ar' ? 'Arabic' : 'English'}. Do not invent figures, standards or approvals.`;
  const content: Anthropic.Beta.BetaContentBlockParam[] = [];
  if (before) content.push(imageBlock(before));
  if (after) content.push(imageBlock(after));
  content.push({ type: 'text', text: `Conversation:\n${history.map((l) => `${l.role}: ${l.text}`).join('\n')}` });
  return Pitch.parse(await ask(MODEL, Pitch, system, content, 'low'));
}
