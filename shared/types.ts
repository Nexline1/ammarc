// The contract between the canvas, Claude and the image renderer.
// Everything that crosses the server boundary is validated with these schemas.
import { z } from 'zod';

export const BRAND = { name: 'Ammarc', tagline: 'Say it. See it built.', taglineAr: 'قلها… وشوفها مبنية.' };

export const Lang = z.enum(['en', 'ar']);
export type Lang = z.infer<typeof Lang>;

// ---------- Scene (what's on the board, in base-image pixels) ----------
export const SceneElement = z.object({
  uid: z.string(),
  kind: z.enum(['catalog', 'part']), // catalog = drawn library item, part = cut from his own photo / generated
  ref: z.string(), // catalog id or part file id
  name: z.string(),
  prompt: z.string(), // physical description for the image model
  x: z.number(), y: z.number(), // centre
  w: z.number(), h: z.number(),
  rotation: z.number(), // degrees
  flipX: z.boolean(),
  hinge: z.enum(['left', 'right']).nullable(),
  sizeCm: z.tuple([z.number(), z.number()]).nullable(),
  // Fitted to perspective: the picture's corners (TL, TR, BR, BL) in the element's own box, -0.5…0.5 of w/h.
  quad: z.array(z.tuple([z.number(), z.number()])).length(4).optional(),
  url: z.string(),
});
export type SceneElement = z.infer<typeof SceneElement>;

const Pt = z.tuple([z.number(), z.number()]);
export const Mark = z.object({
  uid: z.string(),
  type: z.enum(['pen', 'point', 'arrow', 'dimension', 'text', 'erase', 'sketch']), // sketch: a pencil line of the thing itself, not a pointer; erase: eraser strokes over what he wants gone
  points: z.array(Pt), // pen: path; point: [p]; arrow/dimension: [from, to]; text: [anchor]
  text: z.string().optional(), // dimension value ("90 cm") or note text
  width: z.number().positive().optional(), // pen only: a brush stroke this thick (image px) paints an area, instead of a circle around it
  color: z.string().max(20).optional(), // sketch only
});
export type Mark = z.infer<typeof Mark>;

export const Scene = z.object({
  elements: z.array(SceneElement),
  marks: z.array(Mark),
  // Set from one dimension line on something of known size. Approximate: true near that plane only.
  scale: z.object({ pxPerCm: z.number().positive() }).optional(),
  drawing: z.boolean().optional(), // the picture itself is his hand drawing on blank paper, not a photo
});
export type Scene = z.infer<typeof Scene>;

// ---------- Plan (Claude's structured reading of one sentence) ----------
export const PlanItem = z.object({
  tag: z.string().describe('E1/E2… for a dropped element, M1… for a mark, or "new"'),
  what: z.string(),
  material: z.string(),
  size_cm: z.string().describe('only if he gave it or the element carries it, else ""'),
  position: z.string(),
  orientation: z.string().describe('hinge side, opening direction, facing; "" if not relevant'),
});

