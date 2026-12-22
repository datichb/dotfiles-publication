// Construction du DOM. Tout texte venu du serveur ou du dépôt passe par textContent :
// jamais de HTML construit à partir du contenu (il n'est pas fiable). Aucun style en ligne (CSP).
import { casqClass, symbolFor, type Badge, type Tag } from "./lib.ts";

export function el<K extends keyof HTMLElementTagNameMap>(tag: K, text = "", cls = ""): HTMLElementTagNameMap[K] {
  const e = document.createElement(tag);
  if (text) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}

export function box(cls: string, ...children: Array<Node | string>): HTMLElement {
  const e = el("div", "", cls);
  e.append(...children);
  return e;
}

export function button(text: string, onClick: () => void, disabled = false, cls = ""): HTMLButtonElement {
  const b = el("button", text, cls);
  b.type = "button";
  b.disabled = disabled;
  b.addEventListener("click", onClick);
  return b;
}

// Un bouton désactivé dit pourquoi, à côté, et aux lecteurs d'écran (aria-describedby)
let whyCount = 0;
export function explained(b: HTMLButtonElement, reason: string): HTMLElement {
  if (!b.disabled || !reason) return b;
  const w = el("span", reason, "why");
  w.id = "why-" + String(++whyCount);
  b.setAttribute("aria-describedby", w.id);
  return box("explained", b, w);
}

// Un voyant : un point et un texte (la couleur ne porte jamais seule le sens)
export function badge(b: Badge): HTMLElement {
  const e = el("span", b.label, "light " + b.tone);
  e.setAttribute("role", "status");
  return e;
}

export function tag(t: Tag): HTMLElement {
  return el("span", t.label, "tag " + t.tone);
}

export function casqTag(names: string[], name: string): HTMLElement {
  const e = el("span", "", "tag " + casqClass(name));
  const s = el("span", symbolFor(names, name), "symbol");
  s.setAttribute("aria-hidden", "true");
  e.append(s, name);
  return e;
}

export function banner(tone: "ok" | "warn" | "bad" | "muted", title: string, text: string, actions: HTMLElement[] = [], details: string[] = []): HTMLElement {
  const e = box("alert " + tone, el("strong", title));
  e.setAttribute("role", tone === "ok" ? "status" : "alert");
  if (text) e.append(el("p", text));
  if (details.length) e.append(list(details));
  if (actions.length) e.append(box("line", ...actions));
  return e;
}

export function list(items: string[]): HTMLElement {
  const ul = el("ul");
  for (const i of items) ul.append(el("li", i));
  return ul;
}

export function card(title: string | Node, rows: Array<[string, string]>): HTMLElement {
  const c = el("section", "", "card");
  const h = el("h2");
  h.append(title);
  c.append(h);
  const dl = el("dl");
  for (const [k, v] of rows) dl.append(el("dt", k), el("dd", v));
  c.append(dl);
  return c;
}

export function table(caption: string, heads: string[], rows: Array<Array<string | Node>>, selected = -1): HTMLElement {
  const t = el("table");
  t.append(el("caption", caption, "sr-only"));
  const tr = el("tr");
  for (const h of heads) { const th = el("th", h); th.scope = "col"; tr.append(th); }
  const thead = el("thead");
  thead.append(tr);
  t.append(thead);
  const body = el("tbody");
  rows.forEach((r, n) => {
    const row = el("tr", "", n === selected ? "selected" : "");
    r.forEach((c, i) => {
      const cell = el(i === 0 ? "th" : "td");
      if (i === 0) cell.setAttribute("scope", "row");
      cell.append(c);
      row.append(cell);
    });
    body.append(row);
  });
  t.append(body);
  return box("scroll", t);
}

export function empty(text: string): HTMLElement {
  return el("p", text, "muted empty");
}

export function field(label: string, control: HTMLElement): HTMLElement {
  const lab = el("label", "", "field");
  lab.append(el("span", label), control);
  return lab;
}
