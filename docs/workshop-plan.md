# Workshop plan

The fixed plan for the **Workshop** inside the Ammarc phone app: a phone-first space where Ammar, a plant engineer at Alba, snaps real equipment together as solid-looking, colour-coded parts, then drops the assembly onto a photo of the spot.

Every later step (drawing, snapping, builds, photo placement) builds exactly these parts, ports and builds. Change this file first if anything here changes.

## Conventions

- **Units:** centimetres. Sizes are real catalogue sizes (sources noted), rounded to 1 mm.
- **Part axes:** x = along the part's length (right), y = up, z = towards the viewer (front). Each part's origin is stated in its own section.
- **Port:** a connection point with a **type**, a **size** and a **facing** (the direction it points out of the part, as a unit axis such as `+x`). Positions are part-local, in cm.
- **Rotation:** a placed part turns in 90° steps about y (4 positions). Facings turn with it.
- **DN:** nominal pipe size. Outside diameters follow ISO 4200 / EN 10220: DN50 = 6.03 cm, DN100 = 11.43 cm, DN150 = 16.83 cm.

## 1. Parts

| # | id | Name | الاسم | Real size (cm) | Material | Ports |
|---|---|---|---|---|---|---|
| 1 | `pipe-straight` | Straight pipe | أنبوب مستقيم | Length 100 / 200 / 300 (default 200); OD by DN | Galvanised steel | 2 × pipe-end |
| 2 | `pipe-elbow-90` | 90° pipe elbow | كوع أنبوب ٩٠° | Long-radius, centre to end 1.5 × DN: 7.6 / 15.2 / 22.9 | Galvanised steel | 2 × pipe-end |
| 3 | `flange-pair` | Flange set (weld-neck flange + gasket + bolts) | طقم فلنجة | PN16 to EN 1092-1. Flange OD 16.5 / 22.0 / 28.5; length 9 / 11 / 12 | Galvanised steel, rubber-black gasket | pipe-end + flange-face |
| 4 | `gate-valve` | Gate valve | محبس بوابي | Face-to-face (EN 558 series 14) 15 / 19 / 21; height to handwheel 32 / 45 / 58; handwheel Ø 16 / 25 / 32 | Painted red (fire-water line), copper handwheel | 2 × flange-face |
| 5 | `duct-straight` | Straight duct | دكت مستقيم | 60 × 60 section, 120 long | Aluminium | 2 × duct-opening + 1 × door-frame |
| 6 | `duct-elbow` | Duct elbow 90° | كوع دكت | 60 × 60 section, centre radius 60 | Aluminium | 2 × duct-opening |
| 7 | `inspection-door` | Inspection door | باب تفتيش | Frame 50 × 50 × 6, clear opening 45 × 45, viewing window 20 × 20 | Galvanised steel frame, glass window, rubber-black seal | 1 × door-frame |
| 8 | `grating-panel` | Grating panel | لوح جريتنج | 100 × 100, 3 thick (30 × 3 mm bearing bars, 30 × 100 mm mesh) | Galvanised steel | 4 × deck-edge |
| 9 | `handrail-section` | Handrail section | قطعة درابزين | 100 long; top rail at 110, knee rail at 55, toe board 10 high (EN ISO 14122-3) | Safety yellow | 2 × rail-post |
| 10 | `handrail-post` | Handrail post | عمود درابزين | 110 tall, Ø 4.8 tube, base plate 12 × 12 | Safety yellow | 1 × deck-edge (base) + 2 × rail-post |
| 11 | `ladder` | Fixed ladder | سلّم ثابت | 300 high, 45 between stringers, rungs every 28 (EN ISO 14122-4) | Safety yellow | 1 × ladder-top |
| 12 | `chain-hoist` | Chain hoist, 1 t | رافعة سلسلة ١ طن | Body 30 × 25 × 18; top hook to load hook 100 as drawn (lift 300) | Safety yellow body, galvanised chain, rubber-black hand chain | 2 × hook (top, load) |
| 13 | `beam-trolley` | Runway beam + push trolley | جسر مع عربة (ترولي) | Beam HEB 200 (20 × 20), 150 long; trolley 25 wide for 1 t | Galvanised steel beam, safety yellow trolley | 2 × beam-flange + 1 × hook (trolley eye) |
| 14 | `steel-tank` | Steel tank (stands in for a pot shell) | خزان فولاذي (بدل خلية الاختزال) | 200 long × 150 wide × 120 high, two lifting lugs, DN100 side nozzle | Galvanised steel, safety-yellow lugs | 2 × hook (lifting lugs) + 1 × flange-face DN100 |

