// Save the current webGUI page through dev/unraid/serve.py. See README.md.
// It changes nothing in Unraid. It fetches the files the page uses and posts copies to the local server.
async function tpSnapshot(name, doc = document, host = "http://127.0.0.1:8391") {
  const origin = location.origin;
  const assets = new Set();
  const failed = [];
  const post = (path, body) =>
    fetch(`${host}/save?path=${encodeURIComponent(path)}`, { method: "POST", body });
  const local = (url, base = doc.baseURI) => {
    try {
      const u = new URL(url, base);
      if (u.origin !== origin) return url;
      assets.add(u.pathname);
      return u.pathname;
    } catch { return url; }
  };
  const fixCss = (css, base) =>
    css.replace(/url\(\s*(['"]?)(?!data:|#)([^'")]+)\1\s*\)/g, (_, q, u) => `url("${local(u, base)}")`);
  const esc = (s) => s.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
  const escText = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const voids = /^(area|base|br|col|embed|hr|img|input|link|meta|source|track|wbr)$/;

  const walk = (node) => {
    if (node.nodeType === 3) return escText(node.data);
    if (node.nodeType !== 1) return "";
    const tag = node.localName;
    if (tag === "input" && /csrf/i.test(node.name)) return "";
    if (tag === "script" || tag === "noscript" || tag === "iframe") return "";
    if (tag === "canvas") {
      let src = ""; try { src = node.toDataURL(); } catch {}
      return `<img class="${esc(node.className)}" style="${esc(node.style.cssText)}" src="${src}">`;
    }
    if (tag === "style") {
      // Rules added with insertRule() are missing from textContent.
      let css = node.textContent;
      if (!css.trim() && node.sheet) css = [...node.sheet.cssRules].map((r) => r.cssText).join("\n");
      return `<style id="${esc(node.id)}">${fixCss(css, doc.baseURI)}</style>`;
    }
    let attrs = "";
    for (const a of node.attributes) {
      if (/^on/i.test(a.name) || a.name === "srcset") continue;
      // The header keeps the session token and the license key in its "server" attribute.
      if (/csrf|keyfile/i.test(a.value)) continue;
      let v = a.value;
      if (a.name === "src" || (tag === "link" && a.name === "href") || (tag !== "a" && /href$/.test(a.name) && !v.startsWith("#"))) v = local(v);
      if (a.name === "style") v = fixCss(v, doc.baseURI);
      if (/^(value|checked|selected)$/.test(a.name) && /^(input|option)$/.test(tag)) continue;
      attrs += ` ${a.name}="${esc(v)}"`;
    }
    if (tag === "input") attrs += (node.type === "password" ? "" : ` value="${esc(node.value)}"`) + (node.checked ? " checked" : "");
    if (tag === "option" && node.selected) attrs += " selected";
    if (voids.test(tag)) return `<${tag}${attrs}>`;
    let shadow = "";
    if (node.shadowRoot) {
      const adopted = node.shadowRoot.adoptedStyleSheets
        .map((s) => `<style>${fixCss([...s.cssRules].map((r) => r.cssText).join("\n"), doc.baseURI)}</style>`).join("");
      shadow = `<template shadowrootmode="open">${adopted}${[...node.shadowRoot.childNodes].map(walk).join("")}</template>`;
    }
    const kids = tag === "textarea" ? escText(node.value) : [...node.childNodes].map(walk).join("");
    return `<${tag}${attrs}>${shadow}${kids}</${tag}>`;
  };

  const html = "<!DOCTYPE html>\n" + walk(doc.documentElement);
  const done = (window.tpSavedAssets ??= new Set()); // shared, so later pages skip common files
  for (let pass = 0; pass < 4; pass++) {
    const todo = [...assets].filter((p) => !done.has(p));
    await Promise.all(todo.map(async (p) => {
      done.add(p);
      if (/unraid\.themer\/custom\.css$/.test(p)) return;
      const r = await fetch(p);
      if (!r.ok || (r.headers.get("content-type") || "").includes("text/html")) return failed.push(p);
      if (p.endsWith(".css")) await post(p, fixCss(await r.text(), new URL(p, origin).href));
      else await post(p, await r.arrayBuffer()); // no Content-Type, so no CORS preflight
    }));
  }
  await post(`/pages/${name}.html`, html);
  return { name, bytes: html.length, assets: done.size, failed };
}

// Load a page in a same-origin frame, wait for its AJAX content, then save it.
async function tpSnapshotPage(name, path, { wait = 6000, width = 1900, height = 1000, before } = {}) {
  const frame = document.createElement("iframe");
  frame.style.cssText = `position:fixed;left:0;top:0;width:${width}px;height:${height}px;z-index:-1`;
  frame.src = path;
  document.body.append(frame);
  await new Promise((done) => (frame.onload = done));
  await new Promise((done) => setTimeout(done, wait));
  if (before) { await before(frame.contentWindow); await new Promise((done) => setTimeout(done, 2500)); }
  const result = await tpSnapshot(name, frame.contentDocument);
  frame.remove();
  return result;
}
// Save several pages, four at a time. Progress is in window.tpProgress.
async function tpSnapshotAll(pages, options = {}) {
  window.tpProgress = { left: pages.length, done: [] };
  const queue = [...pages];
  await Promise.all(Array.from({ length: 4 }, async () => {
    for (let next; (next = queue.shift()); window.tpProgress.left--) {
      const [name, path, extra] = next;
      const result = await tpSnapshotPage(name, path, { ...options, ...extra }).catch((e) => `${name}: ${e}`);
      window.tpProgress.done.push(result);
    }
  }));
}
Object.assign(window, { tpSnapshot, tpSnapshotPage, tpSnapshotAll });
