# Ammarc: plan for a professional platform engineers use every working day

Written 2026-12-18. Each phase ships on its own and is checked on a real phone with real use before it goes
live (standing rule: never send or deploy what hasn't worked end to end).

## 1. Who it is for, and the jobs it does
Plant, maintenance and site engineers (smelters, refineries, utilities, factories) and the contractors who
build what they design. In a normal day they need to:

| Daily job | Today they use | What Ammarc must give |
|---|---|---|
| Explain a modification to a manager or contractor | Hand sketch, phone photo with arrows | A realistic picture **in the real site photo** in minutes |
| Propose a change (MOC: management of change) | Word + PowerPoint + CAD by someone else | A proposal pack: before/after, parts list, sizes, notes, one PDF |
| Order or quote the parts | Count from a drawing by hand | An automatic parts list with standard sizes |
| Plan a maintenance job or guard/fixture | Experience, whiteboard | A buildable 3D layout that checks what fits |
| Keep the history of a site | Folders of photos, lost emails | Projects per site/area with versions and who changed what |

Success test for every feature: **does it save an engineer time on one of these jobs this week?**

## 2. What the market has (research 2026-12-18) and our edge
| Product | Strength | Gap = our chance |
|---|---|---|
| Easy Isometric | ASME sizes, labels, parts list | Can't move fittings; drawing only |
| Bedford's Toolkit | Runs from directions, offsets | Calculator, no space to build |
| iDrawnics / Plant 3D Pipe Assistant | Drag-and-snap fittings | Desktop, costly, weeks to learn |
| SketchUp AI Render, Redraw | Model to realistic picture | Buildings, not plants; desktop |

**Edge:** the only tool that goes *idea → touch-built layout with real sizes → realistic picture in your own
site photo → proposal pack*, on a phone, in Arabic and English.

## 3. Platform principles (apply to every phase)
- **Trust**: numbers come from standards, every AI picture is marked "Concept", nothing invents dimensions.
- **Speed**: open to building in under 3 s; a render in under 60 s with live progress; 60 fps on a mid phone.
- **Never lose work**: autosave, versions, backup, works without signal on site and syncs later.
- **Confidential**: plant photos are company property: private by default, per-account storage, delete
  means deleted (including backups), no training on their data.
- **Two languages, equal**: Arabic and English everywhere, including exports.
- **Measured**: we log time-to-first-picture, renders kept vs redone, and where people give up.

---

## Phase 0 — Reliable foundation  · ~2 days
1. Live health check and error alerts (to Ali) when renders or speech fail.
2. Render jobs survive restarts; deploys only at quiet hours.
3. Usage log: what was built, rendered, kept, redone (no photo content), for decisions later.
Done when: a week passes with every failure visible to us before the user reports it.

## Phase 1 — Feel: a workspace you want to stay in  · ~3 days
Easy grab with a floating handle bar; one finger pans, two zoom/turn; momentum and soft stops; zoom around
the fingers, double-tap to a part, "fit all"; snap glow + haptic tick; red join with a one-line reason;
undo/redo for everything; 60 fps with 40 parts.
Done when: Ali builds the pump set on his iPhone with no mis-grab or unwanted spin.

## Phase 2 — Numbers engineers trust  · ~4 days
Real DN/inch sizes and standard fitting dimensions (ASME B16.9 / B16.5, EN equivalents); pipe lengths by
drag or typing; live distances and run lengths; size-mismatch warnings offering the reducer; materials and
schedule (carbon steel, stainless, Sch 40/80) on each part.
Done when: Ammar confirms the pump set's dimensions and sizes are right.

## Phase 2.5 — Phone-first redesign (after his iPhone video, 2026-12-18)  · ~4 days
Council verdict: `docs/council-report-2026-12-18-workshop.html`. "Wow" here means smooth and never losing the part, not new features.

What his video showed: 7 layers fighting over a phone screen (header, guide card, floating bar, toolbar, zoom pill, tray/inspector), the canvas often ~200 px; zoom lag; zooming "out into space"; new parts landing under the guide card; dark parts on a near-black floor; landscape that only squeezes the portrait layout.

Causes found in the code:
- Lag: each part's drawing was cached per exact zoom value, so every pinch frame missed the cache and redrew every part.
- Lost in space: zoom 0.25–6 with no pan limit and no re-framing; new parts placed at the screen centre, under the guide card.
- Clutter: the inspector repeats the floating bar (Rotate/Copy/Delete) and has 5 tabs; the tray is always open.

Work, in this order:
1. **Zoom that never stutters** — cache each part per zoom step (x1.25) and stretch in between. ✅ done
2. **Hideable tray** — a sheet with a handle and an arrow: hidden (a "Parts" button), peek (one row of tiles), full. Remembers its state; hides by itself while he drags a part.
3. **Never lost** — pan clamped so part of the build stays on screen; double-tap = fit; fit after adding a part; new parts placed in the visible free area (below the guide, above the tray).
4. **One bar, not four** — the selected part shows only the floating bar (+ a "Details" button). Inspector loses its duplicate buttons and keeps Overview + Specs; Ports moves into Specs; Parts/Builds tabs go (the tray does that). Toolbar keeps Undo, Redo, Fit, Measure, and "More" (clear, turn, top view, explode).
5. **Guide in one line** — "Step 2/4 · Join the strainer [Next]", tap to open the full card.
6. **Header** — X, short title "Workshop", one orange button. No "MARK · BUILD" line on a phone.
7. **Landscape and desktop** — one breakpoint (width > height or width ≥ 720): canvas fills, the tray becomes a left rail, the inspector a right rail. Safe areas respected (notch side in landscape).
8. **Dark mode contrast** — lighter part faces and a lighter floor grid at night.
9. **Polish** — snap pulse + haptic on join, eased fit, 44 pt minimum targets.

Done when (measured on the iPhone, portrait and landscape, Arabic and English):
- The canvas takes ≥ 60% of the screen height with nothing selected, ≥ 50% with a part selected.
- Pinch zoom stays smooth with 15 parts on the table (no visible stutter in a screen recording).
- After any zoom or pan, one double-tap brings the whole build back.
- A new part always appears in view, not under the guide or tray.
- Ammar builds the pump set without asking where something went.

## Phase 3 — Parts list and proposal pack (the daily-work deliverable)  · ~4 days
1. **Parts list** (BOM): counts, sizes, material, lengths; copy, share, CSV.
2. **Proposal pack PDF**: cover (title, site, author, date, revision), before photo, concept picture, 3D
   view, parts list, notes, "Concept, not for construction" mark. Arabic or English.
3. **Share** by link (view-only) or WhatsApp/email.
Done when: Ammar sends one real proposal from it to his manager or a contractor.

## Phase 4 — Your site, made real  · ~5 days
1. Place the build in a site photo: move/scale/turn to match the floor, using a known size in the photo
   (a door, a grating panel) as the scale reference.
2. "Make it real" renders it into that photo; before/after slider.
3. Round trip: open any picture's build back in the Workshop, change it, re-render.
4. Describe it instead: "add a DN150 gate valve after the pump" builds it in the Workshop (AI fills the
   layout, he adjusts by touch).
Done when: pit photo to realistic concept in under 5 taps after building.

## Phase 5 — Looks: realistic enough to present  · ~4 days
Sun light and soft shadows, contact shading where parts meet, real materials with texture and edge light,
floors (plant concrete, grating, gravel, pot-room floor) and backdrops, optional size tags like an isometric.
Done when: a Workshop screenshot reads as a product render.

## Phase 6 — Projects, sites and history  · ~4 days
Projects organised by site → area → job; each with chats, builds, pictures, packs; versions with
"revision B", who changed what and when; search across everything; works offline on site and syncs.
Done when: Ammar finds last month's job in under 10 s.

## Phase 7 — Guidance and a growing library  · ~3 days
4-step first-time tour; next-step hints in builds; templates from real jobs (pump set, guard, platform,
trench cover, duct run…); parts added from what users search for and don't find (supports and hangers,
instruments, cable tray, ladders with cages, conveyors, tanks with nozzles, handrail kits).