Sizes 1–4 come in DN50, DN100 and DN150 (default DN100). Changing a part's size changes all its pipe/flange ports together.

### Ports, part by part

Position (x, y, z) in cm from the part's origin; facing is the direction the port points out.

**1. `pipe-straight`**: origin at the middle of the pipe axis. L = length.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | pipe-end | part DN | (−L/2, 0, 0) | −x |
| b | pipe-end | part DN | (+L/2, 0, 0) | +x |

**2. `pipe-elbow-90`**: origin at the corner where the two centre lines meet. A = centre to end (15.2 for DN100).
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | pipe-end | part DN | (−A, 0, 0) | −x |
| b | pipe-end | part DN | (0, +A, 0) | +y |

**3. `flange-pair`**: origin at the middle; the pipe welds into the neck on one side, the flange face bolts on the other. L = length (11 for DN100).
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| neck | pipe-end | part DN | (−L/2, 0, 0) | −x |
| face | flange-face | part DN | (+L/2, 0, 0) | +x |

**4. `gate-valve`**: origin at the centre of the bore; handwheel points up (+y). F = face-to-face (19 for DN100).
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | flange-face | part DN | (−F/2, 0, 0) | −x |
| b | flange-face | part DN | (+F/2, 0, 0) | +x |

**5. `duct-straight`**: origin at the centre of the duct.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | duct-opening | 600×600 | (−60, 0, 0) | −x |
| b | duct-opening | 600×600 | (+60, 0, 0) | +x |
| side | door-frame | 45×45 | (0, 0, +30) | +z |

**6. `duct-elbow`**: origin at the corner where the two centre lines meet.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | duct-opening | 600×600 | (−60, 0, 0) | −x |
| b | duct-opening | 600×600 | (0, +60, 0) | +y |

**7. `inspection-door`**: origin at the centre of the frame's back face.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| frame | door-frame | 45×45 | (0, 0, 0) | −z |

**8. `grating-panel`**: origin at the centre of the top surface.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| n | deck-edge | 100 | (0, 0, −50) | −z |
| s | deck-edge | 100 | (0, 0, +50) | +z |
| e | deck-edge | 100 | (+50, 0, 0) | +x |
| w | deck-edge | 100 | (−50, 0, 0) | −x |

**9. `handrail-section`**: origin on the deck line under its middle.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | rail-post | Ø4.8 | (−50, 110, 0) | −x |
| b | rail-post | Ø4.8 | (+50, 110, 0) | +x |

**10. `handrail-post`**: origin at the centre of the base plate.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| base | deck-edge | post | (0, 0, 0) | −y |
| left | rail-post | Ø4.8 | (0, 110, 0) | −x |
| right | rail-post | Ø4.8 | (0, 110, 0) | +x |

**11. `ladder`**: origin on the ground between the stringers.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| top | ladder-top | 45 | (0, 300, 0) | −z |

**12. `chain-hoist`**: origin at the top hook.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| top | hook | 1 t | (0, 0, 0) | +y |
| load | hook | 1 t | (0, −100, 0) | −y |

**13. `beam-trolley`**: origin at the centre of the beam's lower flange, underneath.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| a | beam-flange | HEB 200 | (−75, 0, 0) | −x |
| b | beam-flange | HEB 200 | (+75, 0, 0) | +x |
| eye | hook | 1 t | (0, −25, 0) | −y |