export const Plan = z.object({
  action: z.enum(['edit', 'generate', 'reply', 'make_part']),
  region: z.enum(['marks', 'elements', 'marks_and_elements', 'whole']),
  expand_pct: z.number().describe('extra margin the change needs around his marks/elements, as % of the image\'s shorter side (0–25); e.g. a door wider than the circle. 0 if none'),
  change: z.string().describe('one sentence: exactly what changes'),
  items: z.array(PlanItem),
  preserve: z.array(z.string()).describe('visible things near the region that must stay exactly as they are'),
  style: z.enum(['photo', '3d_render', 'drawing']),
  assumptions: z.array(z.object({ text: z.string(), alt: z.string() })).describe('each guess you made, with the one-tap alternative'),
  reply: z.string().describe('1–2 short sentences to him, in his language'),
  rule_suggestion: z.string().describe('a reusable rule when he corrected a previous result, else ""'),
  part_name: z.string().describe('for make_part: the part to create, else ""'),
  see_through: z.number().min(0).max(0.9).default(0)
    .describe('0 normally. For a see-through / transparent / glass-like object he wants to see behind: 0.35–0.6 (how much of what is behind shows). Describe the object as solid in change; the app blends it over the photo.'),
  see_through_existing: z.boolean().default(false)
    .describe('true when the see-through object is ALREADY in the photo: then change removes it and shows what is behind it (the hole, the pipe), and the app keeps part of the object on top.'),
  aspect: z.enum(['keep', 'portrait', 'landscape', 'square']).default('keep').describe('change the picture shape: portrait for a phone wallpaper, story or poster; landscape for a banner or desktop; square. keep otherwise'),
  use_ref: z.boolean().default(false)
    .describe('true only when his words point at the reference photo he sent earlier ("this", "same as this", "like this", "مثل هذا"): the image model then gets that photo as the object to copy. false otherwise.'),
  confirm: z.boolean().default(false)
    .describe('true when getting it wrong would waste a render: a size or gap, see-through, a target that is not obvious. The app then shows your reply with Go / Change before drawing.'),
  remove_boxes: z.array(z.object({ x0: z.number(), y0: z.number(), x1: z.number(), y1: z.number() }))
    .default([]) // the 1.5.0 Android app sends plans without it
    .describe('for each existing object the change is about (pointed at, circled, erased, or named): a box around the WHOLE object in % of the image (0–100), including the parts his marks missed (and its shadow when removing); for a new object he did not mark: where it goes; [] for whole-image changes'),
  design_add: z.array(z.string().max(300)).default([]).describe('1–4 short facts that are true from now on and must stay true, including what is gone; [] for a reply'),
  design_drop: z.array(z.number().int()).default([]).describe('numbers of the DESIGN SO FAR lines this change makes untrue'),
});
export type Plan = z.infer<typeof Plan>;

/** What kind of work a turn is. Code picks it (server/prompts.ts); each has its own instructions for both models. */
export const Job = z.enum(['edit', 'remove', 'look', 'like_this', 'place', 'workshop', 'drawing', 'sketch_on_photo', 'new']);
export type Job = z.infer<typeof Job>;
/** A plan with what code adds: its job, and the design as it stands once this is drawn. */
export const DrawPlan = Plan.extend({ job: Job.default('edit'), design: z.array(z.string()).max(60).default([]) });
export type DrawPlan = z.infer<typeof DrawPlan>;

export const Check = z.object({
  ok: z.boolean(),
  issue: z.string().describe('what is wrong, in his language; "" when ok'),
  fix: z.string().describe('a one-sentence correction to send as the next request; "" when ok'),
});
export type Check = z.infer<typeof Check>;

export const Pitch = z.object({ title: z.string(), hazard: z.string(), consequence: z.string(), solution: z.string() });
export type Pitch = z.infer<typeof Pitch>;

// ---------- Requests ----------
const DataUrl = z.string().startsWith('data:image/').max(30_000_000);
export const ChatLine = z.object({ role: z.enum(['user', 'agent']), text: z.string().max(8000) });

export const TurnRequest = z.object({
  sentence: z.string().min(1).max(6000),
  lang: Lang,
  base: DataUrl.nullable(), // current version (null = empty board)
  overlay: DataUrl.nullable(), // base + elements + red marks + numbered tags
  w: z.number().int().positive(), // base image size in px (scene coordinates)
  h: z.number().int().positive(),
  scene: Scene,
  history: z.array(ChatLine).max(12),
  instructions: z.string().max(4000).default(''), // the project's standing instructions, when the idea sits in one
  refs: z.array(DataUrl).max(2).default([]), // a photo he sent just before ("same as this"): the object to copy
  // The memory of the idea: one step per picture from the first to the current one, and what he accepted on the way.
  kind: z.enum(['photo', 'blank', 'sketch', 'workshop', 'made']).default('photo'), // what the current picture is
  trail: z.array(z.object({ asked: z.string().max(300), did: z.string().max(600), missed: z.string().max(400) })).max(20).default([]),
  design: z.array(z.string().max(300)).max(60).default([]),
  first: DataUrl.nullable().default(null), // how it started
  previous: DataUrl.nullable().default(null), // before the last change
});
export type TurnRequest = z.infer<typeof TurnRequest>;