## Phase 8 — Teams and many users (gate: 3 engineers besides Ammar using it weekly)
Accounts and company workspaces; roles (engineer, reviewer, viewer); comments and approval on a proposal;
per-company storage and deletion; pricing per picture or per seat (every render has a real cost);
admin usage view. Not started before the gate is met.

---

## Order, time and cost
| Phase | Days | Deliverable for the day-to-day |
|---|---|---|
| 0 Foundation | ~2 | Nothing breaks silently |
| 1 Feel | ~3 | Pleasant to build |
| 2 Numbers | ~4 | Sizes he can trust |
| 3 Parts list + pack | ~4 | A document he sends at work |
| 4 Your site, made real | ~5 | The picture nobody else can make |
| 5 Looks | ~4 | Presentable screenshots |
| 6 Projects + history | ~4 | His work organised, offline-safe |
| 7 Guidance + library | ~3 | New users get value fast |
| 8 Teams | weeks | Only after the gate |

Phases 0–7: about 29 working days. Running cost: building is free; each render costs image credits;
Phase 8 adds hosting and storage per company.

## How we know it worked
- Ammar uses it on at least 3 working days a week, unprompted.
- Time from idea to a picture he keeps: under 10 minutes.
- Renders redone because they were wrong: under 1 in 4.
- One proposal pack used in a real work decision.
- Then the gate for Phase 8: 3 more engineers, weekly.

