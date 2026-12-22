// Écran « Accueil » : des tuiles (à relire, budgets, dépôt, skills, connecteurs et casquettes, activité)
// et le détail du contrôle. Tout texte vient du serveur ou du dépôt : textContent seulement (voir dom.ts).
import { badge, banner, box, casqTag, el, empty, tag } from "./dom.ts";
import { issues } from "./screens.ts";
import {
  freshnessBadge, gaugeState, shortDate, syncBadge,
  type Activite, type Alertes, type Jauge, type Mac, type Memoire, type Relire, type SkillRow, type Skills, type Status,
  macSummary, pl,
} from "./lib.ts";

// Une donnée qui n'a pas pu être lue vaut null : sa tuile le dit, les autres restent.
export interface AccueilData { relire: Relire | null; memoire: Memoire | null; skills: Skills | null; activite: Activite | null; mac: Mac | null }

const SVG = "http://www.w3.org/2000/svg";
const nf = (n: number): string => new Intl.NumberFormat("fr-FR").format(n);
const MAX_ENTRIES = 3;

// Une tuile : étiquette mono, contenu, taille dans la grille (t3, t4, t5, t7…)
function tile(size: string, label: string, ...children: Array<Node | string>): HTMLElement {
  const c = el("section", "", "card tile " + size);
  c.append(el("h2", label, "eyebrow"), ...children);
  return c;
}

function pending(text: string): HTMLElement { return el("p", text, "muted"); }

// Un lien dans l'interface : une adresse de la page, jamais un script
function pill(label: string, hash: string, primary = false): HTMLAnchorElement {
  const a = el("a", label, "pill" + (primary ? " primary" : ""));
  a.href = hash;
  return a;
}

function ring(pct: number, tone: string, label: string): SVGSVGElement {
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 44 44"); svg.setAttribute("width", "44"); svg.setAttribute("height", "44");
  svg.setAttribute("role", "img"); svg.setAttribute("aria-label", label); svg.setAttribute("class", "ring");
  const c = 2 * Math.PI * 17;
  for (const [cls, dash] of [["track", ""], ["fill " + tone, ((Math.min(pct, 100) / 100) * c).toFixed(1) + " " + c.toFixed(1)]]) {
    const k = document.createElementNS(SVG, "circle");
    k.setAttribute("cx", "22"); k.setAttribute("cy", "22"); k.setAttribute("r", "17");
    k.setAttribute("fill", "none"); k.setAttribute("stroke-width", "5"); k.setAttribute("stroke-linecap", "round");
    k.setAttribute("transform", "rotate(-90 22 22)"); k.setAttribute("class", cls);
    if (dash) k.setAttribute("stroke-dasharray", dash);
    svg.append(k);
  }
  return svg;
}

function entries(items: HTMLElement[]): HTMLElement {
  const ul = el("ul", "", "entries");
  for (const i of items) { const li = el("li", "", "entry"); li.append(i); ul.append(li); }
  return ul;
}

function relireTile(r: Relire | null, names: string[]): HTMLElement {
  if (!r) return tile("t5", "À relire", pending("Indisponible pour le moment."));
  const n = r.branches.length + r.inbox.length;
  if (!n) {
    return tile("t5", "À relire", box("big", el("div", "✓", "figure")), el("p", "Tout est relu : rien n'attend ta décision."), pill("Ouvrir la relecture", "#/relire"));
  }
  const rows = r.branches.slice(0, MAX_ENTRIES).map((b) => {
    const a = el("a", b.name, "mono entrylink");
    a.href = "#/relire?branche=" + encodeURIComponent(b.name);
    return box("line spread", a, box("line tight", ...b.casquettes.map((c) => casqTag(names, c)), el("span", shortDate(b.date), "small muted")));
  });
  const sub = pl(r.branches.length, "revue", "revues") + " · " + pl(r.inbox.length, "note", "notes") + " à trier";
  return tile("t5", "À relire",
    box("big", el("div", String(n), "figure"), box("", el("div", n > 1 ? "propositions en attente" : "proposition en attente"), el("div", sub, "small muted"))),
    rows.length ? entries(rows) : empty("Que des notes dans l'inbox."),
    pill("Ouvrir la relecture", "#/relire", true));
}

function budgetsTile(m: Memoire | null, names: string[]): HTMLElement {
  if (!m) return tile("t4", "Budgets de mémoire", pending("Indisponible pour le moment."));
  if (!m.jauges.length) return tile("t4", "Budgets de mémoire", empty("Aucune casquette."));
  const rows = m.jauges.map((g: Jauge) => {
    const st = gaugeState(g.total, m.budget, g.warning);
    return box("line spread",
      box("line", ring(st.pct, st.tone, g.name + " : " + st.pct + " % du budget"), box("", casqTag(names, g.name), el("div", st.pct + " % · " + nf(g.total) + " / " + nf(m.budget), "mono small"))),
      el("span", st.pct + " %", "pct " + st.tone));
  });
  return tile("t4", "Budgets de mémoire", entries(rows), pill("Voir la mémoire", "#/memoire"));
}

