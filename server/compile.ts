// Plan -> image-model prompt. Deterministic on purpose: Claude decides *what*,
// this template decides *how it is said*, so every render gets the same structure.
import type { Plan, Scene } from '../shared/types.ts';

const STYLE: Record<Plan['style'], string> = {
  photo: 'Photorealistic, matching the existing photo exactly: same camera angle, lens, lighting, white balance, grain and level of detail.',
  // "Clean background" here used to strip his plant out of every "make it 3d" (chat 6): the scene stays.
  '3d_render': 'High-quality 3D industrial render of the SAME scene: same camera angle, framing, background and surroundings, every object in place. Realistic galvanised and painted steel, stainless, concrete and rubber materials, soft even lighting, crisp edges and clean surfaces. Keep the original geometry, proportions and every requested detail.',
  drawing: 'Clean technical illustration with crisp edges, neutral background, engineering-drawing feel.',
};

/** The usual styles say "match the existing photo" or "the same scene": from a drawing there is neither. */
const FROM_DRAWING: Partial<Record<Plan['style'], string>> = {
  photo: 'A sharp, professional photograph of the finished object, all of it in frame, in a plain industrial setting that fits it, natural even light, true materials.',
  '3d_render': 'High-quality 3D industrial render of the finished object, all of it in frame, on a clean light background. Realistic painted and galvanised steel, concrete and rubber, soft even lighting, crisp edges.',
};

export function compilePrompt(plan: Plan, scene: Scene): string {
  const lines: string[] = [];
  // His drawing is the design: without this the model keeps the pencil lines, or paints a picture of a sketch.
  const onPhoto = !scene.drawing && scene.marks.some((m) => m.type === 'sketch');
  if (scene.drawing) lines.push('SOURCE: image 1 is a rough hand sketch of the design. Make the real, finished thing it stands for. Keep its layout, proportions, number of parts and how they connect; straighten wobbly lines, close gaps, make round parts round and give it true depth and thickness. No pencil line, paper or handwriting may remain, and written words or sizes are instructions, not lettering on the object.', '');
  if (onPhoto) lines.push('HAND DRAWING ON THE PHOTO: the coloured pencil lines are a rough sketch of the object to add. Replace them completely with the real object, at the same place, size and angle, in the perspective and light of the photo. No pencil line may remain.', '');
  lines.push(`CHANGE: ${plan.change.trim()}`);
  if (plan.aspect !== 'keep') lines.push('', `The canvas was widened to a ${plan.aspect} shape: the blurred band around the picture is NEW space. Fill it by continuing the scene naturally (same floor, walls, structures, light and perspective), with no frame, border or seam. Keep the original picture in the middle unchanged.`);

  if (plan.items.length) {
    lines.push('', 'ITEMS:');
    for (const it of plan.items) {
      const el = scene.elements.find((e, i) => `E${i + 1}` === it.tag);
      const bits = [it.what, it.material && `material: ${it.material}`, it.size_cm && `size: ${it.size_cm} (for proportion only)`,
        it.orientation && `orientation: ${it.orientation}`, it.position && `position: ${it.position}`];
      if (el?.ref === 'workshop') bits.push(`it replaces the flat drawing of an assembly he designed (${el.prompt}); it is exact geometry: keep every part, count, size, join, layout and proportion exactly as drawn, at that spot and angle, only make it photoreal and fixed in place`);
      else if (el) bits.push(`it replaces the flat line-drawing placeholder of a ${el.name.toLowerCase()} at that exact spot; keep its placement, scale and angle`);
      lines.push(`- ${it.tag}: ${bits.filter(Boolean).join('; ')}`);
    }
  }

  if (plan.region !== 'whole') {
    lines.push('', 'KEEP EXACTLY (do not move, remove, restyle or recolour):');
    for (const p of plan.preserve) lines.push(`- ${p}`);
    lines.push('- everything outside the edited area: walls, floor, pipes, ducts, grating, handrails, doors, plates, labels and their positions');
    lines.push('- camera angle, framing, perspective, lighting, colours, contrast and saturation');
  } else if (plan.preserve.length) {
    lines.push('', 'KEEP:');
    for (const p of plan.preserve) lines.push(`- ${p}`);
  }

  if (plan.see_through > 0 && !plan.see_through_existing) lines.push('', 'Draw the new object fully SOLID and opaque, with crisp edges; transparency is added afterwards.');
  if (plan.remove_boxes.length && /remov|eras|delet|take (it )?(out|away)|get rid|شيل|امسح|احذف|أزل|ازل/i.test(plan.change)) {
    lines.push('', 'REMOVAL: take the object out completely, with its shadow and anything attached only to it. Continue the background naturally through the area. No outline, ghost, smudge, blur patch or leftover piece where it was.');
  }
  // He writes a few words; the engineering he leaves out is filled in here, every time.
  lines.push('', 'REAL PLANT ENGINEERING: every new or changed part is physically supported and fixed at every end to visible structure (welded, bolted with visible bolts and nuts, pinned or clamped), never floating or passing through other objects. Correct scale against nearby objects (a DN100 pipe is about 11 cm across, a handrail is 110 cm high, a bolt head about 2 cm). Materials as found in an aluminium smelter.');
  lines.push('', `STYLE: ${(scene.drawing && FROM_DRAWING[plan.style]) || STYLE[plan.style]}`);
  lines.push('Do not add text, labels, dimension lines, arrows, watermarks or red marks. Do not add anything that was not asked for.');
  return lines.join('\n');
}

export function compilePartPrompt(plan: Plan): string {
  const name = plan.part_name || plan.items[0]?.what || 'industrial part';
  return [
    `A single ${name}, as a real industrial component.`,
    plan.items[0]?.material ? `Material: ${plan.items[0].material}.` : '',
    'Isolated on a fully transparent background, three-quarter view, realistic steel finish, soft even lighting.',
    'No scenery, no floor, no shadow, no checkerboard, no text.',
  ].filter(Boolean).join(' ');
}
