// Écran « Mémoire » : jauges du budget, tableau des faits, tiroir d'édition.
import { banner, box, button, casqTag, el, empty, field, table, tag } from "./dom.ts";
import { drawer, refusalBox, type Editing } from "./editor.ts";
import { casqLabel, issues } from "./screens.ts";
import {
  concerns, factDraft, factState, gaugeState, shortDate, validName,
  type FactDraft, type FaitDetail, type FaitRow, type Issue, type Jauge, type Memoire,
  pl,
} from "./lib.ts";

export interface MemoireData { liste: Memoire; problemes: Issue[]; detail: FaitDetail | null }
export interface MemoireActions {
  search(q: string): void;
  view(v: string): void;
  open(path: string): void;
  create(): void;
  close(): void;
  redraw(): void;
  reload(): void;
  save(path: string, d: FactDraft): void;
  archive(path: string, base: string): void;
}
export interface MemoireView { names: string[]; q: string; vue: string; creating: boolean; ro: boolean }

const nf = (n: number): string => new Intl.NumberFormat("fr-FR").format(n);
const SVG = "http://www.w3.org/2000/svg";

function arc(cls: string, dash = ""): SVGPathElement {
  const p = document.createElementNS(SVG, "path");
  p.setAttribute("d", "M10 62 A50 50 0 0 1 110 62");
  p.setAttribute("fill", "none");
  p.setAttribute("stroke-width", "10");
  p.setAttribute("stroke-linecap", "round");
  p.setAttribute("class", cls);
  if (dash) p.setAttribute("stroke-dasharray", dash);
  return p;
}

function gauge(budget: number, g: Jauge, names: string[]): HTMLElement {
  const st = gaugeState(g.total, budget, g.warning);
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 120 70");
  svg.setAttribute("width", "96");
  svg.setAttribute("height", "58");
  svg.setAttribute("role", "img");
  svg.setAttribute("aria-label", g.name + " : " + st.pct + " % du budget");
  svg.append(arc("track"), arc("fill " + st.tone, ((Math.min(st.pct, 100) / 100) * 157.08).toFixed(1) + " 157.08"));
  const text = box("", el("div", casqLabel(names, g.name), "eyebrow"), el("div", st.pct + " %", "figure"),
    el("div", nf(g.total) + " / " + nf(budget), "mono small"), el("div", st.label, "small muted"));
  const c = box("card gauge");
  c.append(svg, text);
  c.title = pl(g.facts, "fait épinglé", "faits épinglés") + ", " + pl(g.indexed, "indexé", "indexés");
  return c;
}

function overBudget(budget: number, g: Jauge, v: MemoireView, a: MemoireActions): HTMLElement {
  return banner("bad", g.name + " n'est plus chargée dans les sessions",
    nf(g.total) + " caractères pour " + nf(budget) + " permis. Consolider ou archiver environ " + nf(g.total - budget) + " caractères.",
    [button("Voir les faits proches", () => a.view("proches"), v.vue === "proches", "primary"),
      button("Voir les plus anciens", () => a.view("anciens"), v.vue === "anciens")]);
}

function rowsFor(m: MemoireData, vue: string): FaitRow[] {
  if (vue === "anciens") return [...m.liste.faits].sort((a, b) => a.date.localeCompare(b.date));
  if (vue === "recents") return [...m.liste.faits].sort((a, b) => b.date.localeCompare(a.date));
  if (vue === "casquette") return [...m.liste.faits].sort((a, b) => a.casquette.localeCompare(b.casquette) || b.date.localeCompare(a.date));
  // Les épinglés sont ce qui consomme le budget : les plus longs d'abord
  if (vue === "epingles") return m.liste.faits.filter((f) => f.epingle).sort((a, b) => b.caracteres - a.caracteres);
  if (vue === "proches") {
    const near = m.problemes.filter((i) => i.fichier.includes(" et "));
    return m.liste.faits.filter((f) => near.some((i) => concerns(i, f.path)));
  }
  return m.liste.faits;
}

export function memoire(m: MemoireData, v: MemoireView, e: Editing, a: MemoireActions): HTMLElement {
  const page = box("page");
  const gauges = box("row");
  for (const g of m.liste.jauges) gauges.append(gauge(m.liste.budget, g, v.names));
  page.append(gauges);
  for (const g of m.liste.jauges) if (g.total > m.liste.budget) page.append(overBudget(m.liste.budget, g, v, a));

  const form = el("form");
  form.setAttribute("role", "search");
  form.addEventListener("submit", (ev) => ev.preventDefault());
  const inp = el("input");
  inp.type = "search"; inp.value = v.q; inp.maxLength = 100; inp.placeholder = "Rechercher un fait";
  inp.setAttribute("aria-label", "Rechercher un fait");
  inp.addEventListener("input", () => a.search(inp.value));
  form.append(inp);
  page.append(box("toolbar", form, sortChoice(v, a), button("Nouveau fait", () => a.create(), v.ro, "primary")));
  if (v.vue === "proches") page.append(box("line", el("span", "Faits proches les uns des autres.", "muted"),
    button("Tout afficher", () => a.view(""), false, "link")));

  const facts = rowsFor(m, v.vue);
  if (!facts.length) page.append(empty(v.q || v.vue ? "Aucun fait ne correspond." : "Aucun fait dans cette casquette."));
  else page.append(table("Faits de la mémoire", ["Fait", "Casquette", "Date", "Épinglé", "État"], facts.map((f) => {
    const open = button(f.masque.length ? f.id : f.resume || f.id, () => a.open(f.path), false, "row-link");
    const pin = f.epingle ? box("", el("div", f.bloc || "épinglé"), el("div", nf(f.caracteres) + " car.", "mono small muted")) : el("span", "—", "muted");
    return [box("", open, el("div", f.id + ".md", "mono small muted")), casqTag(v.names, f.casquette), shortDate(f.date), pin, box("line tight", tag(factState(f, m.problemes)))];
  }), facts.findIndex((f) => f.path === m.detail?.path)));
  return page;
}

