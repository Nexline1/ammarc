# Build Ammarc's 3D Workshop

Build a colourful, 3D-looking equipment workshop inside Ammarc. Ammar snaps real plant equipment together on his phone, sees it as a solid assembly, then drops it onto a photo of the spot.

| | |
|---|---|
| **Difficulty** | Intermediate |
| **Time** | About 4 hours across 7 steps |
| **Built on** | The existing Ammarc repo (`armature/`): Flutter app in `mobile/`, server in `server/`, website in `src/` |
| **Cost** | Free to build in demo mode. Real AI renders need the two API keys already planned for Render. |
| **Device** | Windows PC to build. Ammar uses it on his phone (Android APK, or iPhone at `/m`). |

---

## 30-second summary

Ammar thinks in equipment. A flange goes on a pipe, a door goes in a duct, and a handrail goes round a platform. Today he can drop flat drawings onto a photo, but he can't connect two things and see whether they fit.

In this project you prompt Claude Code to add a **Workshop** to Ammarc. It's a phone-first editing space where equipment comes as solid-looking, colour-coded 3D pieces with **connection points**. When he drags one piece near another, the matching points glow green and snap together, like wiring a circuit in Wokwi.

He can turn the whole assembly around to see it from any side. Then he can drop it onto a photo of the real spot, and Ammarc's AI turns it into a realistic picture.

## What you'll build

By the end you'll have:

- **A 3D-look parts library:** Alba equipment drawn as shaded isometric solids (pipes, flanges, valves, duct sections, doors, gratings, handrails, ladders, hoists, tanks) in material colours: steel grey, aluminium silver, safety yellow, copper and rubber black.
- **Connection points that snap:** every part has typed ports (flange face, pipe end, bolt plate, door frame, rail post). Compatible ports glow **green** and snap with a haptic tick. Incompatible ones glow **red** and refuse, with a one-line reason ("DN100 flange won't meet DN150 pipe").
- **A turntable view:** rotate the assembly in 90° steps (front, right, back, left, top) with one swipe. It's lit and shadowed so it reads as a real object.
- **Five guided builds** for Ammar's plant work, each revealed one step at a time with **Next**, a quick check question, and a tick he keeps:
  1. Fit an inspection door on a duct
  2. Join two pipes with a flange and a valve
  3. Build a safe access platform: grating, handrail and ladder
  4. Hang a hoist over a pot
  5. Combined project: guarded access around the anode-change area
- **Photo placement:** drop the finished assembly onto his photo in perspective. The existing Ammarc loop (marks → Claude plan → AI render) then makes it look real.

**Secret mission:** an "exploded view" button that slides connected parts apart along their joints and back again, so Ammar can show his supervisor exactly how something is assembled.

## Prerequisites

- The Ammarc repo on this PC (`C:\Users\user\Downloads\New folder\armature`), with the Flutter SDK at `%LOCALAPPDATA%\ammarc-tools\flutter` (already set up).
- Claude Code with a paid plan.
- No 3D-modelling skills needed: every part is drawn in code from a few measurements.

---

## Step 0: Before you start

You're building a phone-first workshop so that Ammar can put plant equipment together, see it as a solid object and send it into a real photo of his plant, without CAD.

> ✍️ **In this project, I'm building…** so that Ammar can…

---

## Step 1: Start Claude Code in the Ammarc folder

Every file in this project must land in the existing repo, so the Workshop ships with the app he already uses.

1. Open PowerShell.
2. Move into the repo and start Claude Code:

```powershell
Set-Location "$HOME\Downloads\New folder\armature"; claude
```

3. Send this starter prompt:

```text
Confirm your working folder is the Ammarc repo (it has mobile/, server/, src/ and shared/). Read mobile/README.md, mobile/lib/board.dart, mobile/lib/raster.dart and src/elements/catalog.ts, then summarise in 6 lines how the phone app draws elements today. Do not change any files yet.
```

**You should see:** a short summary saying elements are flat SVG drawings placed on a photo by the Flutter `CustomPainter` in `board.dart`, and loaded from `/api/catalog`.

---

## Step 2: Plan the parts and the five builds

A fixed plan stops the Workshop drifting. Every later step builds the same parts, ports and builds.

Send this prompt:

