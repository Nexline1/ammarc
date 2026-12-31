// OpenAI = the renderer. Streams partial previews, then the final image.
import OpenAI, { toFile } from 'openai';
import { compilePartPrompt } from './compile.ts';
import type { DrawPlan, Plan, RenderEvent } from '../shared/types.ts';

const EDIT_MODEL = process.env.IMAGE_MODEL_EDIT || 'gpt-image-2.6-sunburst';
const FAST_MODEL = process.env.IMAGE_MODEL_FAST || 'gpt-image-2.6-flare';
const QUALITY = (process.env.IMAGE_QUALITY || 'max') as 'low' | 'medium' | 'high' | 'xhigh' | 'max'; // max: best picture, slowest and dearest; lower it with IMAGE_QUALITY
const TRANSCRIBE_MODEL = process.env.TRANSCRIBE_MODEL || 'gpt-transcribe';

let client: OpenAI | null = null;
const api = () => (client ??= new OpenAI());

/** Key check: does the key work and can it use each model? Free: it only looks the models up. */
export const checkModels = () =>
  Promise.all(
    [EDIT_MODEL, FAST_MODEL, TRANSCRIBE_MODEL].map((m) =>
      api().models.retrieve(m).then(() => [`OpenAI · ${m}`, null] as const, (e: Error) => [`OpenAI · ${m}`, e.message] as const),
    ),
  );

const fromDataUrl = (d: string) => Buffer.from(d.slice(d.indexOf(',') + 1), 'base64');

/** The newest model first. If this account can't use it (not enabled, or it refuses a setting), the one before it draws instead. */
async function newest<T>(model: string, call: (model: string) => Promise<T>): Promise<T> {
  try {
    return await call(model);
  } catch (e) {
    const err = e as { status?: number; code?: string | null };
    if (!model.includes('2.6') || ![400, 403, 404].includes(err.status ?? 0) || err.code === 'moderation_blocked') throw e;
    console.error(`${model} refused (${(e as Error).message}); using 2.5`);
    return call(model.replace('2.6', '2.5'));
  }
}
/** 2.6 only: how far it may rework the picture. Low for a local edit, so the surroundings stay put. (Not in this SDK's types yet.) */
const effortFor = (model: string, plan: DrawPlan): object => (model.includes('2.6') ? { complexity: plan.region === 'whole' ? 'high' : 'low' } : {});

export async function* render(plan: DrawPlan, prompt: string, image: string, mask: string | null, refs: string[], size: string): AsyncGenerator<RenderEvent> {
  const files = [await toFile(fromDataUrl(image), 'scene.png', { type: 'image/png' })];
  for (const [i, r] of refs.entries()) files.push(await toFile(fromDataUrl(r), `ref${i}.png`, { type: 'image/png' }));
  const maskFile = mask ? { mask: await toFile(fromDataUrl(mask), 'mask.png', { type: 'image/png' }) } : {};
  // "Make it real / 3d" is what he shows his boss: always the better model.
  const stream = await newest(EDIT_MODEL, (model) => api().images.edit({
    model,
    image: files,
    ...maskFile,
    ...effortFor(model, plan),
    prompt,
    size,
    quality: QUALITY,
    output_format: 'png',
    stream: true,
    partial_images: 2,
  }));
  for await (const ev of stream) {
    if (ev.type === 'image_edit.partial_image') yield { type: 'partial', b64: ev.b64_json };
    else if (ev.type === 'image_edit.completed') yield { type: 'image', b64: ev.b64_json };
  }
}

/** With [photo] ("make it an element" on a picture of the thing): that very object, not one made up from its name. */
export async function makePart(plan: Plan, photo?: string | null): Promise<Buffer> {
  const how = { prompt: compilePartPrompt(plan, !!photo), background: 'transparent', output_format: 'png', size: '1024x1024', quality: QUALITY } as const;
  const res = photo
    ? await newest(EDIT_MODEL, async (model) => api().images.edit({ ...how, model, image: await toFile(fromDataUrl(photo), 'photo.png', { type: 'image/png' }) }))
    : await newest(FAST_MODEL, (model) => api().images.generate({ ...how, model }));
  const b64 = res.data?.[0]?.b64_json;
  if (!b64) throw new Error('No image returned.');
  return Buffer.from(b64, 'base64');
}

/** The photo arrives with a red dot on one piece of equipment; return just that piece on transparency. */
export async function cutout(image: string, size: string): Promise<string> {
  const file = await toFile(fromDataUrl(image), 'photo.png', { type: 'image/png' });
  const res = await newest(FAST_MODEL, (model) => api().images.edit({
    model,
    image: file,
    prompt: 'Isolate only the single piece of equipment under the red dot, exactly as it appears in the photo (same angle, shape, colours and details). Remove everything else, including the red dot, and place it on a fully transparent background. No shadow, no floor, no text.',
    size,
    quality: QUALITY,
    background: 'transparent',
    output_format: 'png',
  }));
  const b64 = 'data' in res ? res.data?.[0]?.b64_json : undefined;
  if (!b64) throw new Error('No image returned.');
  return b64;
}

export async function transcribe(audio: Buffer, mime: string): Promise<string> {
  const ext = mime.includes('wav') ? 'wav' : mime.includes('mp4') || mime.includes('m4a') ? 'mp4' : mime.includes('ogg') ? 'ogg' : 'webm';
  // A hint of his words helps the model spell plant terms in either language.
  const prompt = 'Bahraini Arabic or English, often mixed. Plant engineering: pipe, flange, elbow, valve, duct, bolt, bracket, stopper, بايب، كوع، فلنجة، برغي، صامولة.';
  let last: unknown;
  // The configured model first; if it is refused (renamed, not on this account), fall back rather than fail silently.
  for (const model of [...new Set([TRANSCRIBE_MODEL, 'gpt-4o-transcribe', 'whisper-1'])]) {
    try {
      const res = await api().audio.transcriptions.create({ file: await toFile(audio, `speech.${ext}`, { type: mime }), model, prompt });
      return res.text.trim();
    } catch (e) {
      last = e;
      console.error(`transcribe with ${model} failed:`, (e as Error).message);
    }
  }
  throw last;
}