// Ordre et filtre du tableau (#239) : par défaut, récents, casquette, épinglés seulement, anciens
function sortChoice(v: MemoireView, a: MemoireActions): HTMLElement {
  const s = el("select");
  for (const [val, label] of [["", "Ordre du dépôt"], ["recents", "Plus récents d’abord"], ["anciens", "Plus anciens d’abord"],
    ["casquette", "Par casquette"], ["epingles", "Épinglés seulement (les plus longs d’abord)"]] as Array<[string, string]>) {
    const o = el("option", label); o.value = val; o.selected = v.vue === val; s.append(o);
  }
  s.setAttribute("aria-label", "Ordre des faits");
  s.addEventListener("change", () => a.view(s.value));
  return s;
}

function textInput(value: string, max: number): HTMLInputElement {
  const i = el("input");
  i.type = "text"; i.value = value; i.maxLength = max;
  return i;
}

export function factDrawer(m: MemoireData, v: MemoireView, e: Editing, a: MemoireActions): HTMLElement | null {
  const d = m.detail;
  if (!d && !v.creating) return null;
  const path = d?.path ?? "";
  const panel = drawer(d ? "Édition" : "Nouveau fait", path || "memoire/…", a.close);
  if (d?.masque.length) {
    panel.append(banner("bad", "Contenu masqué", "Le contrôle de sécurité a trouvé un problème. Corrige le fichier dans le dépôt.", [], d.masque));
    return panel;
  }
  const draft = e.facts[path] ?? factDraft(d, v.names.includes(m.liste.jauges[0]?.name) && m.liste.jauges.length === 1 ? m.liste.jauges[0].name : "");
  const sel = el("select");
  for (const k of d && !v.names.includes(d.casquette) ? [...v.names, d.casquette] : v.names) sel.append(new Option(casqLabel(v.names, k), k));
  sel.value = draft.casquette;
  const name = textInput(draft.nom, 60);
  const area = el("textarea");
  area.value = draft.texte; area.rows = 6;
  const resume = textInput(draft.resume, 200);
  resume.placeholder = "Sinon, la première ligne du texte";
  const pinned = el("input");
  pinned.type = "checkbox"; pinned.checked = draft.epingle;
  const bloc = el("select");
  bloc.append(new Option("Notes (environnement, pièges)", "notes"), new Option("Profil (préférences)", "profil"));
  bloc.value = draft.bloc;

  const current = (): FactDraft => ({ base: draft.base, casquette: sel.value, nom: name.value, texte: area.value, resume: resume.value, epingle: pinned.checked, bloc: bloc.value });
  const ready = (x: FactDraft): boolean => !v.ro && x.texte.trim() !== "" && (!!d || validName(x.nom));
  const save = button("Enregistrer", () => a.save(path, current()), !ready(draft), "primary");
  const keep = (): void => { const x = current(); e.facts[path] = x; save.disabled = !ready(x); };
  for (const c of [sel, name, area, resume, pinned, bloc]) c.addEventListener("input", keep);
  for (const c of [sel, pinned, bloc]) c.addEventListener("change", keep);

  // La saisie portait sur une autre version du fichier : rien n'est écrasé sans le dire
  if (d && e.facts[path] && draft.base !== d.base) {
    panel.append(banner("warn", "Le fichier a changé depuis ta saisie", "Version actuelle : " + d.texte,
      [button("Reprendre la version du dépôt", () => { delete e.facts[path]; e.refusal = null; a.redraw(); }),
        button("Garder mon texte", () => { e.facts[path] = { ...current(), base: d.base }; e.refusal = null; a.redraw(); })]));
  }
  if (e.refusal) panel.append(refusalBox(e.refusal, draft.texte, () => a.save(path, current()), a.reload,
    () => { e.refusal = null; a.redraw(); }));

  panel.append(field("Casquette", sel));
  if (!d) panel.append(field("Nom du fait (minuscules, chiffres et tirets)", name));
  const check = el("label", "", "check");
  check.append(pinned, el("span", "Épinglé : chargé à chaque session"));
  panel.append(field("Texte du fait", area), field("Résumé (une ligne)", resume), check, field("Bloc", bloc));
  if (d && d.problemes.length) panel.append(issues(d.problemes, ""));

  const actions = box("line", save);
  if (d) {
    if (e.confirm === "archive:" + path) {
      actions.append(button("Confirmer l'archivage", () => a.archive(path, d.base), v.ro, "danger"),
        button("Annuler", () => { e.confirm = ""; a.redraw(); }));
    } else actions.append(button("Archiver", () => { e.confirm = "archive:" + path; a.redraw(); }, v.ro));
  }
  panel.append(actions);
  const note = el("p", "Enregistrer = un commit direct sur la branche principale, après contrôle des secrets, consignes cachées et caractères invisibles.", "small muted");
  if (d) note.append(" Base : ", el("code", draft.base.slice(0, 7)), ".");
  panel.append(note);
  return panel;
}
