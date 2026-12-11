# Council transcript: how to build the Workshop's 3D-look renderer

Date: 2026-12-10 · Step 3 of `docs/build-guide-3d-workshop.md`

## The question (as framed for the advisors)

How should the Workshop draw its 14 parts so they look solid on Ammar's phone, using Flutter Canvas only (no packages, no 3D engine)? The parts are pipe, elbow, flange set, gate valve, duct, duct elbow, inspection door, grating, handrail section, post, ladder, chain hoist, beam and trolley, and tank. Each has typed 3D ports and turns in 90° steps.

Later steps build on the renderer: snapping, turning, the exploded view and PNG export onto a photo. Ammar has already rejected earlier designs as "messy".

There were three options:
- **(a)** a tiny real 3D pipeline: faces, rotate, project, painter's sort, normal shading
- **(b)** hand-drawn 2D isometric routines per primitive per view
- **(c)** 3D data, but each primitive drawn whole and sorted by its depth

## Advisor responses (summaries of the full replies)

**Contrarian:** (c) is the trap. One sort key per primitive is wrong for a pipe through a flange, rails through posts, ladder rungs and a trolley on a beam, and the order flips (pops) when turning. (b) is dead: 56 routines that can't be combined. Choose (a), but with four fixes on day one:
1. Subdivide long faces so the sort holds.
2. Keep the face count down and cache per angle.
3. Outline only silhouette and crease edges, never every facet (or cylinders look like wireframes).
4. Use integer 90° rotations so ports meet exactly.

Also test all 14 parts in all 5 views.

**First Principles:** The question is the single source of truth for a part's shape. Every later step (ports, rotation, offsets, silhouette) needs correct 3D. That rules out (b), and (c) breaks where assemblies touch. Choose (a), kept small: about 150 lines, sorted per part and then per face, with long faces split.

**Expansionist:** (a). One geometry feeds turning, the top view, explode, snapping and PNG export, plus bounding boxes, a bill of materials and clearance checks later. Each new part becomes a few lines of code.

**Outsider:** (a), made dumber than you think. Write down two things: painter's sort breaks on long thin parts (slice them every 30–50 cm), and "three-tone" means n·L bucketed into fixed tones, with 3–5 bands on cylinders. Add a debug overlay of port rings drawn from the same data.

**Executor:** (a), with a Monday plan:
1. A `Face` type.
2. Primitives that return faces.
3. Rotate about y, then the iso matrix.
4. Cull, sort by centroid, fill, stroke.
5. A blurred-footprint shadow.
6. Ports as data.
7. PNG via PictureRecorder.

Test the ladder against the tank first.

## Peer review (anonymised as A–E)

Anonymisation key: A = Executor, B = Contrarian, C = Expansionist, D = First Principles, E = Outsider.

- **Strongest:** all five reviewers picked **B (Contrarian)**, because it is the only answer that prices (a)'s real failure modes and gives fixes for each. A (Executor) and E (Outsider) came close: E for its port-ring overlay, A for its "ladder against tank first" test.
- **Biggest blind spot:** all five picked **C (Expansionist)**. It ignores the sort and edge problems, calls performance a small risk without evidence, and adds scope (bill of materials, weights) to a few-hours build.
- **Missed by everyone:**
  - **Painter's sort has no guaranteed fix** for parts that pass through each other. The council needs a fallback, such as a per-part draw-order override.
  - **"Messy" was never turned into acceptance criteria.** Suggested gates: clean silhouettes, no flicker or pop when turning, and a stable draw order.
  - **Prove it on one or two parts before building all 14.** Nobody proposed a build order with a time box.
  - **Flutter web on iPhone was not considered:** memory for cached pictures, and whether the blurred shadow and edges composite cleanly onto a photo in the PNG export.
  - **Later steps were not considered:** hit-testing for drag, and the explode view invalidating cached sort orders.

## Chairman synthesis

Written by the main session in the chairman role.

**Where the council agrees:** unanimously (a), a small real 3D pipeline. Option (b) cannot compose and multiplies the work. Option (c) breaks exactly on Ammar's equipment. The pipeline should:
- sort per part, then per face
- use integer quarter turns
- outline only creases and silhouettes
- shade in fixed bands
- keep ports in the same space as the geometry

**Where it clashes:**
- **Scope.** The Expansionist wants a platform (bill of materials, clearance checks). The Executor and the Outsider want the dumbest working version. The reviewers sided with the small version.
- **Drawing primitive.** The Contrarian wants `drawVertices` for speed, while others say `drawPath` is enough. That is to be decided by measuring, not by argument.

**Blind spots caught in review:**
- There is no sort fix for parts that interpenetrate, so a draw-order override is needed.
- "Messy" needs visible acceptance gates.
- Prove the approach on the hardest parts before building all of them.
- The PNG and shadow have to composite cleanly onto a photo.

**Recommendation:** build (a) at the smallest useful size, with these rules:
- Faces with normals; quarter turns with integer math.
- Sort per part, then per face; slice long members (pipes, ladder stringers, rails) every 30–50 cm.
- No edges on facets: only caps, creases and box edges get the darker 1 px line.
- 5 brightness bands from one view-space light.
- A blurred footprint shadow.
- Ports in the same space as the faces, with a port-ring overlay in the gallery to check them.

Acceptance gates for Ammar's eye:
- no cracks between facets
- no wireframe look on round parts
- no part drawn through another in any of the 5 views
- a stable look when turning

The fallback, if a part still sorts wrongly, is a per-primitive draw-order override inside that part.

**The one thing to do first:** draw the ladder and the gate valve (the thin-member and the multi-primitive worst cases) in all 5 views and look at them before trusting the rest.
