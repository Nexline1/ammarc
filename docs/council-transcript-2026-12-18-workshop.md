# Council: Workshop redesign (2026-12-18)

**Question:** How should the Ammarc Workshop be redesigned so it is clean, smooth and "wow" on phone portrait, phone landscape and desktop?

**Framed question, advisor responses (anonymized A–E):** see the block below. Mapping: A = Executor, B = Outsider, C = Contrarian, D = Expansionist, E = First Principles.

## Advisor responses
- **Executor (A):** 4-day subtraction. Canvas is the screen; tray = collapsed "Parts" pill opening a sheet; inspector = sheet, Overview + Ports only; no duplicate buttons; guide = one line; header X + title + one button. Zoom: transform during pinch, clamp pan, double-tap fit, auto-fit, spawn at visible centre. One LayoutBuilder branch for landscape/desktop side rail. Dark tokens. Snap animation. Verify on the real iPhone in both orientations.
- **Outsider (B):** Screen has no single purpose; canvas must be ≥60% of height. One contextual bar; rest in a "more" menu; tray as hidden/peek/full sheet with a visible arrow (he asked, do it first); lost-in-space is a bug; landscape = left rail; plain words instead of jargon.
- **Contrarian (C):** "Wow" is a trap; fix his complaints. Three layouts = three bug sets; iPhone web quirks (safe areas, edge-swipe back). Hiding the tray alone moves the problem. Lag is rendering. Arabic/RTL will break tight bars.
- **Expansionist (D):** Same core moves, plus a live AI photoreal preview, light canvas default, WhatsApp share cards.
- **First Principles (E):** Wrong question; the real failure is the part not being reliably visible and large. Full-bleed canvas, overlays default collapsed, one responsive switch.

## Peer reviews (5)
- Strongest: A (3 votes), B (1), C (1).
- Biggest blind spot: D (5 of 5) — scope creep (live AI preview), dodges dark-mode contrast.
- Missed by all: measure the lag on the real device first and set numbers (frame time, canvas ≥60%); thumb reach, 44 pt targets, safe areas, Safari edge-swipe; gesture conflicts between part drag, pan, pinch and the sheet; first-run discoverability of hidden panels; Arabic/RTL in the design itself; state on rotation; one 10-second hero moment.

## Chairman verdict
**Agree:** canvas first and full-bleed; tray becomes a sheet with hidden/peek/full and an arrow; guide becomes one line; delete duplicate buttons and the 5 tabs; "lost in space" is a bug (clamp, double-tap fit, auto-fit, spawn in the visible free area); lag is per-frame redrawing; dark parts need contrast; landscape and desktop = one side-rail breakpoint.
**Clash:** "wow" as new features (D) vs "wow" as smoothness (everyone else) — the council sides with smoothness. Light canvas default (D) vs keep his dark mode with better contrast — keep dark mode.
**Recommendation:** ship A's subtraction plan in B's order, with numeric acceptance tests and thumb/safe-area rules. No live AI preview now.
**First thing:** the zoom fix (cache per zoom step) plus the hideable tray, then bounds/auto-fit.