**14. `steel-tank`**: origin at the centre of the base.
| Port | Type | Size | Position | Facing |
|---|---|---|---|---|
| lug1 | hook | 1 t | (−70, 120, 0) | +y |
| lug2 | hook | 1 t | (+70, 120, 0) | +y |
| nozzle | flange-face | DN100 | (+112, 60, 0) | +x (face of a 12 cm nozzle on the end wall) |

## 2. Port types and compatibility

### The nine port types

| Type | What it is in the plant | Sizes |
|---|---|---|
| pipe-end | A plain pipe end, or a flange's weld neck: joins by **welding** | DN50 / DN100 / DN150 |
| flange-face | A flat flange face with a bolt circle: joins by **bolting**, with a gasket | DN50 / DN100 / DN150 |
| duct-opening | The open end of a square duct: joins with a slip joint | 600×600 |
| door-frame | The cut-out in a duct wall, or the door frame that fills it | 45×45 |
| deck-edge | The edge of a grating panel, or the base of something standing on it | 100 (edge), post |
| rail-post | Where a handrail meets a post | Ø4.8 |
| ladder-top | The top of a ladder's stringers, which bolt to a platform edge | 45 |
| beam-flange | The end of a runway beam, which splices to the next beam | HEB 200 |
| hook | A hook, a trolley eye or a lifting lug | 1 t |

### Rules that apply to every join

1. The two port types must be an allowed pair (matrix below).
2. Their sizes must match exactly.
3. They must face each other once both parts are placed (opposite facings). One exception: a post's base (facing −y) stands **on** a grating edge, so it joins any deck-edge facing.
4. A port joins only one other port.

| Rule broken | What the pill says |
|---|---|
| Sizes differ | Named by part, e.g. **"DN100 flange won't meet DN150 pipe: different sizes. This kit has no reducer."** |
| Facings don't oppose | **"These two connections face the same way. Turn one part round."** |
| Port already used | **"That connection is already taken."** |

### Which types may join

✓ = may join when sizes match and they face each other. A letter = refused, with the reason below.

| | pipe-end | flange-face | duct-opening | door-frame | deck-edge | rail-post | ladder-top | beam-flange | hook |
|---|---|---|---|---|---|---|---|---|---|
| **pipe-end** | ✓ weld | A | P | P | P | P | P | P | P |
| **flange-face** | A | ✓ bolt | P | P | P | P | P | P | P |
| **duct-opening** | P | P | ✓ | B | P | P | P | P | P |
| **door-frame** | P | P | B | ✓ (C) | P | P | P | P | P |
| **deck-edge** | P | P | P | P | ✓ (D) | E | ✓ | P | P |
| **rail-post** | P | P | P | P | E | ✓ (F) | G | P | P |
| **ladder-top** | P | P | P | P | ✓ | G | H | P | P |
| **beam-flange** | P | P | P | P | P | P | P | ✓ | J |
| **hook** | P | P | P | P | P | P | P | J | ✓ (K) |

(C), (D), (F) and (K): the type pair is allowed only between the right kinds of part; the other combinations are refused with that reason.

### Refusal reasons, in plain words

