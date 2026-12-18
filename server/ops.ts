// Operations: failures we hear about before he does, and a small log of how the app is used (no photo content).
import * as store from './store.ts';

type Failure = { at: number; where: string; msg: string };
const fails: Failure[] = []; // ponytail: in memory, lost on restart; the GitHub check reads it every 30 min

export function fail(where: string, e: unknown) {
  const msg = (e instanceof Error ? e.message : String(e)).slice(0, 300);
  console.error(`${where}: ${msg}`);
  fails.push({ at: Date.now(), where, msg });
  if (fails.length > 100) fails.shift();
}

/** Public: counts only, never messages (they can quote his words). The scheduled check opens an issue on it. */
export function health() {
  const last = fails.at(-1);
  return {
    ok: true,
    failures24h: fails.filter((f) => Date.now() - f.at < 864e5).length,
    lastFailureAt: last?.at ?? null,
    lastFailureWhere: last?.where ?? null,
    backup: store.backedUp ? store.backupOk : null,
    uptimeMin: Math.round(process.uptime() / 60),
  };
}
export const failures = () => fails.slice().reverse();

/** Times a paid call and logs kind, duration and success: what we decide the next phases from. */
export async function timed<T>(kind: string, fn: () => Promise<T>): Promise<T> {
  const t = Date.now();
  try {
    const r = await fn();
    store.logEvent({ at: t, kind, ms: Date.now() - t, ok: true });
    return r;
  } catch (e) {
    store.logEvent({ at: t, kind, ms: Date.now() - t, ok: false });
    throw e;
  }
}