---

# Part B — Bring it to life (from Ali's notes, 2026-12-21)

**The goal in one line:** from "putting parts together like Lego" to *draw it, build it, see it run, show it*.

**Rules for this part**
- One step at a time, in this order. A step starts only when the one before it is tested, merged and checked live.
- Every step has a "done when" that can be checked. Nothing is called done from demo mode alone.
- Everything he makes stays editable. AI builds with the same parts and shapes he uses, never a frozen picture.
- Whatever is simplified says so on screen (an illustration is not a calculation).

| # | Step | What he gets | Needs | Done when |
|---|---|---|---|---|
| B1 | **The view never jumps away** (built, waiting for the iPhone check) | Turning, zooming or switching to top view keeps the build where it was on screen | — | A test turns, tilts and zooms a build placed off-centre: it never leaves the screen, and "Show all" is never needed |
| B2 | **Turn freely, even underneath** (built, waiting for the iPhone check) | Mouse: right-drag turns. Phone: twist with two fingers to turn, slide two fingers up or down to tilt. A small cube shows where he is; tap it for a standard view. From below, the floor turns see-through | B1 | He looks at a pump's base from below with only the mouse, and with only his fingers |
| B3 | **Live for real** | Real AI answers on the live app, no sleeping, smooth on his phone | Anthropic credit (Ali) | One real picture, one real edit and one voice message work live; zoom with 15 parts recorded on the iPhone without stutter |
| B4 | **Connections that help** (built, waiting for the iPhone check) | Drag from one open joint to another and Ammarc runs the pipe between them, elbows included. Moving a pump takes its pipes along | B1 | Pump to tank connected with one drag; the parts list is right |
| B5 | **See it run** (built, waiting for the iPhone check) | "Run" on a finished build: the motor turns, water moves through the pipes, the tank fills. He can close a valve and see what stops. Dead ends, a closed suction or a missing part are pointed out | B4 | The cooling-water pump set runs, stops when the valve is closed, and says why |
| B6 | **Draw it himself** (built, waiting for the iPhone check) | A pencil in the Workshop: draw a shape on the floor or on a face and pull it up into 3D; draw a line and it becomes a pipe or a beam; cut holes; type exact sizes | B2 | He draws a pump base with an opening and four bolt holes, to size |
| B7 | **Sketch or photo to 3D** (built; reading real sketches is untested until the Anthropic account has credit) | Photograph a hand sketch, or describe it; Claude rebuilds it from the same shapes and parts, ready to edit. From a bracket to a small house | B3, B6 | 8 of 10 test sketches (his own, plus a house) come out right enough to fix by hand in under 2 minutes |
| B8 | **Many more parts** (built: 82 more, 134 in all, with search) | About 60 more: supports and hangers, cable tray, instruments, tanks with nozzles, heat exchanger, blower, conveyor, caged ladder, walls, roof, doors. A missing part can be described and is built by B7 | B7 | Searches that find nothing drop below 1 in 10 |
| B9 | **Looks real** (built: textures, paint, used and rusty finishes, five grounds) | Surface texture (galvanised, rust, checker plate, concrete), better light, plant backgrounds, painted and worn finishes | B2 | A Workshop picture next to a plant photo looks like it belongs |
| B10 | **Show it** (built: PDF, picture, 3 films as GIF, parts list, GLB, STL) | Film of the build running or coming apart, parts list, proposal PDF, 3D file for CAD (STL, GLB) | B5 | He sends one of these to a real manager or contractor |

