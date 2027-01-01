// Screenshot saved pages and list elements that still use Unraid's stock colors. See README.md.
// PLAYWRIGHT=/path/to/node_modules/playwright node capture.mjs --pages Dashboard --themes nord --refs local
import { createRequire } from "node:module";
import { mkdirSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT || "playwright");
const here = dirname(fileURLToPath(import.meta.url));
const args = Object.fromEntries(process.argv.slice(2).join(" ").split("--").filter(Boolean)
  .map((a) => { const [key, ...rest] = a.trim().split(/\s+/); return [key, rest.join(" ") || "yes"]; }));
const list = (value) => value.split(/[\s,]+/);
const pages = args.pages ? list(args.pages)
  : readdirSync(join(here, "../artifacts/unraid/mirror/pages")).map((f) => f.replace(/\.html$/, ""));
const host = args.host || "http://127.0.0.1:8391";
const out = args.out || join(here, "../artifacts/unraid/shots");
mkdirSync(out, { recursive: true });

// Solid grays and Unraid orange that come from the stock palette.
const audit = () => {
  const stock = new Set(["29, 27, 27", "25, 25, 25", "38, 38, 38", "48, 48, 48", "33, 33, 33", "64, 64, 64",
    "43, 43, 43", "28, 27, 27", "0, 0, 0", "255, 140, 47", "241, 90, 44", "242, 242, 242", "255, 255, 255", "72, 109, 186"]);
  const found = {};
  const visit = (root) => {
    for (const el of root.querySelectorAll("*")) {
      if (el.shadowRoot) visit(el.shadowRoot);
      const box = el.getBoundingClientRect();
      if (box.width < 4 || box.height < 4) continue;
      const style = getComputedStyle(el);
      if (style.visibility === "hidden") continue;
      const label = el.localName + (el.id ? `#${el.id}` : "") + [...el.classList].slice(0, 3).map((c) => `.${c}`).join("");
      const text = [...el.childNodes].some((n) => n.nodeType === 3 && n.data.trim());
      const values = { bg: style.backgroundColor, gradient: style.backgroundImage, ...(text && { color: style.color }),
        ...(parseFloat(style.borderTopWidth) && { border: style.borderTopColor }) };
      for (const [kind, value] of Object.entries(values)) {
        for (const [, rgb, alpha] of value.matchAll(/rgba?\((\d+, \d+, \d+)(?:, ([\d.]+))?\)/g)) {
          if (!stock.has(rgb) || (alpha !== undefined && +alpha < 0.9)) continue;
          if (kind === "color" && /^(255|242)/.test(rgb) && rgb !== "255, 140, 47") continue;
          const key = `${kind} ${rgb}`;
          ((found[key] ??= {})[label] ??= 0, found[key][label]++);
        }
      }
    }
  };
  visit(document);
  return found;
};

const jobs = [];
for (const ref of list(args.refs || "local"))
  for (const theme of list(args.themes || "nord"))
    for (const width of list(args.widths || "1900"))
      for (const page of pages) jobs.push({ ref, theme, width: +width, page });

const browser = await chromium.launch();
const report = {};
await Promise.all(Array.from({ length: +(args.jobs || 5) }, async () => {
  for (let job; (job = jobs.shift()); ) {
    const name = [job.page, job.theme, job.width, job.ref.replace(/\W/g, "-")].join("_");
    const tab = await browser.newPage({ viewport: { width: job.width, height: job.width < 800 ? 812 : 1000 } });
    try {
      // --offline skips app icons and other files from outside hosts. Use it for sweeps.
      if (args.offline) await tab.route((url) => url.origin !== new URL(host).origin && url.protocol !== "data:", (route) => route.abort());
      await tab.goto(`${host}/${job.page}?theme=${job.theme}&ref=${job.ref}`, { waitUntil: "load", timeout: 20000 });
      await tab.evaluate(() => document.fonts.ready);
      if (args.hover) await tab.locator(args.hover).first().hover();
      if (args.selector) await tab.locator(args.selector).first().screenshot({ path: join(out, `${name}.png`) });
      else await tab.screenshot({ path: join(out, `${name}.png`), fullPage: !!args.full });
      if (args.audit) report[name] = await tab.evaluate(audit);
    } catch (error) { console.log(name, String(error).split("\n")[0]); }
    await tab.close();
  }
}));
await browser.close();
if (args.audit) {
  writeFileSync(join(out, "audit.json"), JSON.stringify(report, null, 1));
  for (const [name, found] of Object.entries(report)) {
    console.log(`\n## ${name}`);
    for (const [key, els] of Object.entries(found))
      console.log(`${key}: ${Object.entries(els).sort((a, b) => b[1] - a[1]).slice(0, 8).map(([el, n]) => `${el} x${n}`).join(", ")}`);
  }
}
