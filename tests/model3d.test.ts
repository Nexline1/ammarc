import { expect, it } from 'vitest';
import { mockSketch } from '../server/mock.ts';
import { applyEdit, CATALOGUE, labelled, tableText } from '../server/model3d.ts';
import { SKETCH_PARTS } from '../shared/types.ts';

it('an edit drops, replaces and adds; table pieces to remove are passed on', () => {
  const old = mockSketch({ image: null, hint: 'x', lang: 'en' });
  expect(labelled(old)).toContain('blocks 1: {"en":"Water tank"');
  const red = { ...old.blocks[1], colour: 'red' as const };
  const now = applyEdit(old, { ...old, walls: [], pipes: [], parts: [], blocks: [red], roof: 'none', drop: ['blocks 1', 'parts 0', 'p12'] });
  expect(now.blocks).toEqual([old.blocks[0], red]);
  expect(now.walls).toEqual(old.walls);
  expect(now.parts).toEqual([]);
  expect(now.roof).toBe('none');
  expect(now.drop).toEqual(['p12']);
});

it('Claude has the real size of every part it may use', () => {
  for (const id of SKETCH_PARTS) expect(CATALOGUE, id).toContain(`${id} (`);
  expect(tableText([{ uid: 'p1', name: 'Tank', colour: 'blue', lo: [0, 0, 0], hi: [100, 129.04, 80] }])).toBe('p1: Tank, blue | x 0 to 100, y 0 to 129, z 0 to 80');
});
