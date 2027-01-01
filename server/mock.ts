// Demo mode (no API keys): a rule-based stand-in for Claude and an echo renderer.
// It exercises the full flow; it says nothing about real image quality.
import type { PartFromPhoto, Check, Email, Pitch, Plan, Recognised, RenderEvent, TurnRequest } from '../shared/types.ts';
import type { Model3D, SketchRequest } from '../shared/types.ts';
import { applyEdit } from './model3d.ts';

const AR = /[؀-ۿ]/;
const has = (s: string, re: RegExp) => re.test(s.toLowerCase());

export function mockPlan(req: TurnRequest): Plan {
  const s = req.sentence;
  const ar = AR.test(s);
  const { elements, marks } = req.scene;
  const regionMarks = marks.filter((m) => m.type !== 'text' && m.type !== 'dimension');
  const say = (en: string, a: string) => (ar ? a : en);
  const base: Plan = {
    action: 'edit', region: 'whole', expand_pct: 0, change: s, items: [], preserve: [], style: 'photo',
    assumptions: [], reply: '', rule_suggestion: '', part_name: '', remove_boxes: [], confirm: false, see_through: 0, see_through_existing: false, use_ref: false, aspect: 'keep', design_add: [], design_drop: [],
  };

  if (has(s, /^(no|not|wrong)\b|^(لا|غلط|مو كذا)/)) base.rule_suggestion = say(`When I say "${s}", apply it literally.`, `لما أقول "${s}" نفّذها حرفيًا.`);

  if (has(s, /\b(make|create) (me )?(a |an )?.*\b(element|part)\b|سو(ي|ّي) لي (قطعة|عنصر)/)) {
    const name = s.replace(/.*\b(?:make|create) (?:me )?(?:a |an )?/i, '').replace(/\b(element|part)\b.*/i, '').trim() || 'part';
    return { ...base, action: 'make_part', part_name: name, change: `Create a ${name} part`, reply: say(`Making a "${name}" part for your library.`, `أسوي لك قطعة "${name}" في مكتبتك.`) };
  }

  const wants3d = has(s, /\b3d\b|three.?d|render|ثلاثي|ثري دي|3 ?دي/);
  if (!req.base || wants3d) {
    return {
      ...base, action: 'generate', region: 'whole', style: elements.length || wants3d ? '3d_render' : 'photo',
      change: wants3d ? 'Render the whole scene as a convincing 3D industrial image, keeping every object, position and proportion.' : s,
      items: elements.map((e, i) => ({ tag: `E${i + 1}`, what: e.prompt, material: 'steel', size_cm: e.sizeCm ? `${e.sizeCm[0]} × ${e.sizeCm[1]} cm` : '', position: 'as placed', orientation: e.hinge ? `hinge on the ${e.hinge}` : '' })),
      preserve: ['every existing object and its position'],
      reply: say('Demo mode: rendering the whole scene in 3D.', 'وضع التجربة: أحوّل المشهد كامل إلى 3D.'),
    };
  }

  const region = regionMarks.length && elements.length ? 'marks_and_elements' : regionMarks.length ? 'marks' : elements.length ? 'elements' : null;
  if (!region) {
    if (has(s, /\b(here|there|put|add|place)\b|هنا|حط|ضيف|أضف/)) return { ...base, action: 'reply', reply: say('Tap where it should go.', 'اضغط على المكان.') };
    return { ...base, region: 'whole', reply: say('Demo mode: applying that to the whole image.', 'وضع التجربة: أطبّقها على الصورة كاملة.') };
  }

  const door = has(s, /door|gate|باب|بوابة/);
  const doorEl = elements.find((e) => e.hinge);
  const plan: Plan = {
    ...base, region, design_add: [s.slice(0, 120)],
    expand_pct: 3,
    change: s,
    items: [
      ...elements.map((e, i) => ({ tag: `E${i + 1}`, what: e.prompt, material: 'steel', size_cm: e.sizeCm ? `${e.sizeCm[0]} × ${e.sizeCm[1]} cm` : '', position: 'exactly as placed', orientation: e.hinge ? `hinge on the ${e.hinge}` : '' })),
      ...(elements.length ? [] : [{ tag: 'M1', what: s, material: door ? 'steel' : '', size_cm: '', position: 'inside the red mark', orientation: door ? 'hinge on the left' : '' }]),
    ],
    preserve: ['surrounding equipment', 'pipes, ducts and handrails near the mark', 'floor and walls'],
    reply: say('Demo mode: editing only the marked area.', 'وضع التجربة: أعدّل المنطقة المحددة فقط.'),
  };
  if (door && !doorEl) plan.assumptions.push({ text: say('Hinge on the left', 'المفصلة يسار'), alt: say('Put the hinge on the right', 'خل المفصلة يمين') });
  // The object his marks pick: a box round the marked spot stands in for the object Claude would find.
  const pts = regionMarks.flatMap((m) => m.points);
  if (pts.length) {
    const short = Math.min(req.w, req.h) * 0.08;
    const xs = pts.map((p) => p[0]), ys = pts.map((p) => p[1]);
    const box = { x0: (Math.min(...xs) - short) / req.w * 100, y0: (Math.min(...ys) - short) / req.h * 100, x1: (Math.max(...xs) + short) / req.w * 100, y1: (Math.max(...ys) + short) / req.h * 100 };
    plan.remove_boxes = [{ x0: Math.max(0, box.x0), y0: Math.max(0, box.y0), x1: Math.min(100, box.x1), y1: Math.min(100, box.y1) }];
    // "this" with only a dot or arrow: confirm the object first (Claude does this when two objects could fit).
    if (has(s, /\b(this|that)\b|هذا|هذي|ذا/) && regionMarks.every((m) => m.type === 'point' || m.type === 'arrow')) {
      const named = s.replace(/\b(this|that)\b|هذا|هذي|ذا/i, say('the object at the dot', 'الشي اللي عند النقطة'));
      return { ...plan, action: 'reply', reply: say('Demo: this one?', 'تجربة: هذا؟'), assumptions: [{ text: say('Yes', 'إيه'), alt: named }, { text: say('The one next to it', 'اللي جنبه'), alt: say(`${named}, the one next to it`, `${named}، اللي جنبه`) }] };
    }
  }
  if (has(s, /transparen|see.?through|glass|شفاف|من خلال/)) Object.assign(plan, { see_through: 0.5, see_through_existing: !elements.length, confirm: true, change: elements.length ? s : 'Remove the marked object and show what is behind it', reply: say("Demo: I'll draw it solid, then make it 50% see-through.", 'تجربة: أرسمه، وبعدين أخليه شفاف ٥٠٪.') });
  if (has(s, /[\d٠-٩]+\s*(cm|mm|سم|ملم)/)) Object.assign(plan, { confirm: true, reply: say("Demo: I'll make it that size, all round.", 'تجربة: أسويه بهالمقاس من كل جهة.') });
  return plan;
}

