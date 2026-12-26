// Plan -> image-model prompt. Deterministic on purpose: Claude decides *what*, this decides *how it is said*.
// One TASK per job, so the image model is told once, first, what kind of work this is. The order follows OpenAI's
// guide for GPT Image: number the images and give each a role, say what changes, list what stays, end with exclusions.
import type { DrawPlan, Job, Plan, Scene } from '../shared/types.ts';

const TASK: Record<Job, string> = {
  edit: 'Make one local edit to image 1. Change only what CHANGE says; nothing else in the picture changes.',
  remove: 'Take something out of image 1. Change only what CHANGE says. Remove it completely, with its shadow and anything attached only to it, and continue what is behind it naturally: no outline, ghost, smudge, blur patch or leftover piece. Put nothing new in its place. What it was attached to keeps its exact shape, position and angle.',
  look: 'Show the finished design in image 1 in the look or view CHANGE describes. The design itself does not change: every object, its shape, position, count and joints stay the same, and nothing is added, removed, merged or simplified.',
  like_this: 'Put the object from the reference image into image 1. Copy that object faithfully: its shape, parts, joints, proportions, colour and finish. Do not simplify it or replace it with a plainer one. Match the perspective and light of image 1. Nothing else in image 1 changes.',
  place: 'Image 1 has flat placeholder drawings lying on it. Replace each one with the real object, at exactly the same place, size and angle, in the perspective and light of the picture. No flat drawing may remain, and nothing else changes.',
  workshop: 'Image 1 is a clean drawing of a machine built from real parts. Make a picture of exactly that machine, built and installed. It is exact geometry: the same parts, the same number of each, the same sizes, joints, directions and layout. Add no part and leave none out. The plain background of the drawing becomes a real place.',
  drawing: 'Image 1 is a rough hand sketch of a design. Make the real, finished thing it stands for. Keep its layout, proportions, number of parts and how they connect; straighten wobbly lines, close gaps, make round parts round, and give it true depth and thickness. No pencil line, paper or handwriting may remain, and written words or sizes are instructions, not lettering on the object.',
  sketch_on_photo: 'HAND DRAWING ON THE PHOTO: the coloured pencil lines on image 1 are a rough sketch of the object to add. Replace them completely with the real object, along the same route, at the same place, size and angle, in the perspective and light of the photo. No pencil line may remain, and nothing else changes.',
  new: 'Make a new picture of what CHANGE describes. Image 1 is only an empty board: use nothing from it.',
};

const PHOTO = 'Real, unretouched photograph.';
const STYLE: Record<Plan['style'], string> = {
  photo: `${PHOTO} Same camera angle, lens, light, white balance, grain and level of detail as image 1. True wear and texture on metal and concrete.`,
  // "Clean background" here used to strip his plant out of every "make it 3d": the scene stays.
  '3d_render': 'High-quality 3D industrial render of the SAME scene: same camera angle, framing, background and surroundings. Realistic painted and galvanised steel, stainless, concrete and rubber, soft even light, crisp edges.',
  drawing: 'Clean technical illustration, crisp edges, neutral background.',
};
/** From a drawing or an empty board there is no photo to match, and no scene to keep. */
const FRESH: Partial<Record<Plan['style'], string>> = {
  photo: `${PHOTO} Eye level, the whole object in frame and in focus, a real industrial place that fits it, natural even light, true materials with light wear.`,
  '3d_render': 'High-quality 3D industrial render, the whole object in frame, clean light background, soft even light, crisp edges. Realistic painted and galvanised steel, concrete and rubber.',
};
// A design already shown as a render has no photo to match either: it must become one.
const REAL_AGAIN = `${PHOTO} Same camera angle and framing as image 1, but real: natural light, true materials with wear, real surroundings. Nothing may look computer-made.`;

