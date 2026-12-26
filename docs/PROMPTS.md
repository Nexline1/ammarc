# How Ammarc tells each AI what to do

Built from Ammar's six real chats (42 screenshots, December 2026), not from guesses about him.

## What his chats showed

| What he wrote | What went wrong | What answers it now |
|---|---|---|
| "Make it 3d" (again and again) | The plant behind it vanished; he repeated himself because nothing was drawn | Job **look**: same scene, everything listed, drawn at once with no Go / Change |
| "Remove the bolts" → later "clean 3D render" | The bolts came back. The app itself asked for "visible bolts" in every picture | **Design so far** ("no bolts on either flange") goes with every later picture; the bolts line is only sent when something is added |
| "وش فيك اليوم تعبان ما تفهم" | Read as a new message | A complaint means the last request, stronger, with what was missed |
| Photo of an arm, "Put Same this in the box" | Made a library part, or a plain flat bar | Job **like_this**: the photo itself goes to the image model as the object to copy |
| A red arc, "Put u pipe same the red line" | Good, then "fixed" to another route | Job **sketch_on_photo**: his line is the route, no better one |
| "Put flat bar for holding the door box" | One end hung in the air | Both ends and how they are fixed must be in the brief; the check looks for loose ends |
| "Make it little down" | Legs shortened | "A little down" = move, same shape, same size |
| "سوها خلفيه للتلفون" | Said portrait, stayed landscape | Portrait shape is set, and the scene continues into the new space |
| Tapped long English buttons with "E1", "M2" | He couldn't tell what they did | Buttons in his language, short, never with our tags (code removes any that slip through) |
| Workshop build, "Make it real" | Good | Job **workshop**: his parts list is counted, nothing added or left out |

## How it works

1. **Code picks the job** from facts: what is on the picture, what he drew, whether he sent a photo; his words only when those don't settle it. "Ok", "again" or a complaint counts as the request before it.
2. **Claude gets** the core (who he is, memory, limits, fields) + that one job + his rules. Never another job's rules.
3. **Claude sees** the first picture, the previous one and the current one, what each step changed or missed, and the design so far.
4. **The image model gets** one task for that job, each picture numbered with its role, the change, what is already decided, what stays, the style, and what is not allowed.
5. **The check** compares before and after with that job's own questions and the design so far. What it misses is remembered with the picture.

The memory sits on each picture. Going back to an earlier picture brings back the design as it was then.

| Job | When |
|---|---|
| drawing | his drawing on a blank page |
| sketch_on_photo | he drew the new thing over a photo |
| workshop | a Workshop build becomes a real machine |
| place | elements placed on a picture |
| like_this | "same as this" with a photo he sent |
| remove | eraser, or "remove" / "شيل" |
| look | real, 3D, another view, another shape |
| new | words on an empty board |
| edit | everything else |

## Models

- Claude Opus 5.6 plans, checks and reads drawings. If an account can't use it, 5.5 answers.
- GPT-Image-2.6 Sunburst draws, at high quality. If it is refused, 2.5 draws.

## The loop

`tests/prompts.test.ts`: every sentence above, plus the same wishes in other words, must reach the right job, and accepted changes must survive. Free, runs on every change.

`evals/run.ts --live --only=ammar`: Claude answers his real requests. Costs about 6 cents a case. Read each miss, change the one job it belongs to, run again.

Files: `server/prompts.ts` (Claude), `server/compile.ts` (image model).