```text
Create docs/workshop-plan.md for a Workshop inside the Ammarc phone app, used by a plant engineer at an aluminium smelter (Alba). Do not write code yet.

1. Parts (14, each with: id, name EN + Arabic, real size in cm, material colour, and its connection ports):
   pipe-straight, pipe-elbow-90, flange-pair, gate-valve, duct-straight, duct-elbow, inspection-door, grating-panel, handrail-section, handrail-post, ladder, chain-hoist, beam-trolley, steel-tank.

2. Port types (each port has a type, a size and a facing direction):
   pipe-end (DN50/DN100/DN150), flange-face (DN50/DN100/DN150), duct-opening (600x600), door-frame, deck-edge, rail-post, ladder-top, beam-flange, hook.
   Write the compatibility table: which port types may join, and that sizes must match. Give one plain-English reason for each refusal.

3. Materials and colours (one hex each): galvanised steel, aluminium, safety yellow, copper, rubber black, painted red (fire), glass.

4. Five guided builds, in this order, each with its parts, the joins to make, a visible result, and one quick check question with its answer:
   1) Fit an inspection door on a duct
   2) Join two pipes with a flange and a gate valve
   3) Safe access platform: grating, handrail, ladder
   4) Hang a chain hoist from a beam trolley over a pot
   5) Guarded access around the anode-change area (combine 3 and 4)

Print docs/workshop-plan.md when done.
```

**Check:** five builds in this exact order. Every part has ports. Every refusal has a reason a non-programmer understands. If anything is missing:

```text
Revise docs/workshop-plan.md so every part lists its ports with type, size and direction, every build lists its joins and its check question, and every refusal in the compatibility table has a one-line reason. Keep exactly five builds in the same order. Print it.
```

---

## Step 3: Make the parts look 3D, with colour

This is the moment the Workshop stops looking like flat stickers. Each part is drawn as a shaded isometric solid: three tones per surface (light top, mid front, dark side), a soft contact shadow, and the material colour.

```text
Using docs/workshop-plan.md, add mobile/lib/workshop/parts.dart and mobile/lib/workshop/iso.dart.

- iso.dart: an isometric projection helper (30° axes) with 4 view angles (front-right, back-right, back-left, front-left) plus top. Primitives drawn with Flutter Canvas: box, cylinder (pipe), torus segment (elbow), disc (flange), with three-tone shading from one light direction, a 1px darker edge line, and a soft elliptical contact shadow.
- parts.dart: the 14 parts from the plan, each built from those primitives at its real size in cm, coloured by its material, with its ports in part-local 3D coordinates and facing vectors.
- No 3D engine and no new packages: Canvas only, so it runs on Android and on iPhone at /m.
- Add a debug page mobile/lib/workshop/gallery.dart that shows all 14 parts in a grid, with a button that turns every part to the next view angle.

Run flutter analyze and report errors. Do not touch board.dart yet.
```

**Try it:** build the web version and open the gallery.

```text
Wire the gallery temporarily behind a long-press on the Ammarc logo in the side menu. Build the web version into dist/m, start the demo server, and tell me the URL to open.
```

**You should see:** 14 solid-looking pieces in their real colours. Pressing **Turn** rotates them all to the next side, and the shading stays consistent.

> ✍️ **What makes a part read as 3D on a flat screen?** The light top, mid front and dark side, plus…

---

## Step 4: Snap things together

This is the Wokwi-wiring moment: connecting two things should feel physical.

```text
Add mobile/lib/workshop/assembly.dart and mobile/lib/workshop/workshop_view.dart.

- An Assembly holds placed parts (part id, position, which of 4 rotations) and joins (part A port, part B port).
- workshop_view.dart: a full-screen phone editor in the same style as mobile/lib/editor.dart (white top bar with X / undo / redo / Done, a bottom bar, the describe box).
  - Bottom: a horizontal shelf of the 14 parts as 3D thumbnails; drag one onto the stage.
  - Dragging a part shows its ports as small rings. Within 40 px of a free port on another part:
      compatible → both rings glow green, the part snaps flush (aligned to the joining port's facing), HapticFeedback.mediumImpact, and a short "clack" flash;
      incompatible → rings glow red, no snap, and a pill shows the plain reason from the plan.
  - Joined parts move together; long-press a joint to unjoin.
  - One-finger swipe on empty stage = turn the whole assembly to the next view angle (animated 250 ms); two fingers = zoom/pan.
  - Tap a part: a contextual bar with Rotate 90°, Copy, Change size (only sizes allowed by its ports), Delete.
- Draw parts back-to-front by depth so nearer parts cover farther ones.

Add unit tests in mobile/test/assembly_test.dart: compatible ports snap, wrong sizes refuse with the right reason, a joined pair moves together, and unjoin works. Run flutter test and report the results.
```