export const RenderRequest = z.object({
  plan: DrawPlan,
  scene: Scene,
  image: DataUrl, // flattened composite at API size
  mask: DataUrl.nullable(), // transparent = editable
  refs: z.array(DataUrl).max(8),
  size: z.string().regex(/^\d+x\d+$/),
});
export type RenderRequest = z.infer<typeof RenderRequest>;

// Select tool: the object under his tap.
// ---------- His own Workshop part, from a photo ----------
// Claude reads the photo as a few simple shapes (the Workshop's own drawing style) plus the pipe connections;
// the app builds it like any built-in part, so elbows, valves and flanges snap to it.
const Colour = z.enum(['grey', 'aluminium', 'blue', 'green', 'yellow', 'orange', 'red', 'black', 'copper', 'white']);
const Num = z.number().min(-1000).max(1000);
export const Shape = z.object({
  shape: z.enum(['box', 'cylinder']),
  axis: z.enum(['x', 'y', 'z']).default('y').describe('cylinder only: the direction its length runs (y = upright)'),
  at: z.array(Num).length(3).describe('centre [x, y, z] in cm; y is up, the floor is y = 0, the part is centred on x = 0, z = 0'),
  size: z.array(z.number().min(0).max(2000)).length(3).describe('box: [width x, height y, depth z] cm. cylinder: [diameter, length, 0]'),
  colour: Colour,
});
export const Nozzle = z.object({
  side: z.enum(['left', 'right', 'front', 'back']).describe('left = -x, right = +x, front = +z, back = -z'),
  across: z.number().min(0).max(1).describe('where along that face, 0 = one end, 1 = the other'),
  up: z.number().min(0).max(1).describe('height on the face, 0 = bottom, 1 = top'),
  dn: z.enum(['DN50', 'DN100', 'DN150']),
});
export const CustomPart = z.object({
  id: z.string().regex(/^my-[a-z0-9-]{4,40}$/),
  en: z.string().min(1).max(40),
  ar: z.string().min(1).max(40),
  w: z.number().min(5).max(2000), h: z.number().min(5).max(2000), d: z.number().min(5).max(2000),
  shapes: z.array(Shape).min(1).max(24),
  nozzles: z.array(Nozzle).max(6),
  hidden: z.boolean().default(false),
  at: z.number().default(0),
});
export type CustomPart = z.infer<typeof CustomPart>;
export const PartFromPhoto = z.object({
  can_make: z.boolean().describe('false when the photo has no single clear machine or part to model'),
  reply: z.string().describe('one short sentence to him: what you made, or why you cannot'),
  en: z.string().max(40), ar: z.string().max(40),
  w: z.number().min(5).max(2000), h: z.number().min(5).max(2000), d: z.number().min(5).max(2000),
  shapes: z.array(Shape).max(24),
  nozzles: z.array(Nozzle).max(6),
});
export type PartFromPhoto = z.infer<typeof PartFromPhoto>;
export const PartFromPhotoRequest = z.object({ image: DataUrl, hint: z.string().max(2000).default(''), lang: Lang });