## How "Run" works, and its limit (B5)
Each part gets a role: source, mover (pump, fan), pipe, valve, store (tank), end. Ammarc follows the joined
ports from source to end and animates what is connected. This shows *what flows where and what stops it*. It
does not calculate pressure or flow. Real numbers (pump curve against pipe losses) are a later step and need
Ammar to check the results against a known system.

## How sketch to 3D works (B7)
Claude sees the sketch and answers with a list of shapes and parts with sizes and positions, not a picture.
Ammarc checks the list (sizes sensible, nothing floating), draws it, shows Claude its own result next to the
sketch once, and lets it correct itself. Then it is an ordinary build. Sizes he didn't write are marked "guessed".

## Use cases this opens (each becomes a ready-made start in the Workshop)
Pump set · trench cover · machine guard · pipe support · access platform · fume duct run · lifting job ·
bund wall and tank · cable route · control room or small house from a hand sketch · before/after of a safety fix.

## Not in this part
Certified calculations, stress analysis, and accounts for many companies (Phase 8, still behind its gate).

---

# Part C: simpler, smoother, safer (22 Dec 2026)

The rule for every screen: one obvious next step, few words, nothing shown twice. The brand (paper, graphite, copper) stays.

**How the loops work.** Each loop is: look, fix, check against its pass marks on a phone-size and a wide screen, look again. It ends only when a fresh look finds nothing important. A failed mark goes back to "fix".

## What the audit found

| # | Where | Problem | Kind |
|---|---|---|---|
| 1 | Workshop | Colour is at the bottom of the second tab; a tapped part opens on a paragraph | design |
| 2 | Workshop | Ground is hidden in the "…" menu | design |
| 3 | Workshop | Five tabs in small capitals, a view caption and a rule card nobody needs | wording |
| 4 | Home | Workshop is there twice; drawing is hidden off the right edge | design |
| 5 | Home | "Start from a sketch" made a blank board but never opened it | bug |
| 6 | Drawing | No pencil at all: only red marks. 8 small tools in one row, and Close and Done do the same thing | design |
| 7 | Drawing | Strokes start late, have corners, and the whole picture is redrawn on every move | speed |
| 8 | Drawing | A second finger touching the glass throws the stroke away | bug |
| 9 | AI | Every line he draws is read as "here", never as a drawing of a thing; the image model never sees it | understanding |
| 10 | App | Any error at start shows a password page | bug |
| 11 | App | A wallpaper-shaped picture finished after a restart comes out squashed | bug |
| 12 | Server | Two quick saves can reach the backup in the wrong order, so a restart brings back the older one | data loss |
| 13 | Server | One failed download at start silently resets his rules and learned words, then saves over the good copy | data loss |
| 14 | Server | A device with a wrong clock blocks everyone's later saves | data loss |
| 15 | Server | 8 wrong passwords from anyone, anywhere, lock Ammar out for 15 minutes | security |
| 16 | Server | Junk requests from strangers count as failures and send alert emails; errors show file paths | security |
| 17 | Server | Voice has no daily limit; known holes in two packages; the app can be framed by another site | security |

## Loop 1: Workshop
Pass marks: colour and ground each reachable in one tap from where he is; no text above two lines in a panel; every tap target 40 px or more; works at 390, 844x390 and 1280.

## Loop 2: Drawing
Pass marks: a line starts on touch and shows no corners; a resting second finger never loses a stroke; at most 5 tools; a rough drawing goes to the AI as a drawing, and the image model receives it; the AI says what it thinks it is, and asks only when two readings differ.

## Loop 3: Bugs and holes
Pass marks: a test for each of 5, 8 and 10 to 16 that fails on the old code; then a fresh review of the changes, repeated until it finds nothing important.

## Not in this round
Real AI test on real sketches (needs Anthropic credit), an Android build, accounts for more people.
