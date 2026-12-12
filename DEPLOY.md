# Test it, then put it live

The idea: a **test copy** on its own Render address, with its own storage. You and Ammar use it until it's
right. Only then does it replace the live site. Ammar's live app isn't touched until the last step.

Each step says who does it. "You" means only you, because it involves an account, a password, a key or a payment.

---

## 0. Right now, on this PC (no setup, free)

The new version is already running on this computer in demo mode at **http://localhost:5199/m/**.
Demo mode draws nothing real: the "picture" is your photo again. But every screen, button, the
"Go?" step, size labels, Settings and backup work. It's good for checking the flow, not the picture quality.

To try it with real AI on this PC (costs a few cents per picture):

1. **You**: copy `.env.example` to `.env` in the `armature` folder and paste your two keys after
   `ANTHROPIC_API_KEY=` and `OPENAI_API_KEY=`. `.env` is never uploaded to GitHub.
2. Run, in the `armature` folder:
   ```
   npm run preview
   ```
3. Open the address it prints, then add `/m/`.

## 1. Unblock GitHub (**you**, 2 min)

Pushing fails with "verify your email". Go to **github.com/settings/emails**, click the verify link GitHub
emails you, then tell me. I push the branch:
```
git push -u origin workshop-studio
```
This only uploads the branch. The live site deploys from `main`, so nothing changes yet.

## 2. Storage that survives restarts: Supabase (**you**, 10 min, free)

Render's free server forgets every file whenever it restarts or redeploys. Supabase keeps a copy of
his projects and pictures, and the server pulls them back when it starts.

1. supabase.com → sign up → **New project**. Name it `ammarc`, pick region **Frankfurt (eu-central-1)**, and save
   the database password somewhere (the app doesn't use it).
2. Left menu → **Storage** → **New bucket**:
   - `ammarc` (Ammar's real data), **Private** (leave "Public" off)
   - `ammarc-test` (the test copy's data), also **Private**
3. **Project Settings → API keys**. Keep these two for step 3:
   - **Project URL** (`https://xxxx.supabase.co`)
   - the **secret / service_role** key. This one is a password: never put it in chat, a screenshot or the app.

Free Supabase projects pause after a week with no activity. The server touches storage once a day, and
GitHub pings the site every 5 minutes, so it stays awake.

## 3. The test copy on Render (**you**, 10 min, free)

render.com → **New → Web Service** → pick the `Nexline1/ammarc` repo, then fill in:

| Field | Value |
|---|---|
| Name | `ammarc-test` |
| Branch | `workshop-studio` |
| Region | Frankfurt |
| Runtime | Node |
| Build command | `npm ci && npm run build && bash mobile/tool/build-web.sh` |
| Start command | `npm start` |
| Instance type | Free |
| Health check path (Advanced) | `/api/status` |

**Environment variables** (same tab):

| Key | Value |
|---|---|
| `NODE_VERSION` | `24` |
| `HOST` | `0.0.0.0` |
| `APP_PASSWORD` | a password for the test copy (not the same as the live one) |
| `SESSION_SECRET` | any long random text, e.g. two words and numbers |
| `ANTHROPIC_API_KEY` | your key (leave empty to test in demo mode first) |
| `OPENAI_API_KEY` | your key (leave empty for demo mode) |
| `SUPABASE_URL` | Project URL from step 2 |
| `SUPABASE_SERVICE_KEY` | secret key from step 2 |
| `SUPABASE_BUCKET` | `ammarc-test` |
| `DAILY_IMAGE_CAP` | `20` (a spend guard for testing) |
| `DAILY_CLAUDE_CAP` | `100` |

Create it. The first build takes about 10 minutes. You get an address like `https://ammarc-test-xxxx.onrender.com`.
Open it with **/m/** on the end. Every new push to `workshop-studio` updates the test copy by itself.

## 4. Test on the test copy (you, then Ammar)

Open `https://<test address>/m/` on your phone (Safari → Share → **Add to Home Screen** on iPhone).

**Storage works**
- Settings (side menu → Settings & backup): the cloud line says the cloud copy is **on**.
- Make an idea with two pictures. In Render → `ammarc-test` → **Manual Deploy → Restart service**.
  Open the app again: the idea and pictures are still there. *This is the test the live site fails today.*
- Sign out, sign in with the password: everything is back.
- Settings → **Download a backup**: a `.json` file saves.

**The editing flows** (needs the real keys)
- Select tool: tap a part → it lights up with its name → "make it green" → only that part changes.
- Dot on something + "change this" → it shows the photo with its guess outlined: **This one?**
- "make the opening 5 cm wider than the tube" → **I'll … Go?** first. Go → picture, plus a blue "+5 cm" label.
- On an existing plate: "make it see-through so I can see the hole" → Go → you can see behind the plate.
- Erase over a pipe + "remove" → the whole pipe is gone, with no ghost and no shadow.
- Export → Slides → the PDF opens; the footer says it's an illustration.

**The phone checks**: [TESTING-IPHONE.md](TESTING-IPHONE.md), using the test address instead of the live one.

Then let **Ammar** use the test copy for a day with his own real photos and sentences, and watch one session
if you can. Anything wrong, send me the screenshot. I fix it on the branch and the test copy updates.

## 5. Put it live (when the test copy is right)

1. **Ammar** saves anything he can't lose from the *current* live app, using Share on each picture. The old version has
   no backup, and its free disk forgets everything on the next deploy anyway.
2. **You**: Render → the live `ammarc` service → **Environment** → add the same variables as the test copy, but with
   `SUPABASE_BUCKET` = `ammarc` and Ammar's real password in `APP_PASSWORD` (it's probably already there). Save.
   Saving restarts the live site, which is fine.
3. **You say "merge"**, then I open the pull request `workshop-studio → main`. You (or I, on your yes) merge it.
   Render redeploys the live site in about 10 minutes.
4. Check `https://ammarc-d68t.onrender.com/api/status` shows `"cloudBackup":true`. Open `/m/` and run the
   storage checks from step 4 once more on the live site.
5. Optional: delete the test service on Render, or keep it for the next round of changes.

**Android app**: GitHub → Actions → **mobile** → Run workflow → put a version (e.g. `1.1.0`) in *release*.
It builds, tests and publishes the APK, and Ammar installs it from `/app`.

## What it costs

| | Cost |
|---|---|
| Render free + Supabase free | 0 |
| Claude (planning, checks) | about 1–3 cents per sentence |
| Images (gpt-image) | about 4–20 cents per picture, depending on quality |
| Daily caps | stop spend at 60 pictures / 300 Claude calls a day (change them in Environment) |

Later, if it sleeps or feels slow: Render **Starter** ($7/month) never sleeps. Supabase stays the storage either way.
