// For ~/.claude/skills/test-every-feature/press.js: opens the demo app and turns on Flutter's accessibility tree,
// where the buttons drawn on the canvas can be found.
module.exports = async (page, context, url) => {
  await page.goto(url);
  await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 30000 });
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder').click());
  await page.waitForSelector('flt-semantics[role="button"], [flt-tappable]', { state: 'attached', timeout: 15000 });
};