| Code | When | What the pill says |
|---|---|---|
| A | A plain pipe end meets a flange face | "A plain pipe end can't bolt to a flange. Weld a flange set onto the pipe first." |
| B | A duct's open end meets a door frame | "A door goes in the side of a duct, not across its open end." |
| C | Two doors, or two duct cut-outs | "A door needs a duct wall to sit in, and a duct cut-out needs a door." |
| D | Two post bases, or a post base and a ladder top | "A post stands on a grating panel, not on another post or a ladder." |
| E | A post's rail joint meets a deck edge | "Handrails clamp to posts, not to the grating. Stand a post there first." |
| F | Two rail sections end to end, or two posts side by side | "A rail section has to run between two posts: post, rail, post." |
| G | A ladder top meets a handrail | "A ladder hooks onto the platform edge, not onto the handrail." |
| H | Two ladder tops | "Two ladders can't hook onto each other. Hook the ladder onto a platform edge." |
| J | A beam end meets a hook | "A hook hangs from the trolley under the beam, not from the end of the beam." |
| K | Two loads, two hoists, a tank on a trolley, or a hoist upside down | "Hang the hoist by its top hook from the trolley, and lift the load with its bottom hook. A load never hangs straight from the trolley." |
| P | Two different families: pipework, ductwork, platform, lifting | "These belong to different kinds of equipment. A pipe, a duct, a platform and a hoist don't connect to each other." |

The allowed combinations inside (C), (D), (F) and (K):

- **door-frame:** `duct-straight.side` ↔ `inspection-door.frame` only.
- **deck-edge:** grating ↔ grating (panels side by side), and grating ↔ post base.
- **rail-post:** post ↔ rail section only.
- **hook:** hoist **top** ↔ trolley **eye**, and hoist **load** ↔ tank **lug**.

## 3. Materials and colours

Each colour is the mid tone (front faces). Drawing uses three tones from one light direction: top +18% lightness, front = the hex below, side −22% lightness, plus a 1 px edge 35% darker.

| Material | Hex | Used on |
|---|---|---|
| Galvanised steel | `#9AA3AD` | Pipes, elbows, flange sets, door frame, grating, chain, runway beam, tank |
| Aluminium | `#C9D0D8` | Ducts and duct elbows |
| Safety yellow | `#F5B800` | Handrails, posts, ladder, hoist body, trolley, tank lugs |
| Copper | `#B8733D` | Gate-valve handwheel and stem |
| Rubber black | `#2B2B2B` | Gaskets, door seal, hoist hand chain |
| Painted red (fire) | `#AF2B1E` (RAL 3000) | Gate-valve body |
| Glass | `#A9D6E5` at 40% opacity | Inspection-door viewing window |

## 4. The five guided builds

Each build reveals one step at a time. A step ticks itself when its join exists, then **Next** lights up. The last card asks the check question, and the right answer earns the tick.

### Build 1: Fit an inspection door on a duct
- **Teaches:** a single snap, and why a door doesn't go on an open end.
- **Parts:** `duct-straight` ×1, `inspection-door` ×1.
- **Joins:**
  1. `inspection-door.frame` ↔ `duct-straight.side`
- **Steps:**
  1. Drag the duct onto the stage.
  2. Drag the door to the side of the duct and watch for the green rings.
  3. Try the door on an open end to see it refuse (reason B).
- **Result:** a 120 cm aluminium duct with a 50 × 50 cm galvanised door set into its side, glass window facing out.
- **Check:** "Why does the door go in the side of the duct?"
  - a) So the duct can be cleaned and checked without taking it apart ✓
  - b) Because the open ends are too small
  - c) To let air out

### Build 2: Join two pipes with a flange and a gate valve
- **Teaches:** welded joints against bolted joints, and matching sizes.
- **Parts:** `pipe-straight` DN100 ×2, `flange-pair` DN100 ×2, `gate-valve` DN100 ×1.
- **Joins:**
  1. `pipe A.b` ↔ `flange 1.neck` (weld)
  2. `flange 1.face` ↔ `valve.a` (bolt)
  3. `valve.b` ↔ `flange 2.face` (bolt)
  4. `flange 2.neck` ↔ `pipe B.a` (weld)
- **Steps:**
  1. Place pipe A.
  2. Weld a flange set onto its end.
  3. Bolt the valve to the flange.
  4. Bolt the second flange set to the valve.
  5. Weld pipe B on.
  6. Optional: change pipe B to DN150 and watch it refuse ("DN100 flange won't meet DN150 pipe…").
