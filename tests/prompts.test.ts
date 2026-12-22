// Ammar's real messages, chat by chat (docs/PROMPTS.md): each must reach the instructions for that kind of work,
// and what he accepted must survive to the last picture.
import { describe, expect, it } from 'vitest';
import { type DrawPlan, type Job, Plan, type Scene, TurnRequest } from '../shared/types.ts';
import { compilePrompt } from '../server/compile.ts';
import { checkPrompt, JOBS, jobOf, settle, systemFor, trailText } from '../server/prompts.ts';

const img = 'data:image/png;base64,AAAA';
type Extra = Partial<Omit<TurnRequest, 'scene'>> & { scene?: Partial<Scene> };
const turn = (sentence: string, x: Extra = {}) => TurnRequest.parse({ sentence, lang: 'en', base: img, overlay: img, w: 1000, h: 800, history: [], ...x, scene: { elements: [], marks: [], ...x.scene } });
const mark = (type: string) => ({ uid: type, type, points: [[10, 10], [200, 200]] }) as Scene['marks'][number];
const el = { uid: 'e', kind: 'part', ref: 'workshop', name: 'Pump set', prompt: 'pump', x: 1, y: 1, w: 9, h: 9, rotation: 0, flipX: false, hinge: null, sizeCm: null, url: '/files/a.png' } as Scene['elements'][number];
const plan = (x: Partial<Plan> = {}): Plan => Plan.parse({ action: 'edit', region: 'marks', expand_pct: 0, change: 'x', items: [], preserve: [], style: 'photo', assumptions: [], reply: 'ok', rule_suggestion: '', part_name: '', ...x });

describe('his sentences reach the right instructions', () => {
  const him = (...t: string[]) => t.map((text) => ({ role: 'user' as const, text }));
  const cases: [string, Job, Extra?][] = [
    // chat 1: pit cover holder
    ['Make it 3d', 'look'], ['Make it same as stopre', 'edit'], ['سو البايب يدخل في البيب الثاني', 'edit'], ['ركب برغي تحت له', 'edit'],
    // chat 3: showing the thing
    ['Put flat bar for holding the door box', 'edit'], ['Put Same this in the box', 'like_this', { refs: [img] }],
    ['Put door holder on the red color mark', 'edit', { scene: { marks: [mark('pen')] } }],
    // chat 4: the car
    ['ضع صورة الكمارو في معرض كار شو', 'edit'], ['بعد افخم', 'edit'], ['سوها خلفيه للتلفون', 'look'],
    ['اوكي', 'look', { history: him('سوها خلفيه للتلفون') }],
    // chat 5 and 6: Workshop build, then a photo he drew on
    ['Make it real', 'workshop', { kind: 'workshop' }],
    ['Photoreal: turn this Workshop drawing into a real photo of exactly this assembly.', 'workshop'], // apps that don't send kind
    ['Put u pipe same the red line', 'sketch_on_photo', { scene: { marks: [mark('sketch')] } }],
    ['Make it little down', 'edit'], ['Make it real', 'look', { kind: 'made' }], ['Remove the bolts', 'remove'],
    ['وش فيك اليوم تعبان ما تفهم ويش اقول لك', 'remove', { history: him('Remove the bolts') }],
    ['fix it', 'remove', { history: him('Remove the bolts', 'ok') }],
    ['حاول ترجع الكوع مكانه', 'edit'], ['Raise only the right leg of the U-pipe a little', 'edit'],
    ['Make this a clean 3D render of the same design.', 'look'],
    // the drawing page, placed elements, the eraser, an empty board
    ['Turn my drawing into the real thing', 'drawing', { kind: 'sketch', scene: { drawing: true } }],
    ['make this a real steel door', 'edit', { scene: { marks: [mark('point')] } }],
    ['make it real', 'place', { scene: { elements: [el] } }], ['this', 'remove', { scene: { marks: [mark('erase')] } }],
    ['شيل هذا', 'remove', { scene: { marks: [mark('pen')] } }], ['a pump on a skid', 'new', { base: null, kind: 'blank' }],
    ['add a handrail on the platform edge', 'edit', { refs: [img] }],
    // the same wishes in other words (loop 2: half of these went to the wrong place at first)
    ...['make it 3 d', 'three d', 'make it reel', 'خلها حقيقية', 'سوها ثلاثية الابعاد', 'show from side', 'شوفها من الجنب', 'phone background', 'for my phone', 'ok make it 3d'].map((t) => [t, 'look'] as [string, Job]),
    ...['no bolts', 'without bolts', 'بدون براغي', 'take the bolts out', 'I dont want the handwheel', 'ما ابي البراغي', 'yes remove it'].map((t) => [t, 'remove'] as [string, Job]),
    ...['ارفعها من فوق', 'مد البايب من فوق', 'حط البايب من داخل الخزان', 'change the background to night', 'المنازل', 'add real valve here', 'put real door', 'no make it lower', 'البايب ما بين الخزانين', 'خزان بعيد عن الباب', 'real size of the pipe is 10 cm'].map((t) => [t, 'edit'] as [string, Job]),
    ...['not good', 'again please', 'same thing', 'لا مو كذا', 'still there', 'the bolts still there', 'البراغي باقية', 'ما تغير شي', 'nothing changed', 'لا'].map((t) => [t, 'remove', { history: him('Remove the bolts') }] as [string, Job, Extra]),
    ['make this pipe really thick', 'edit'], ['take a photo of the area', 'edit'], ['hey', 'edit'],
  ];
  it.each(cases)('%s → %s', (sentence, job, extra) => expect(jobOf(turn(sentence, extra))).toBe(job));
});