function depotTile(s: Status, alertes: Alertes | null): HTMLElement {
  const r = s.repo;
  const dl = el("dl");
  const rows: Array<[string, string]> = [
    ["Branche", (r.branch || "—") + (r.head ? " · " + r.head : "")],
    ["Modifs locales", String(r.dirty ?? 0)],
    ["À pousser / récupérer", (r.ahead ?? 0) + " / " + (r.behind ?? 0)],
    ["Dernière synchro", s.sync.last_refresh ? shortDate(s.sync.last_refresh) : "jamais"],
  ];
  for (const [k, v] of rows) dl.append(el("dt", k), el("dd", v));
  const lint = alertes ? pl(alertes.erreurs, "erreur", "erreurs") + ", " + pl(alertes.alertes, "alerte", "alertes") : "Contrôle indisponible";
  return tile("t3", "Dépôt de contexte", badge(syncBadge(s)), dl, el("p", lint, alertes && (alertes.erreurs || alertes.alertes) ? "" : "muted"));
}

function watched(skills: Skills): SkillRow[] {
  return skills.skills.filter((k) => !k.venue_du_projet && (k.etat === "a_surveiller" || k.etat === "a_archiver"));
}

function skillsTile(sk: Skills | null): HTMLElement {
  if (!sk) return tile("t4", "Skills", pending("Indisponible pour le moment."));
  const w = watched(sk);
  const items = w.slice(0, MAX_ENTRIES + 1).map((k) => {
    const a = el("a", k.name, "mono entrylink");
    a.href = "#/skills?skill=" + encodeURIComponent(k.name) + "&portee=" + encodeURIComponent(k.portee);
    return box("line spread", a, tag(freshnessBadge(k)));
  });
  const pinned = sk.skills.filter((k) => k.epingle).length;
  const sub = w.length ? w.length + " à surveiller ou à archiver" : "Aucune ne demande ton attention";
  return tile("t4", "Skills",
    box("big", el("div", String(sk.skills.length), "figure"), box("", el("div", sk.skills.length > 1 ? "skills dans le dépôt" : "skill dans le dépôt"), el("div", sub + (pinned ? " · " + pl(pinned, "épinglée", "épinglées") : ""), "small muted"))),
    items.length ? entries(items) : empty("Rien à signaler."),
    pill("Voir les skills", "#/skills"));
}

function accesTile(s: Status, names: string[]): HTMLElement {
  const c = s.content;
  const n = c?.connecteurs;
  return tile("t4", "Connecteurs et casquettes",
    box("big", el("div", n === undefined ? "—" : String(n), "figure"), box("", el("div", n === 1 ? "connecteur déclaré" : "connecteurs déclarés"), el("div", "Modifiables ici", "small muted"))),
    box("line tight", ...names.map((x) => casqTag(names, x))),
    box("line", pill("Voir les connecteurs", "#/connecteurs"), pill("Voir les casquettes", "#/casquettes")));
}

const MAX_ACTIVITY = 5;

// Les derniers commits du clone : le sujet d'abord (texte du dépôt, jamais du HTML), puis sha, auteur et date
function activiteTile(a: Activite | null): HTMLElement {
  if (!a) return tile("t4", "Activité récente", pending("Indisponible pour le moment."));
  if (!a.commits.length) return tile("t4", "Activité récente", empty("Aucun commit dans le dépôt."));
  const rows = a.commits.slice(0, MAX_ACTIVITY).map((c) =>
    box("commit", el("div", c.sujet, "subject"),
      box("line tight small muted", el("span", c.sha, "mono"), el("span", c.auteur), el("span", shortDate(c.date)))));
  return tile("t4", "Activité récente", entries(rows));
}

// L'état du Mac, en lecture seule (#225) : rien ne s'y fait d'ici, la tuile dit quelle commande lancer
function macTile(m: Mac | null): HTMLElement | null {
  if (!m || (!m.disponible && m.raison === "service")) return null;
  if (!m.disponible) return tile("t3", "Ce Mac", pending("État pas encore calculé."), el("p", "Dans un terminal : dotfiles status", "small mono"));
  const r = macSummary(m, Date.now() / 1000);
  const rows = r.lignes.slice(0, 5).map((l) => box("line spread", el("span", l.text), tag({ label: l.tone === "bad" ? "à traiter" : l.tone === "warn" ? "à regarder" : "info", tone: l.tone })));
  return tile("t3", "Ce Mac", badge(r.badge), el("p", r.age, "small muted"),
    rows.length ? entries(rows) : empty("Rien ne s'écarte de ta config."),
    el("p", rows.length ? "Dans un terminal : dotfiles status, puis dotfiles clean" : "Le détail : dotfiles status", "small mono"));
}

export function accueil(s: Status, alertes: Alertes | null, d: AccueilData | null, names: string[]): HTMLElement {
  const page = box("page");
  if (s.sync.error) page.append(banner("warn", "Synchronisation", s.sync.error));
  if (!d) {
    page.append(box("tiles", depotTile(s, alertes), tile("t9", "À relire, budgets, skills", pending("Chargement…"))));
  } else {
    const mac = macTile(d.mac);
    page.append(box("tiles", relireTile(d.relire, names), budgetsTile(d.memoire, names), depotTile(s, alertes), ...(mac ? [mac] : []), skillsTile(d.skills), accesTile(s, names), activiteTile(d.activite)));
  }
  if (alertes && alertes.problemes.length) {
    const al = el("section", "", "card");
    al.append(el("h2", "Alertes du contrôle", "eyebrow"), issues(alertes.problemes, "Rien à signaler."));
    page.append(al);
  }
  for (const w of s.warnings) page.append(el("p", w, "muted"));
  return page;
}