- **Result:** a straight DN100 line 441 cm long (200 + 11 + 19 + 11 + 200), with a red gate valve and copper handwheel in the middle.
- **Check:** "Why is the valve bolted between two flanges instead of welded in?"
  - a) So it can be unbolted and replaced without cutting the pipe ✓
  - b) Because bolts are stronger than welds
  - c) Because valves can't be welded

### Build 3: Safe access platform: grating, handrail and ladder
- **Teaches:** standing parts on a deck, post–rail–post, and leaving one edge open for access.
- **Parts:** `grating-panel` ×2, `handrail-post` ×2, `handrail-section` ×1, `ladder` ×1.
- **Joins:**
  1. `grating A.e` ↔ `grating B.w`
  2. `post 1.base` ↔ `grating A.n`
  3. `post 2.base` ↔ `grating B.n`
  4. `post 1.right` ↔ `rail.a`
  5. `rail.b` ↔ `post 2.left`
  6. `ladder.top` ↔ `grating A.s`
- **Steps:**
  1. Lay the two grating panels side by side.
  2. Stand a post on the back edge of each.
  3. Clamp the rail between the posts.
  4. Hook the ladder onto the front edge.
- **Result:** a 200 × 100 cm galvanised platform 3 m up, with a yellow handrail along the back and a yellow ladder at the front left.
- **Check:** "How high is the top rail of a handrail?"
  - a) 90 cm
  - b) 110 cm ✓ (EN ISO 14122-3)
  - c) 150 cm

### Build 4: Hang a chain hoist from a beam trolley over a pot
- **Teaches:** the lifting chain, from beam to trolley to hoist to load.
- **Parts:** `beam-trolley` ×1, `chain-hoist` ×1, `steel-tank` ×1 (standing in for the pot shell).
- **Joins:**
  1. `hoist.top` ↔ `trolley.eye`
  2. `hoist.load` ↔ `tank.lug1`
- **Steps:**
  1. Place the runway beam.
  2. Hang the hoist from the trolley by its top hook.
  3. Place the tank under it.
  4. Hook the load hook onto a lifting lug.
  5. Try hanging the tank straight from the trolley to see it refuse (reason K).
- **Result:** a galvanised HEB 200 beam with a yellow trolley, a 1 t chain hoist hanging from it, and its load hook on the tank's lug.
- **Check:** "What does "1 t" on the hoist mean?"
  - a) It weighs one tonne
  - b) It may lift at most one tonne (its safe working load) ✓
  - c) It lifts one tonne per minute

### Build 5: Guarded access around the anode-change area (combines 3 and 4)
- **Teaches:** putting two systems side by side safely: people stay behind the rail while the load moves.
- **Parts:**
  - From Build 3: `grating-panel` ×3, `handrail-post` ×3, `handrail-section` ×2, `ladder` ×1.
  - From Build 4: `beam-trolley` ×2, `chain-hoist` ×1, `steel-tank` ×1.
- **Joins:**
  - Platform: all six joins from Build 3, plus:
    1. `grating B.e` ↔ `grating C.w`
    2. `post 3.base` ↔ `grating C.n`
    3. `post 2.right` ↔ `rail 2.a`
    4. `rail 2.b` ↔ `post 3.left`
  - Lifting: both joins from Build 4, plus:
    1. `beam 1.b` ↔ `beam 2.a` (the runway splice, so the trolley can travel 3 m alongside the platform)
- **Steps:**
  1. Build the platform.
  2. Extend it with a third panel and a second rail.
  3. Splice the second beam onto the runway.
  4. Hang the hoist and hook the tank.
- **Result:** a 300 × 100 cm platform 3 m up, railed along the side that faces the lifting zone, with a 3 m runway beside it and the hoist over the tank.
- **Check:** "Where should people stand while the hoist lifts?"
  - a) Under the load, to guide it
  - b) On the platform, behind the handrail ✓
  - c) On the ladder