export const LocateRequest = z.object({ image: DataUrl, x: z.number().min(0).max(100), y: z.number().min(0).max(100), lang: Lang });
export const Located = z.object({
  found: z.boolean().describe('false when the tap is on empty floor, wall or sky with no distinct object'),
  name: z.string().describe('2–4 words in his language naming the object, e.g. "yellow gate valve"'),
  x0: z.number(), y0: z.number(), x1: z.number(), y1: z.number(),
  outline: z.array(z.array(z.number()).length(2)).max(80).default([])
    .describe("the object's own outline as [x, y] points in % of the image, in order round its edge, 12–60 points: tight on its visible edge, following its shape (a pipe is a thin band along the pipe, an elbow follows the bend). Nothing behind or beside it inside."),
});
export type Located = z.infer<typeof Located>;
export const CheckRequest = z.object({ sentence: z.string().max(6000), plan: DrawPlan, before: DataUrl, after: DataUrl, lang: Lang });
export const PitchRequest = z.object({ lang: Lang, history: z.array(ChatLine).max(20), before: DataUrl.nullable(), after: DataUrl.nullable() });
export const Email = z.object({ subject: z.string(), body: z.string() });
export type Email = z.infer<typeof Email>;
export const EmailRequest = z.object({ lang: Lang, pitches: z.array(Pitch).min(1).max(12) });
// Photo with a red dot on the equipment to cut out, already at an API size.
export const CutoutRequest = z.object({ image: DataUrl, size: z.string().regex(/^\d+x\d+$/) });

// Recognise: his photo -> the Workshop parts it shows, so he can start from what is already there.
export const WORKSHOP_PARTS = ['pipe-straight', 'pipe-elbow-90', 'flange-pair', 'gate-valve', 'duct-straight', 'duct-elbow', 'inspection-door',
  'grating-panel', 'handrail-section', 'handrail-post', 'ladder', 'chain-hoist', 'beam-trolley', 'steel-tank',
  'check-valve', 'ball-valve', 'butterfly-valve', 'globe-valve', 'y-strainer', 'pipe-tee', 'pipe-reducer', 'pipe-support', 'expansion-joint',
  'centrifugal-pump', 'air-receiver', 'fire-hydrant', 'safety-shower', 'duct-damper', 'duct-fan', 'bag-filter', 'exhaust-stack',
  'steel-column', 'steel-beam', 'angle-bracket', 'flat-bar', 'concrete-trench', 'hinged-cover', 'crucible', 'anode-assembly', 'jib-crane'] as const;
/// Everything on the Workshop's shelf, for a model read from a sketch.
export const SKETCH_PARTS = [...WORKSHOP_PARTS,
  'control-valve', 'motor-valve', 'relief-valve', 'flow-meter', 'pressure-transmitter', 'temperature-probe', 'sight-glass', 'spectacle-blind',
  'pipe-cross', 'pipe-wall-bracket', 'pipe-hanger', 'steam-trap', 'filter-vessel', 'hose-reel', 'water-tap', 'vertical-pump',
  'gear-pump', 'dosing-pump', 'sump-pump', 'air-compressor', 'blower', 'centrifugal-fan', 'heat-exchanger', 'plate-exchanger',
  'cooling-tower', 'vertical-tank', 'horizontal-tank', 'mixing-tank', 'ibc-tank', 'hopper', 'silo', 'belt-conveyor',
  'conveyor-drive', 'screw-conveyor', 'bucket-elevator', 'electric-motor', 'gearbox', 'generator', 'drum', 'cable-tray',
  'cable-tray-bend', 'cable-tray-support', 'control-panel', 'mcc-panel', 'junction-box', 'push-button-station', 'transformer', 'light-pole',
  'light-fitting', 'camera-pole', 'beacon', 'caged-ladder', 'work-platform', 'crossover', 'scaffold', 'roof-truss',
  'cross-brace', 'steel-channel', 'square-tube', 'concrete-plinth', 'concrete-column', 'wall-plain', 'wall-door', 'wall-window',
  'roller-door', 'roof-sheet', 'site-cabin', 'fence', 'guard-barrier', 'bollard', 'concrete-barrier', 'bund',
  'fire-extinguisher', 'safety-sign', 'traffic-cone', 'pallet', 'waste-skip', 'person', 'overhead-crane', 'gantry',
  'scissor-lift', 'forklift',
] as const;
export const RecogniseRequest = z.object({ image: DataUrl, lang: Lang });
export const Recognised = z.object({
  parts: z.array(z.object({
    part: z.enum(WORKSHOP_PARTS),
    size: z.enum(['DN50', 'DN100', 'DN150', 'default']).describe('pipe size for pipe parts, judged from the photo; "default" for every other part'),
    count: z.number().int().min(1).max(6),
    seen: z.string().describe('where it is in the photo, a few plain words in his language'),
  })).max(12),
  reply: z.string().describe('one short sentence in his language: what was found, or that nothing matched'),
});
export type Recognised = z.infer<typeof Recognised>;