/** [refs] = how many pictures follow image 1, in the app's order: his photo or the site photo first, then the elements' own pictures. */
export function compilePrompt(plan: DrawPlan, scene: Scene, refs = 0): string {
  const lines: string[] = [];
  const list = (title: string, all: string[]) => { if (all.length) lines.push('', `${title}:`, ...all.map((l) => `- ${l}`)); };
  // Apps from before the jobs send a plan without one.
  const job: Job = scene.drawing && plan.job === 'edit' && plan.region === 'whole' ? 'drawing' : plan.job === 'edit' && scene.marks.some((m) => m.type === 'sketch') ? 'sketch_on_photo' : plan.job;
  const whole = plan.region === 'whole', fresh = job === 'drawing' || job === 'workshop' || job === 'new';
  const adds = job !== 'look' && job !== 'remove';

  const own = scene.elements.map((e, i) => ({ e, tag: `E${i + 1}` })).filter(({ e }) => e.kind === 'part').slice(0, 8);
  const before = Math.max(0, refs - own.length);
  if (refs) {
    lines.push('IMAGES:', '- Image 1: the picture to work on.');
    for (let i = 0; i < before; i++) {
      lines.push(plan.use_ref
        ? `- Image ${i + 2}: reference photo of the exact object to copy. Take only that object from it, never its background.`
        : `- Image ${i + 2}: the original photo of this place, for its real surroundings, materials and light only. It is older than the design: every object in the design comes from image 1.`);
    }
    own.slice(0, refs - before).forEach(({ e, tag }, i) => lines.push(`- Image ${before + i + 2}: ${tag} (${e.name}) up close, to copy its shape and parts.`));
    lines.push('');
  }
  lines.push(`TASK: ${TASK[job]}`, '', `CHANGE: ${plan.change.trim()}`);
  if (plan.aspect !== 'keep') lines.push('', `The canvas was widened to a ${plan.aspect} shape: the blurred band around the picture is NEW space. Fill it by continuing the scene naturally (same floor, walls, structures, light and perspective), with no frame, border or seam. Keep the original picture in the middle unchanged.`);

  list('ITEMS', plan.items.map((it) => {
    const el = scene.elements.find((_, i) => `E${i + 1}` === it.tag);
    const bits = [it.what, it.material && `material: ${it.material}`, it.size_cm && `size: ${it.size_cm} (for proportion only)`,
      it.orientation && `orientation: ${it.orientation}`, it.position && `position: ${it.position}`];
    if (el?.ref === 'workshop') bits.push(`it replaces the flat drawing of an assembly he designed (${el.prompt}); it is exact geometry: keep every part, count, size, join, layout and proportion exactly as drawn, at that spot and angle, only make it photoreal and fixed in place`);
    else if (el) bits.push(`it replaces the flat line-drawing placeholder of a ${el.name.toLowerCase()} at that exact spot; keep its placement, scale and angle`);
    return `${el ? `${it.tag}: ` : ''}${bits.filter(Boolean).join('; ')}`;
  }));
  list('ALREADY DECIDED (all of this is still true in the new picture; do not undo it)', plan.design);
  if (!whole) list('KEEP EXACTLY (do not move, remove, restyle or recolour)', [...plan.preserve,
    'everything outside the edited area: walls, floor, pipes, ducts, grating, handrails, doors, plates, labels and their positions',
    'camera angle, framing, perspective, lighting, colours, contrast and saturation']);
  else list('KEEP', plan.preserve);

  if (plan.see_through > 0 && !plan.see_through_existing) lines.push('', 'Draw the new object fully SOLID and opaque, with crisp edges; transparency is added afterwards.');
  // He writes a few words; the engineering he leaves out is filled in here. Only when something is added: on a look or a
  // removal this line put back the bolts he had taken off.
  if (adds) lines.push('', 'REAL PLANT ENGINEERING: every new part is physically supported and fixed at every end to visible structure (welded, bolted, pinned or clamped), never floating or passing through other objects, unless ALREADY DECIDED says otherwise. Correct scale against nearby objects (a DN100 pipe is about 11 cm across, a handrail is 110 cm high, a bolt head about 2 cm).');
  lines.push('', `STYLE: ${(fresh && FRESH[plan.style]) || (job === 'look' && plan.style === 'photo' ? REAL_AGAIN : STYLE[plan.style])}`);
  lines.push('Do not add text, labels, dimension lines, arrows, watermarks, logos, people or red marks. Do not add anything that was not asked for.');
  return lines.join('\n');
}

/** A library part. With his photo: that very object, cut out clean. Without: made from the words. */
export function compilePartPrompt(plan: Plan, photo = false): string {
  const name = plan.part_name || plan.items[0]?.what || 'industrial part';
  const out = 'Fully transparent background: no scenery, floor, shadow, checkerboard or text.';
  if (photo) return `Image 1 is a photo of a ${name}. Isolate that one object exactly as it is: same angle, shape, parts, proportions, colour and wear. Complete any edge that something else covers. Remove everything else. ${out}`;
  return [
    `A single ${name}, as a real industrial component.`,
    plan.change && `Details: ${plan.change.trim()}`,
    plan.items[0]?.material ? `Material: ${plan.items[0].material}.` : '',
    `Three-quarter view, whole object in frame, realistic finish, soft even light. ${out}`,
  ].filter(Boolean).join(' ');
}