/** Demo: a pump-like box on a base with an inlet and an outlet, so snapping can be tried without a key. */
export function mockPartFromPhoto(hint: string, lang: 'en' | 'ar'): PartFromPhoto {
  const ar = lang === 'ar';
  return {
    can_make: true, reply: ar ? 'تجربة: سويت لك مضخة كقطعة.' : 'Demo: made a pump as a part.', en: 'Demo pump', ar: 'مضخة تجربة',
    w: 120, h: 70, d: 50,
    shapes: [
      { shape: 'box', axis: 'y', at: [0, 4, 0], size: [120, 8, 50], colour: 'grey' },
      { shape: 'cylinder', axis: 'x', at: [-20, 38, 0], size: [44, 60, 0], colour: 'blue' },
      { shape: 'box', axis: 'y', at: [38, 32, 0], size: [40, 40, 36], colour: 'green' },
    ],
    nozzles: [{ side: 'left', across: 0.5, up: 0.55, dn: 'DN100' }, { side: 'right', across: 0.5, up: 0.8, dn: 'DN100' }],
  };
}

/** Demo: a small pump house, using every kind of piece. */
export function mockSketch({ lang, draft, render, table }: SketchRequest): Model3D & { drop?: string[] } {
  // A change: one more tank on top of whatever is there.
  if (!render && (draft || table?.length)) {
    const tank = { en: 'Header tank', ar: 'خزان علوي', base: 'round' as const, outline: [], at: [0, 380, 0], w: 100, h: 90, d: 100, lying: 'no' as const, top: 'straight' as const, colour: 'green' as const, holes: [] };
    return applyEdit(draft, { can_make: true, sizes: 'guess', en: 'Tank', ar: 'خزان', reply: lang === 'ar' ? 'تجربة: زدت خزان فوق.' : 'Demo: added a tank on top.', blocks: [tank], walls: [], roof: draft?.roof ?? 'none', pipes: [], parts: [], drop: [] });
  }
  const wall = (from: number[], to: number[], openings: Model3D['walls'][number]['openings'] = []) => ({ from, to, high: 260, thick: 15, colour: 'white' as const, openings });
  return {
    can_make: true, sizes: 'guess', en: 'Demo pump house', ar: 'غرفة مضخة تجربة',
    reply: lang === 'ar' ? 'تجربة: غرفة صغيرة، خمّنت عرضها 4 متر.' : 'Demo: a small house, I guessed 4 m wide.',
    walls: [
      wall([-200, 150], [200, 150], [{ kind: 'door', along: 110, sill: 0, w: 90, h: 210 }, { kind: 'window', along: 290, sill: 100, w: 110, h: 90 }]),
      wall([200, 150], [200, -150], [{ kind: 'window', along: 150, sill: 100, w: 120, h: 90 }]), wall([200, -150], [-200, -150]), wall([-200, -150], [-200, 150]),
    ],
    roof: 'gable',
    blocks: [
      { en: 'Step', ar: 'درجة', base: 'box', outline: [], at: [-90, 0, 185], w: 120, h: 12, d: 50, lying: 'no', top: 'straight', colour: 'concrete', holes: [] },
      { en: 'Water tank', ar: 'خزان ماي', base: 'round', outline: [], at: [300, 0, 60], w: 110, h: 160, d: 110, lying: 'no', top: 'straight', colour: 'blue', holes: [] },
    ],
    pipes: [{ dn: 'DN50', points: [[300, 160, 60], [300, 210, 60], [300, 210, -120], [300, 0, -120]] }],
    parts: [{ id: 'fire-hydrant', at: [-300, 0, 100], turns: 0 }],
  };
}

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