## 5. Look and feel (from the reference video, 2026-12-11)

The Workshop follows the "Learn Arduino" reference video, made for Ammar's field and for a phone first.

**Scene**
- Warm engineering paper: cream `#F4EEDF`, a faint 2 cm grid `#E6DCC6`, and thin circuit-line ornaments at the edges.
- Parts are chunky isometric illustrations: flat tones in fixed bands, with a **bold dark outline around each part** (`#2B2A28`, 2 px) and thin edges on the creases inside it.
- Turning the view rotates the whole scene together. Ports show as small rings: green when a join is possible, red when it's refused.

**Phone layout** (desktop shows the same pieces side by side)
- **Top:** title, progress (for example "Builds 2/5"), and undo, redo and zoom.
- **Middle:** the scene, full screen. Large ‹ › arrows on the sides switch between builds.
- **Bottom:** a swipeable strip of build cards (thumbnail, number, title, tick). Above it, the parts shelf while building.
- **Tap a part:** an inspector card with size chips (DN50 / DN100 / DN150), a length or height slider, Rotate, Copy, Delete and Zoom to it.
- **Pull-up sheet with tabs:**
  - **Overview:** what it is and three hints.
  - **Ports:** each connection, its type and size.
  - **Specs:** sizes, material and standard.
  - **Safety:** the rule that matters, such as top rail 110 cm or "1 t is the limit".

**Things that run** (this replaces the video's code box; no code for him)
- **Valve:** open or close it with a slider, and flow arrows move through the line.
- **Hoist:** a load slider raises the hook, with a live "kg of 1000 kg" readout that turns red above the limit.
- **Inspection door:** open and close it.
- **Live measurement tags while dragging:** hook height above the tank, a part's clearance to its neighbour, platform height. Like the video's "22 cm" tag, they follow the drag.

**Cables**
- Soft curved cables, drawn as Bézier curves, for the things that really are flexible: the hoist's power cable and pendant, an air hose and an earthing cable.
- Pipes and ducts stay rigid and snap.

**Feel** (Apple fluid-interface rules)
- A part follows the finger 1:1 from where it was grabbed.
- Snapping settles on a critically damped spring of about 0.3 s, with a haptic tick on the same frame.
- A refusal keeps the part where it is, with a small red shake and the reason.
- Turning follows the finger and settles on the nearest of the 4 views, using the swipe's momentum.
- Nothing ever locks input.

## 6. Alba equipment for phase 2 (assumed, not confirmed by Ammar)

Ammar can't photograph the plant, so the library grows from what a large aluminium smelter is known to run. Each item below becomes a part in the same way: primitives, materials, ports.

- **Potlines:**
  - pot (reduction cell) shell section
  - anode assembly (rod, yoke, carbon block)
  - aluminium and copper busbar sections
  - crust breaker
  - tapping ladle
  - pot-tending-machine hoist
- **Fume treatment:** duct runs, dampers, bag-filter unit, exhaust fan, stack section.
- **Alumina handling:** silo, hopper, pneumatic conveying pipe, airslide.
- **Casthouse:** holding furnace, launder, casting pit, ingot mould, saw.
- **Carbon plant:** anode baking furnace section, rodding-shop station.
- **Utilities:** cooling-water pump, heat exchanger, air receiver, transformer and rectifier cabinets.
- **Everywhere:**
  - overhead crane and monorail
  - stairs
  - cage ladder
  - fire hydrant and extinguisher
  - eyewash station
  - barrier and signs

The main output no longer needs a photo: Ammar builds the scene on paper, then the AI turns it into a realistic picture. Placing an assembly on a photo (Step 6) stays as an option.

## Not in this plan

These are left for later steps, so nothing here needs code yet:

- How parts are drawn (Step 3)
- How snapping works on screen (Step 4)
- The build cards' wording in the app (Step 5)
- Photo placement (Step 6)

There are no reducers, tees or cages in this kit. Refusals that need one say so.