**Try it:** drag a pipe, then a flange, towards its end.

**You should see:** both rings turn green, the flange clicks flush, and the phone ticks. Now drag a DN150 pipe to a DN100 flange.

**You should see:** red rings and the pill "DN100 flange won't meet DN150 pipe".

---

## Step 5: The five guided builds

Each build teaches one kind of join, in the same Next → check → tick rhythm as the lesson site.

```text
Add mobile/lib/workshop/builds.dart with the five builds from docs/workshop-plan.md.

- In the Workshop, a "Builds" button opens a sheet listing the five builds in order with a tick on finished ones.
- Opening a build preloads only its parts on the shelf and shows a card above the stage that reveals one step at a time with a Next button ("Drag the duct onto the stage", "Snap the inspection door into the opening — watch for the green rings", …).
- A step is checked automatically when its join exists, then Next lights up.
- The last card asks the build's quick check question (3 choices). The right answer marks the build done; remember ticks with shared_preferences.
- English and Arabic for every card (mobile/lib/i18n.dart style), right-to-left in Arabic.

Run flutter analyze and flutter test.
```

**Try it:** finish Build 1 on a phone-sized browser (430 × 860).

**You should see:** each card appear one at a time, Next light up only after the correct join, and a tick on Build 1 after the right answer.

> ✍️ **How did the app prove the join was right before letting him continue?**

---

## Step 6: From the Workshop to his photo

This is where it becomes Ammarc: the assembly goes into the real plant photo, and the AI makes it real.

```text
Connect the Workshop to the existing Ammarc loop without changing how turns work:

- In the picture editor (mobile/lib/editor.dart), add "Workshop" next to Elements. It opens workshop_view.dart.
- Workshop "Done" turns the assembly into one element on the photo: render it to a transparent PNG at the current view angle, upload it with Api.upload, and add it as a SceneElement of kind 'part' whose prompt lists every part, its real size, its material and every join (e.g. "DN100 galvanised pipe, DN100 flange pair bolted, gate valve, 2.4 m run"). Its size uses the photo's scale when one is set.
- In the editor, the new element gets the normal handles, and a "Fit to perspective" control: drag its four corners to match the floor or wall.
- Sending a sentence then uses the existing runTurn: the element's prompt and picture go to Claude and the renderer exactly like parts do today.

Update the server prompt in server/claude.ts so a Workshop assembly is treated as exact geometry to keep (sizes, joins, materials), not a loose suggestion. Keep the website working. Run npx tsc, npx vitest and flutter test, then report.
```

**Try it:**
1. Open a plant photo.
2. Open the Workshop and build Build 2, the pipe and valve.
3. Tap Done.
4. Drag the corners onto the pipe rack.
5. Type "make this real, bolted to the existing line".

**You should see:** in demo mode, the assembly baked onto the photo. With API keys set, a realistic pipe, flange and valve that keep his layout.

---

## Step 7: Ship it to his phone

The app already ships through `main`, so there's no new hosting.

```text
Commit the Workshop on a new branch named workshop, push it, and watch the mobile workflow until analyze, tests, the APK build, the web build and the emulator smoke test all pass. Fix only failures. Then stop and ask me before merging.
```

After you approve the merge, publish the Android build:

```powershell
gh workflow run mobile --repo Nexline1/ammarc --ref main -f release=1.4.0
```

**You should see:**
- **iPhone:** the Workshop at `https://ammarc-d68t.onrender.com/m/` about 10 minutes after the merge.
- **Android:** the new APK at `https://ammarc-d68t.onrender.com/app`.

---

## 💎 Secret mission: exploded view

```text
In the Workshop, add an "Explode" toggle: every join slides its two parts apart along the joint's facing direction by 30% of the smaller part's size (animated, spring, 400 ms), with a thin dashed line showing where they meet; toggle again to bring them back. Add it to the Share sheet as an image ("assembly-exploded.png") so Ammar can send it to his supervisor.
```

---

## Before you go

- Keep everything running. Render and the APK release are free in demo mode.
- Real AI renders need `ANTHROPIC_API_KEY` and `OPENAI_API_KEY` in Render → ammarc → Environment. The daily caps already protect the spend.
- Nothing to delete: the Workshop lives in the same repo and app.

> ✍️ **What did you learn?** The key tools I used include… Key concepts I learned include ports and compatibility, isometric shading, …