describe('no job sees another job’s instructions', () => {
  const memory = { rules: [], specs: [], glossary: [] };
  it.each(Object.keys(JOBS) as Job[])('%s', (job) => {
    const text = systemFor(job, memory).join('\n');
    expect(text.match(/<job name=/g)).toHaveLength(1);
    expect(text).toContain(JOBS[job]);
  });
});

describe('what he accepted is never lost', () => {
  it('chat 6: the bolts he removed stay removed through "make it 3d"', () => {
    const removed = settle(turn('Remove the bolts', { design: ['U-pipe joins the two flanges', 'eight bolts on each flange'] }), plan({ design_add: ['no bolts on either flange'], design_drop: [2] }));
    expect(removed.design).toEqual(['U-pipe joins the two flanges', 'no bolts on either flange']);
    const shown = settle(turn('Make this a clean 3D render of the same design.', { design: removed.design }), plan({ action: 'generate', region: 'whole', style: '3d_render' }));
    const p = compilePrompt(shown, { elements: [], marks: [] });
    expect(p).toContain('- no bolts on either flange');
    expect(p).not.toMatch(/visible bolts|bolted/); // the old prompt asked for them back every time
    expect(p).toContain('background and surroundings');
    expect(checkPrompt('look', shown.design, 'en')).toContain('no bolts on either flange');
  });
  it('a question changes nothing', () => {
    expect(settle(turn('?', { design: ['a'] }), plan({ action: 'reply', design_add: ['b'], design_drop: [1] })).design).toEqual(['a']);
  });
  it('Claude is told what each picture missed', () => {
    const t = trailText({ trail: [{ asked: '', did: '', missed: '' }, { asked: 'Remove the bolts', did: 'Remove all bolts', missed: 'the left bolts are still there' }], design: [] });
    expect(t).toContain('2. He asked: "Remove the bolts" → Remove all bolts [MISSED: the left bolts are still there]');
  });
});

describe('what code guarantees', () => {
  it('no E1 or M1 in anything he reads', () => {
    const p = settle(turn('x', { scene: { elements: [el] } }), plan({ reply: 'E1 goes to M2.', assumptions: [{ text: 'E1', alt: 'Move E1 up' }] }));
    expect(p.reply).toBe('Pump set goes to the marked spot.');
    expect(p.assumptions[0].alt).toBe('Move Pump set up');
  });
  it('"ok" never gets another Go / Change', () => expect(settle(turn('اوكي'), plan({ confirm: true })).confirm).toBe(false));
  it('a drawing is always remade whole, never patched on its paper', () => {
    const p = settle(turn('make it real', { kind: 'sketch', scene: { drawing: true } }), plan());
    expect([p.action, p.region, p.job]).toEqual(['generate', 'whole', 'drawing']);
  });
});

describe('each picture sent to the image model has a role', () => {
  const draw = (x: Partial<DrawPlan>): DrawPlan => ({ ...plan(), job: 'edit', design: [], ...x });
  const none: Scene = { elements: [], marks: [] };
  it('his photo is the object, a site photo is only the place, an element is itself', () => {
    expect(compilePrompt(draw({ job: 'like_this', use_ref: true }), none, 1)).toContain('Image 2: reference photo of the exact object');
    expect(compilePrompt(draw({ job: 'look', region: 'whole' }), none, 1)).toContain('Image 2: the original photo of this place');
    const both = compilePrompt(draw({ job: 'place', use_ref: true }), { elements: [el], marks: [] }, 2);
    expect(both).toContain('Image 2: reference photo');
    expect(both).toContain('Image 3: E1 (Pump set)');
  });
  it('one task, first, for every job', () => {
    for (const job of Object.keys(JOBS) as Job[]) expect(compilePrompt(draw({ job, region: 'whole' }), none).match(/^TASK: /gm), job).toHaveLength(1);
  });
});
