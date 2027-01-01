// For ~/.claude/skills/test-every-feature/press.js: opens the demo app and turns on Flutter's accessibility tree,
// where the buttons drawn on the canvas can be found. Flutter numbers them anew each time, so each gets its words as name.
module.exports = async (page, context, url) => {
  await page.addInitScript(() => setInterval(() => {
    for (const e of document.querySelectorAll('[flt-tappable], flt-semantics[role="button"], flt-semantics input, flt-semantics textarea')) {
      const says = (e.getAttribute('aria-label') || e.innerText || e.tagName).trim().replace(/\s+/g, ' ').slice(0, 40);
      if (e.dataset.testid !== says) e.dataset.testid = says;
    }
  }, 100));
  await page.goto(url);
  await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 40000 });
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder').click());
  await page.waitForSelector('[data-testid="Workshop"]', { state: 'attached', timeout: 30000 });
};