export async function* mockRender(image: string): AsyncGenerator<RenderEvent> {
  const b64 = image.slice(image.indexOf(',') + 1);
  await wait(500); yield { type: 'partial', b64 };
  await wait(500); yield { type: 'partial', b64 };
  await wait(400 + Number(process.env.MOCK_RENDER_MS || 0)); yield { type: 'image', b64 }; // MOCK_RENDER_MS: a slow render, to test leaving the app mid-picture
}

// Demo: a rounded blob round the tap stands in for the object's traced outline.
export const mockLocate = (x: number, y: number, lang: 'en' | 'ar') => ({
  found: true, name: lang === 'ar' ? 'الشي المحدد' : 'the tapped object',
  x0: Math.max(0, x - 12), y0: Math.max(0, y - 10), x1: Math.min(100, x + 12), y1: Math.min(100, y + 10),
  outline: Array.from({ length: 24 }, (_, i) => {
    const t = (i / 24) * 2 * Math.PI, r = 1 + 0.25 * Math.sin(3 * t);
    return [Math.min(100, Math.max(0, x + 12 * r * Math.cos(t))), Math.min(100, Math.max(0, y + 6 * r * Math.sin(t)))];
  }),
});

export const mockCheck = (): Check => ({ ok: true, issue: '', fix: '' });

export const mockPitch = (lang: 'en' | 'ar', history: { role: string; text: string }[]): Pitch => {
  const last = [...history].reverse().find((l) => l.role === 'user')?.text || '';
  return lang === 'ar'
    ? { title: 'مقترح تحسين في الموقع', hazard: 'الوضع الحالي يسبب خطرًا أو تأخيرًا في العمل.', consequence: 'احتمال إصابة أو توقف في الإنتاج.', solution: last || 'التعديل الموضح في الصورة.' }
    : { title: 'Proposed site improvement', hazard: 'The current setup creates a risk or slows the work.', consequence: 'Possible injury or production downtime.', solution: last || 'The change shown in the image.' };
};

export const mockEmail = (lang: 'en' | 'ar', pitches: Pitch[]): Email => {
  const lines = pitches.map((p, i) => `${i + 1}. ${p.title}: ${p.solution}`).join('\n');
  return lang === 'ar'
    ? { subject: `مقترح تحسين: ${pitches[0].title}`, body: `السلام عليكم،\n\nأقترح التحسينات التالية في الموقع:\n${lines}\n\nمرفق الصور التوضيحية والشريحة. أتمنى نحدد وقت قصير لزيارة الموقع.\n\nعمّار` }
    : { subject: `Improvement proposal: ${pitches[0].title}`, body: `Hello,\n\nI would like to propose the following improvement${pitches.length > 1 ? 's' : ''}:\n${lines}\n\nConcept images and a slide are attached. Could we find a short time for a site visit?\n\nAmmar` };
};

export const mockTranscribe = (lang: string) => (lang === 'ar' ? 'حط باب حديد هنا' : 'put a metal door here');

export function mockRecognise(lang: 'en' | 'ar'): Recognised {
  return {
    parts: [
      { part: 'pipe-straight', size: 'DN100', count: 2, seen: lang === 'ar' ? 'الخط العلوي' : 'the top line' },
      { part: 'flange-pair', size: 'DN100', count: 1, seen: lang === 'ar' ? 'وسط الخط' : 'middle of the line' },
      { part: 'gate-valve', size: 'DN100', count: 1, seen: lang === 'ar' ? 'يمين الخط' : 'right of the line' },
    ],
    reply: lang === 'ar' ? 'وضع تجريبي: هذي قطع مثال.' : 'Demo mode: these are example parts.',
  };
}

export function mockPartSvg(name: string): string {
  const safe = name.replace(/[<>&"']/g, '').slice(0, 28);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 120" width="160" height="120"><rect x="10" y="14" width="140" height="78" rx="10" fill="#E6E9ED" stroke="#2A2F36" stroke-width="2.5" stroke-dasharray="6 5"/><text x="80" y="58" font-family="system-ui,sans-serif" font-size="13" text-anchor="middle" fill="#2A2F36">${safe}</text><text x="80" y="110" font-family="system-ui,sans-serif" font-size="10" text-anchor="middle" fill="#5B636E">demo part</text></svg>`;
}