// ---------- Memory (visible, editable) ----------
export const Memory = z.object({
  rules: z.array(z.object({ id: z.string(), text: z.string().max(500) })),
  specs: z.array(z.object({ id: z.string(), part: z.string(), spec: z.string() })),
  glossary: z.array(z.object({ id: z.string(), says: z.string(), means: z.string() })),
});
export type Memory = z.infer<typeof Memory>;

// ---------- Projects ----------
export const Version = z.object({ id: z.string(), file: z.string(), note: z.string(), parent: z.string().nullable(), at: z.number(),
  did: z.string().optional(), missed: z.string().optional(), look: z.string().optional(), design: z.array(z.string()).optional(), // the memory of the idea, kept with each picture
});
export type Version = z.infer<typeof Version>;
export const Message = z.object({
  id: z.string(),
  role: z.enum(['user', 'agent']),
  text: z.string(),
  chips: z.array(z.object({ label: z.string(), send: z.string() })).optional(),
  rule: z.string().optional(),
  fix: z.string().optional(),
  version: z.string().optional(), // the picture this message shows (the phone app's chat view)
  peek: z.string().optional(), // a picture file shown with a question ("This one?"), not a version of his idea
});
export type Message = z.infer<typeof Message>;
export const Project = z.object({
  id: z.string(),
  name: z.string().max(120),
  folder: z.string().max(80).optional(), // the project (folder) this idea sits in, like ChatGPT projects
  pinned: z.boolean().optional(), // stays at the top of the list
  updatedAt: z.number(),
  deletedAt: z.number().optional(), // in the recycle bin since then
  versions: z.array(Version),
  current: z.string().nullable(),
  scene: Scene,
  messages: z.array(Message),
  pitch: Pitch.optional(), // last drafted/edited pitch, reused by the proposal deck
});
export type Project = z.infer<typeof Project>;

// Stream events from /api/render
export type RenderEvent =
  | { type: 'partial'; b64: string }
  | { type: 'image'; b64: string }
  | { type: 'error'; message: string };

// ---------- A hand sketch, a photo or a description -> an editable 3D model in the Workshop ----------
// World axes: x to the right, y up, z towards the viewer; cm; the floor is y = 0. The app builds every item from the
// same shapes he can draw himself, so he can pull, cut and recolour whatever comes back.
const MColour = z.enum(['steel', 'grey', 'concrete', 'white', 'blue', 'green', 'yellow', 'orange', 'red', 'brick', 'wood', 'black']);
// Wide on purpose: one number or name out of range throws away the whole answer. The app skips a piece that makes no sense.
const Far = z.number().min(-20000).max(20000);
const At = z.array(Far).length(3);
const Cm = z.number().min(0).max(20000);
export const Model3D = z.object({
  can_make: z.boolean().describe('false when there is nothing here that can be built'),
  reply: z.string().describe('one short sentence to him: what you built, and what you had to guess'),
  en: z.string().max(200), ar: z.string().max(200),
  sizes: z.enum(['his', 'guess']).describe("'his' only when he wrote sizes and they were followed"),
  blocks: z.array(z.object({
    en: z.string().max(200), ar: z.string().max(200),
    base: z.enum(['box', 'round', 'outline']),
    outline: z.array(z.array(Far).length(2)).max(80).describe("base 'outline' only, else []: corners in order round the edge, cm, as [across, other] from the block's centre"),
    at: At.describe('centre in x and z; y is the height of its lowest point'),
    w: Cm.describe('overall size along x'), h: Cm.describe('overall height'), d: Cm.describe('overall size along z'),
    lying: z.enum(['no', 'x', 'z']).describe("'no': stands up, its outline is seen from above. 'x' or 'z': lies along that axis, its outline is seen from the end"),
    top: z.enum(['straight', 'narrower', 'point']),
    colour: MColour,
    holes: z.array(z.object({ round: z.boolean(), at: z.array(Far).length(2), w: Cm, h: Cm })).max(60).describe('cut right through, same axes as the outline'),
  })).max(300),
  walls: z.array(z.object({
    from: z.array(Far).length(2), to: z.array(Far).length(2), high: Cm, thick: Cm, colour: MColour,
    openings: z.array(z.object({ kind: z.enum(['door', 'window', 'hole']), along: Cm, sill: Cm, w: Cm, h: Cm })).max(30),
  })).max(100),
  roof: z.enum(['none', 'gable']),
  pipes: z.array(z.object({ dn: z.enum(['DN25', 'DN50', 'DN80', 'DN100', 'DN150', 'DN200']), points: z.array(At).min(2).max(40) })).max(100),
  parts: z.array(z.object({ id: z.enum(SKETCH_PARTS), at: At, turns: z.number().int().describe('quarter turns, 0 to 3') })).max(200),
});
export type Model3D = z.infer<typeof Model3D>;
/** A change to what is already there: only the new or different pieces, and what goes. */
export const Edit3D = z.object({
  // First, so what goes is gone before its replacement arrives on his table.
  drop: z.array(z.string()).describe('labels of the existing pieces to take away or that a new piece replaces, exactly as listed; [] when he only adds'),
  ...Model3D.shape,
});
export type Edit3D = z.infer<typeof Edit3D>;
/** A big request cut into machines that are built at the same time. */
export const Layout = z.object({
  reply: z.string().describe('one short sentence to him: what you are about to build or change'),
  en: z.string(), ar: z.string(),
  drop: z.array(z.string()).describe('only when there are machines: labels of existing pieces he wants gone, exactly as listed; else []'),
  machines: z.array(z.object({
    en: z.string(), ar: z.string(),
    does: z.string().describe('one sentence: what it does here, and its main parts'),
    at: At.describe('centre in x and z; y is where its base stands'), w: Cm, h: Cm, d: Cm,
  })).describe('[] when he asks for one thing or changes what is there; else one per machine, at most 8, in the order of the process'),
  joins: z.array(z.object({ what: z.string(), from: z.string(), to: z.string(), at: At })).describe('where one machine hands over to the next: the exact point both build to'),
});
export type Layout = z.infer<typeof Layout>;
/** A piece standing on his table, as a box. */
export const OnTable = z.object({ uid: z.string().max(40), name: z.string().max(200), colour: z.string().max(40).optional(), lo: At, hi: At });
export type OnTable = z.infer<typeof OnTable>;
export const SketchRequest = z.object({
  image: DataUrl.nullable(), hint: z.string().max(6000).default(''), lang: Lang, // he dictates: a minute of speech is about 1,000 letters
  // Second pass: what the first one gave and a picture of it, to be compared with the sketch.
  // Without a render: the draft is the build his words change. table: whatever else stands there.
  draft: Model3D.optional(), render: DataUrl.optional(), table: z.array(OnTable).max(600).optional(),
}).refine((r) => r.image || r.hint.trim(), 'a picture or a description');
export type SketchRequest = z.infer<typeof SketchRequest>;
