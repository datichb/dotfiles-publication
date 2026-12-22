// Interface du cockpit : jeton, navigation, filtre de casquette, chargement des écrans, écritures.
import { installKeyboard, showPalette, type Destination } from "./clavier.ts";
import { ApiError, getStatus, read, refresh, write } from "./api.ts";
import { badge, banner, box, button, el } from "./dom.ts";
import * as accueil from "./accueil.ts";
import * as memoire from "./memoire.ts";
import * as skills from "./skills.ts";
import * as relire from "./relire.ts";
import * as decl from "./declarations.ts";
import type { Editing } from "./editor.ts";
import {
  SECTIONS, changedEdits, linesOf, pairsOf, skillKey, type NonGeree, describeError, hashParam, readOnly, routeFromHash, symbolFor, casqClass, syncBadge, tokenFromHash,
  relireFor, setIdentities, type Activite, type Alertes, type Badge, type Mac, type CasquetteRow, type FaitDetail, type Memoire, type Proposition, type Relire,
  type Ecart, type SkillDetail, type Skills, type Status, type CasquettesData, type ConnecteursData,
  pl,
} from "./lib.ts";

const KEY = "cockpit.token";
const CASQ_KEY = "cockpit.casquette";
const THEME_KEY = "cockpit.theme";
type Theme = "clair" | "sombre" | "auto"; // auto : le thème du système (attribut data-theme absent)
let token: string | null = null;
let status: Status | null = null;
let alertes: Alertes | null = null;
let casquettes: CasquetteRow[] = [];
let casq = ""; // filtre global : "" = toutes les casquettes
let search = "";
let vue = ""; // tri demandé par l'état « budget dépassé »
let message = "";
let data: unknown = null; // données de l'écran courant
let loadedFor = ""; // clé (écran, filtre, recherche) de data
let dataRoute = ""; // écran auquel data appartient
let seq = 0; // une réponse arrivée trop tard est ignorée
let searchTimer = 0;
let shown = ""; // détail dessiné au dernier affichage
// Saisies et résultat d'une écriture : gardés hors du DOM, pour que rien ne se perde à l'affichage
const drafts: relire.Drafts = { edits: {}, shas: {}, notes: {}, confirm: "", editing: "" };
const editing: Editing = { facts: {}, skills: {}, casquettes: {}, connecteurs: {}, refusal: null, confirm: "" };
let notice: { tone: "ok" | "warn" | "bad"; text: string; details: string[] } | null = null;
let busy = false;

const param = (k: string): string => hashParam(location.hash, k);
const detailParam = (): string => ["fait", "nouveau", "branche", "note", "skill", "portee", "projet", "edite"].map((k) => param(k) && k + "=" + param(k)).join("");
const link = (route: string, key = "", value = ""): string => "#/" + route + (key ? "?" + key + "=" + encodeURIComponent(value) : "");

const names = (): string[] => casquettes.map((c) => c.name);
const stored = (k: string): string | null => { try { return sessionStorage.getItem(k); } catch { return null; } };
const store = (k: string, v: string): void => { try { sessionStorage.setItem(k, v); } catch { /* stockage refusé */ } };

// Thème : clair, sombre ou auto. Un attribut sur <html> (jamais de style en ligne : CSP), mémorisé sur ce navigateur.
function readTheme(): Theme {
  try { const v = localStorage.getItem(THEME_KEY); return v === "clair" || v === "sombre" ? v : "auto"; } catch { return "auto"; }
}
function applyTheme(t: Theme): void {
  if (t === "auto") document.documentElement.removeAttribute("data-theme");
  else document.documentElement.setAttribute("data-theme", t);
}
let theme: Theme = readTheme();
applyTheme(theme);
function cycleTheme(): void {
  theme = theme === "clair" ? "sombre" : theme === "sombre" ? "auto" : "clair";
  try { localStorage.setItem(THEME_KEY, theme); } catch { /* stockage refusé : le choix vaut pour cette page */ }
  applyTheme(theme);
  render();
}
const THEME_NAMES: Record<Theme, string> = { clair: "clair", sombre: "sombre", auto: "automatique (celui du système)" };
const NEXT_THEME: Record<Theme, string> = { clair: "sombre", sombre: "automatique", auto: "clair" };

function loadToken(): void {
  const fromUrl = tokenFromHash(location.hash);
  if (fromUrl) {
    token = fromUrl;
    store(KEY, fromUrl);
    // Le jeton ne reste pas dans la barre d'adresse ; l'écran demandé au lancement (dotfiles cockpit relire) s'ouvre
    const ecran = routeFromHash("#/" + hashParam(location.hash.replace(/^#/, "#?"), "ecran"));
    history.replaceState(null, "", "/#/" + (ecran === "accueil" ? "" : ecran));
    return;
  }
  token = stored(KEY);
}

function fail(e: unknown): string {
  return describeError(e instanceof ApiError ? e.code : 0);
}

// Ce que chaque écran demande au serveur (avec le filtre global de casquette).
function request(route: string): (() => Promise<unknown>) | null {
  const t = token as string, f: Record<string, string> = casq ? { casquette: casq } : {};
  switch (route) {
    case "accueil": return async (): Promise<accueil.AccueilData> => {
      // Chaque tuile se lit seule : une lecture refusée n'efface pas les autres
      const [relireListe, memoireListe, skillsListe, activiteListe, macEtat] = await Promise.all([
        read<Relire>(t, "propositions").then((l) => relireFor(l, casq)).catch(() => null),
        read<Memoire>(t, "memoire", { ...f, q: "" }).catch(() => null),
        read<Skills>(t, "skills", f).catch(() => null),
        read<Activite>(t, "activite", { n: "5" }).catch(() => null),
        read<Mac>(t, "mac").catch(() => null),
      ]);
      return { relire: relireListe, memoire: memoireListe, skills: skillsListe, activite: activiteListe, mac: macEtat };
    };
    case "memoire": return async (): Promise<memoire.MemoireData> => {
      const path = param("fait");
      const [liste, detail] = await Promise.all([
        read<Memoire>(t, "memoire", { ...f, q: search }),
        path ? read<FaitDetail>(t, "memoire/fait", { path }) : null,
      ]);
      return { liste, detail, problemes: alertes?.problemes ?? [] };
    };
    case "relire": return async (): Promise<relire.RelireData> => {
      const liste = relireFor(await read<Relire>(t, "propositions"), casq);
      const note = param("note");
      // La première proposition s'ouvre d'elle-même, sauf juste après une décision (pas de double clic)
      const name = param("branche") || (note || notice ? "" : liste.branches[0]?.name ?? "");
      const detail = name ? await read<Proposition>(t, "propositions/branche", { name }) : null;
      return { liste, detail, note };
    };
    case "skills": return async (): Promise<skills.SkillsData> => {
      const name = param("skill"), projet = param("projet");
      const [liste, detail, ng, ecart] = await Promise.all([
        read<Skills>(t, "skills", projet ? { ...f, projet } : f),
        name ? read<SkillDetail>(t, "skills/skill", { name, portee: param("portee") }) : null,
        projet ? null : read<{ skills: NonGeree[] }>(t, "skills/non-gerees"),
        name ? read<Ecart>(t, "skills/ecart", { name, portee: param("portee") }).catch(() => null) : null, // 404 : pas une skill adoptée d'un projet
      ]);
      return { liste, detail, projet, nongerees: ng?.skills ?? [], ecart };
    };
    case "connecteurs": return () => read<ConnecteursData>(t, "connecteurs", f);
    case "casquettes": return async () => {
      const d = await read<CasquettesData>(t, "casquettes");
      return casq ? { ...d, casquettes: d.casquettes.filter((c) => c.name === casq) } : d;
    };
    default: return null;
  }
}

async function load(): Promise<void> {
  const route = routeFromHash(location.hash);
  const key = [route, casq, search, detailParam()].join("|");
  // Toute réponse encore attendue est périmée, même si cet écran est déjà chargé : sinon celle d'un écran
  // quitté entre-temps (aller-retour rapide) remplacerait les données de celui-ci (#290)
  const mine = ++seq;
  if (key === loadedFor && dataRoute === route && data !== null) { render(); return; }
  const call = request(route);
  if (!call) { data = null; dataRoute = route; loadedFor = key; message = ""; render(); return; }
  // Même écran (recherche, filtre, détail) : l'ancien contenu reste affiché le temps de la réponse ;
  // un autre écran l'efface, et ce qu'on avait chargé ne vaut plus
  if (dataRoute !== route) { data = null; loadedFor = ""; render(); }
  try {
    const d = await call();
    if (mine !== seq) return;
    data = d; dataRoute = route; loadedFor = key; message = "";
    const p = route === "relire" ? (d as relire.RelireData).detail : null;
    if (p) keepDrafts(p);
  } catch (e) {
    if (mine !== seq) return;
    data = null; dataRoute = ""; loadedFor = "";
    message = fail(e);
  }
  render();
}

// Les corrections en cours valent pour le commit lu : une branche qui a bougé les périme
function keepDrafts(p: Proposition): void {
  if (drafts.shas[p.name] && drafts.shas[p.name] !== p.sha) {
    delete drafts.edits[p.name];
    notice = { tone: "warn", text: "La branche a changé : tes corrections précédentes ont été abandonnées.", details: [] };
  }
  drafts.shas[p.name] = p.sha;
}

async function reloadState(): Promise<void> {
  try { status = await getStatus(token as string); } catch { /* le voyant reste tel quel */ }
  alertes = await read<Alertes>(token as string, "alertes").catch(() => null);
  casquettes = await fetchCasquettes().catch(() => casquettes); // une casquette ajoutée ou retirée change le filtre
  if (casq && !names().includes(casq)) casq = "";
}

// Une écriture : au succès, l'écran est relu ; au refus, l'écran et les saisies restent
async function send(resource: string, body: unknown, done: (commit: string) => string, after: (path: string) => void, inDrawer = false): Promise<void> {
  if (busy) return;
  busy = true; drafts.confirm = ""; editing.confirm = ""; notice = null; editing.refusal = null; render();
  try {
    const r = await write(token as string, resource, body);
    notice = { tone: "ok", text: done(r.commit), details: [] };
    loadedFor = "";
    after(r.path);
  } catch (e) {
    const err = e instanceof ApiError ? e : new ApiError(0);
    const refusal = { key: err.key, text: err.key ? err.message : describeError(err.code), details: err.details };
    if (inDrawer) editing.refusal = refusal;
    else notice = { tone: "bad", text: refusal.text, details: refusal.details };
  }
  await reloadState();
  busy = false;
  await load();
}

function go(hash: string): void {
  if (location.hash === hash) void load();
  else location.hash = hash;
}
// Après une écriture : changer d'adresse sans passer par hashchange, qui effacerait le message
const moveTo = (hash: string): void => history.replaceState(null, "", "/" + hash);

const relireActions: relire.Actions = {
  open: (name) => go(link("relire", "branche", name)),
  openNote: (path) => go(link("relire", "note", path)),
  reload: () => void onRefresh(),
  redraw: () => render(),
  accept: (p) => void send("propositions/accepter", { name: p.name, sha: p.sha, edits: changedEdits(p.fichiers, drafts.edits[p.name] ?? {}) },
    (c) => p.name + " : fusionnée et poussée (commit " + c + ").", () => { delete drafts.edits[p.name]; delete drafts.shas[p.name]; moveTo("#/relire"); }),
  reject: (p) => void send("propositions/refuser", { name: p.name, sha: p.sha },
    (c) => p.name + " : refusée, branche distante supprimée (dernier commit " + c + ").", () => { delete drafts.edits[p.name]; delete drafts.shas[p.name]; moveTo("#/relire"); }),
  classify: (n, casquette, nom) => void send("inbox/classer", { path: n.path, sha: n.sha, casquette, nom },
    () => "Note rangée dans memoire/" + casquette + "/" + nom + ".md.", () => { delete drafts.notes[n.path]; moveTo("#/relire"); }),
  remove: (n) => void send("inbox/supprimer", { path: n.path, sha: n.sha },
    () => n.path + " : supprimée (elle reste dans l'historique git).", () => { delete drafts.notes[n.path]; moveTo("#/relire"); }),
};

const memoireActions: memoire.MemoireActions = {
  search: onSearch,
  view: (v) => { vue = v; render(); },
  open: (path) => go(link("memoire", "fait", path)),
  create: () => go(link("memoire", "nouveau", "1")),
  close: () => go(link("memoire")),
  redraw: () => render(),
  reload: () => void onRefresh(),
  save: (path, d) => {
    const fields = { casquette: d.casquette, texte: d.texte, resume: d.resume, epingle: d.epingle, bloc: d.bloc };
    void send(path ? "memoire/fait/corriger" : "memoire/fait/creer", path ? { ...fields, path, base: d.base } : { ...fields, nom: d.nom },
      (c) => "Fait enregistré (commit " + c + ").", (saved) => { delete editing.facts[path]; moveTo(link("memoire", "fait", saved)); }, true);
  },
  archive: (path, base) => void send("memoire/fait/archiver", { path, base },
    (c) => path + " : archivé (commit " + c + "), toujours dans archives/.", () => { delete editing.facts[path]; moveTo(link("memoire")); }, true),
};

// La vue d'un projet reste choisie quand on ouvre ou ferme une skill
const skillsLink = (k?: { name: string; portee: string }): string => {
  const q = [param("projet") && "projet=" + encodeURIComponent(param("projet")), k && "skill=" + encodeURIComponent(k.name), k && "portee=" + encodeURIComponent(k.portee)].filter(Boolean);
  return "#/skills" + (q.length ? "?" + q.join("&") : "");
};
const skillActions: skills.SkillsActions = {
  open: (k) => go(skillsLink(k)),
  close: () => go(skillsLink()),
  redraw: () => render(),
  reload: () => void onRefresh(),
  save: (k, base, texte) => void send("skills/corriger", { name: k.name, portee: k.portee, base, texte },
    (c) => "Skill " + k.name + " enregistrée (commit " + c + ").", () => { delete editing.skills[skillKey(k)]; }, true),
  pin: (k, epingle) => void send("skills/epingler", { name: k.name, portee: k.portee, base: k.base, epingle },
    (c) => "Skill " + k.name + (epingle ? " épinglée" : " désépinglée") + " (commit " + c + ").", () => {}),
  archive: (k) => void send("skills/archiver", { name: k.name, portee: k.portee, base: k.base },
    (c) => "Skill " + k.name + " archivée (commit " + c + "), toujours dans archives/skills/.",
    () => { delete editing.skills[skillKey(k)]; if (param("skill") === k.name) moveTo(skillsLink()); }),
  restore: (dossier, base) => void send("skills/restaurer", { dossier, base },
    (c) => "Skill " + dossier + " restaurée (commit " + c + ").", () => {}),
  removeArchived: (dossier, base, confirme) => void send("skills/supprimer", { dossier, base, confirme, archivee: true },
    (c) => "Skill archivée " + dossier + " supprimée (commit " + c + "), toujours dans l'historique git.", () => { skills.resetForm(); }),
  project: (projet) => go("#/skills" + (projet ? "?projet=" + encodeURIComponent(projet) : "")),
  create: (name, description, portee) => void send("skills/creer", { name, description, portee },
    (c) => "Skill " + name + " créée (commit " + c + ").", () => { skills.resetForm(); }),
  move: (k, vers) => void send("skills/deplacer", { name: k.name, portee: k.portee, base: k.base, vers },
    (c) => "Skill " + k.name + " déplacée vers " + vers + " (commit " + c + ").", () => { delete editing.skills[skillKey(k)]; if (param("skill") === k.name) moveTo(skillsLink()); }),
  sync: (k, base, relu) => void send("skills/synchroniser", { name: k.name, portee: k.portee, base, relu },
    (c) => "Copie de " + k.name + " mise à jour depuis le projet (commit " + c + ").", () => { delete editing.skills[skillKey(k)]; }),
  detach: (k, base) => void send("skills/detacher", { name: k.name, portee: k.portee, base },
    (c) => "Skill " + k.name + " détachée de son projet (commit " + c + ") : la copie est maintenant la source.", () => { delete editing.skills[skillKey(k)]; }),
  remove: (k, confirme) => void send("skills/supprimer", { name: k.name, portee: k.portee, base: k.base, confirme },
    (c) => "Skill " + k.name + " supprimée (commit " + c + "), toujours dans l'historique git.",
    () => { delete editing.skills[skillKey(k)]; skills.resetForm(); if (param("skill") === k.name) moveTo(skillsLink()); }),
};

// Connecteurs et casquettes : un seul jeu d'actions, l'écran courant dit lequel des deux est ouvert
const declRoute = (): string => routeFromHash(location.hash);
const declView = (ro: boolean): decl.DeclView => ({ names: names(), casq, ro, edite: param("edite"), nouveau: !!param("nouveau") });
const declActions: decl.DeclActions = {
  open: (name) => go(link(declRoute(), "edite", name)),
  create: () => go(link(declRoute(), "nouveau", "1")),
  close: () => go(link(declRoute())),
  redraw: () => render(),
  reload: () => void onRefresh(),
  createCasquette: (nom, base) => void send("casquettes/creer", { nom, base },
    (c) => "Casquette " + nom + " ajoutée (commit " + c + ").", () => { delete editing.casquettes[""]; moveTo(link("casquettes", "edite", nom)); }, true),
  saveCasquette: (nom, d) => void send("casquettes/corriger", { nom, base: d.base, comptes: linesOf(d.comptes), passerelle: d.passerelle, connecteurs: d.connecteurs,
    ...(d.symbole ? { symbole: d.symbole } : {}), ...(d.couleur ? { couleur: d.couleur } : {}) },
    (c) => "Casquette " + nom + " enregistrée (commit " + c + ").", () => { delete editing.casquettes[nom]; }, true),
  removeCasquette: (nom, base) => void send("casquettes/retirer", { nom, base, confirme: nom },
    (c) => "Casquette " + nom + " retirée (commit " + c + "), toujours dans l'historique git.", () => { delete editing.casquettes[nom]; moveTo(link("casquettes")); }, true),
  saveConnecteur: (creer, d, base) => {
    const [vars] = pairsOf(d.vars), [secrets] = pairsOf(d.secrets);
    const body = { name: d.nom.trim(), base, casquette: d.casquette, portee: d.portee, command: linesOf(d.command), url: d.url.trim(), vars, secrets };
    void send(creer ? "connecteurs/creer" : "connecteurs/corriger", body,
      (c) => "Connecteur " + body.name + (creer ? " ajouté" : " enregistré") + " (commit " + c + ").",
      () => { delete editing.connecteurs[creer ? "" : body.name]; if (creer) moveTo(link("connecteurs", "edite", body.name)); }, true);
  },
  removeConnecteur: (nom, base, baseCasquettes) => void send("connecteurs/retirer", { name: nom, base, base_casquettes: baseCasquettes, confirme: nom },
    (c) => "Connecteur " + nom + " retiré (commit " + c + "), de la déclaration et des casquettes qui le citaient.",
    () => { delete editing.connecteurs[nom]; moveTo(link("connecteurs")); }, true),
};

const SVG = "http://www.w3.org/2000/svg";
function compass(): SVGSVGElement {
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 20 20");
  svg.setAttribute("width", "22");
  svg.setAttribute("height", "22");
  svg.setAttribute("aria-hidden", "true");
  const c = document.createElementNS(SVG, "circle");
  c.setAttribute("cx", "10"); c.setAttribute("cy", "10"); c.setAttribute("r", "8.5");
  c.setAttribute("fill", "none"); c.setAttribute("stroke", "currentColor"); c.setAttribute("stroke-width", "1.5");
  const n = document.createElementNS(SVG, "path");
  n.setAttribute("d", "M10 4.5l2 5.5-2 5.5-2-5.5z"); n.setAttribute("fill", "currentColor");
  svg.append(c, n);
  return svg;
}

function icon(shapes: Array<[string, Record<string, string>]>): SVGSVGElement {
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 20 20"); svg.setAttribute("width", "20"); svg.setAttribute("height", "20");
  svg.setAttribute("fill", "none"); svg.setAttribute("stroke", "currentColor"); svg.setAttribute("stroke-width", "1.5");
  svg.setAttribute("stroke-linecap", "round"); svg.setAttribute("aria-hidden", "true");
  for (const [tag, attrs] of shapes) {
    const n = document.createElementNS(SVG, tag);
    for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, v);
    svg.append(n);
  }
  return svg;
}
const THEME_ICONS: Record<Theme, () => SVGSVGElement> = {
  clair: () => icon([["circle", { cx: "10", cy: "10", r: "3.5" }], ["path", { d: "M10 2.5v2M10 15.5v2M2.5 10h2M15.5 10h2M4.7 4.7l1.4 1.4M13.9 13.9l1.4 1.4M4.7 15.3l1.4-1.4M13.9 6.1l1.4-1.4" }]]),
  sombre: () => icon([["path", { d: "M16.5 11.5A6.5 6.5 0 0 1 8.5 3.5a6.5 6.5 0 1 0 8 8z" }]]),
  auto: () => icon([["circle", { cx: "10", cy: "10", r: "7" }], ["path", { d: "M10 3a7 7 0 0 0 0 14z", fill: "currentColor" }]]),
};

// Pages de la barre : les écrans de gestion. Connecteurs et casquettes s'ouvrent depuis l'accueil.
const NAV = ["accueil", "relire", "memoire", "skills"];

function navbar(current: string): HTMLElement {
  const nav = el("nav", "", "navp");
  nav.setAttribute("aria-label", "Écrans du cockpit");
  nav.append(box("brand", compass(), el("span", "cockpit")));
  const c = status?.content;
  for (const id of NAV) {
    const a = el("a", SECTIONS.find((s) => s.id === id)?.title ?? id);
    a.href = "#/" + id;
    if (id === current) a.setAttribute("aria-current", "page");
    if (id === "relire" && c?.relire) a.append(el("span", String(c.relire), "count"));
    nav.append(a);
  }
  nav.append(el("span", "", "sep"));
  const t = button("", cycleTheme, false, "theme");
  t.setAttribute("aria-label", "Thème " + THEME_NAMES[theme] + ". Passer au thème " + NEXT_THEME[theme]);
  t.append(THEME_ICONS[theme]());
  nav.append(t);
  return box("navwrap", nav);
}

function lintLight(): Badge | null {
  if (!alertes) return null;
  if (alertes.erreurs) return { label: "Lint · " + pl(alertes.erreurs, "erreur", "erreurs"), tone: "bad" };
  if (alertes.alertes) return { label: "Lint · " + pl(alertes.alertes, "alerte", "alertes"), tone: "warn" };
  return { label: "Lint · rien à signaler", tone: "ok" };
}

// Texte d'introduction de chaque écran (sous le titre)
const LEADS: Record<string, string> = {
  accueil: "Un coup d'œil sur le dépôt de contexte et sur ce qui attend ta décision.",
  relire: "Rien n'est fusionné tant que tu n'as pas accepté. Chaque fichier modifié est résumé, puis montré tel quel.",
  memoire: "Les faits retenus, par casquette. Chaque casquette a 4 000 caractères chargés dans les sessions.",
  skills: "La fraîcheur est signalée à 14 jours sans usage, l'archivage proposé à 30.",
  connecteurs: "Les connecteurs déclarés pour chaque casquette. Seuls les noms des secrets sont écrits, jamais leur valeur.",
  casquettes: "Les casquettes et leurs comptes. Une casquette vide se retire ; ce qu'elle porte ne se supprime jamais ici.",
};

// Ligne d'état sous la barre : synchro et contrôle à gauche, filtre de casquette et synchronisation à droite
function statusline(): HTMLElement {
  const h = el("div", "", "statusline");
  const lights = box("line tight");
  if (status) lights.append(badge(syncBadge(status)));
  const lint = lintLight();
  if (lint) lights.append(badge(lint));
  // Filtre global : visible sur tous les écrans
  const seg = box("segmented");
  seg.setAttribute("role", "group");
  seg.setAttribute("aria-label", "Casquette affichée");
  for (const n of ["", ...names()]) {
    const b = button("", () => { casq = n; vue = ""; store(CASQ_KEY, casq); void load(); });
    b.setAttribute("aria-pressed", String(casq === n));
    if (n) {
      const s = el("span", symbolFor(names(), n), "symbol " + casqClass(n));
      s.setAttribute("aria-hidden", "true");
      b.append(s, n);
    } else b.textContent = "Toutes";
    seg.append(b);
  }
  const goto = button("Aller à…  ⌘K", () => openPalette(), false, "quiet");
  goto.setAttribute("aria-keyshortcuts", "Meta+K Control+K");
  h.append(lights, box("line tools", seg, goto, button("Synchroniser", () => void onRefresh(), busy)));
  return h;
}

// En-tête complet pour l'accueil ; ailleurs, un titre compact sur une ligne (#237) : le contenu
// et les décisions (À relire) arrivent sans défilement
function hero(route: string): HTMLElement {
  const title = SECTIONS.find((s) => s.id === route)?.title ?? "";
  const compact = route !== "accueil";
  const h = el("header", "", compact ? "hero compact" : "hero");
  if (!compact) h.append(el("div", "cockpit · " + title.toLowerCase(), "eyebrow"));
  h.append(el("h1", title));
  if (LEADS[route]) h.append(el("p", LEADS[route]));
  return h;
}

function stateBanner(): HTMLElement | null {
  if (!status) return null;
  const b = syncBadge(status);
  if (b.tone === "ok") return null;
  const retry = button("Réessayer la connexion", () => void onRefresh(), busy);
  if (status.sync.ok === false) {
    return banner("muted", "Lecture seule", "Dépôt injoignable : tu lis le clone local, les écritures et les validations sont désactivées.", [retry]);
  }
  if (b.tone === "bad") return banner("bad", b.label, "Le cockpit n'écrit plus tant que ce n'est pas résolu dans le dépôt (git).", [retry]);
  return banner("warn", b.label, "Synchronise pour récupérer les derniers commits.");
}

// Contenu principal et, s'il y en a un, tiroir d'édition
function screen(route: string): [HTMLElement, HTMLElement | null] {
  const waiting = (): HTMLElement => box("page", el("p", "Chargement…", "muted"));
  if (message) {
    const p = el("p", message, "error");
    p.setAttribute("role", "alert");
    return [box("page", p), null];
  }
  if (route === "accueil") {
    if (!status) return [waiting(), null];
    return [accueil.accueil(status, alertes, dataRoute === "accueil" ? (data as accueil.AccueilData | null) : null, names()), null];
  }
  if (data === null || dataRoute !== route) return [waiting(), null];
  const ro = busy || readOnly(status);
  switch (route) {
    case "relire": return [relire.relire(data as relire.RelireData, names(), casq, drafts, ro, relireActions), null];
    case "memoire": {
      const m = data as memoire.MemoireData;
      const v = { names: names(), q: search, vue, creating: !!param("nouveau"), ro };
      return [memoire.memoire(m, v, editing, memoireActions), memoire.factDrawer(m, v, editing, memoireActions)];
    }
    case "skills": {
      const s = data as skills.SkillsData;
      return [skills.skills(s, names(), editing, ro, skillActions), skills.skillDrawer(s, editing, ro, skillActions)];
    }
    case "casquettes": {
      const d = data as CasquettesData, v = declView(ro);
      return [decl.casquettes(d, v, declActions), decl.casquetteDrawer(d, v, editing, declActions)];
    }
    default: {
      const d = data as ConnecteursData, v = declView(ro);
      return [decl.connecteurs(d, v, declActions), decl.connecteurDrawer(d, v, editing, declActions)];
    }
  }
}

function render(): void {
  const root = document.getElementById("app");
  if (!root) return;
  const route = routeFromHash(location.hash);
  const focus = document.activeElement instanceof HTMLInputElement && document.activeElement.type === "search";
  const scroll = window.scrollY;
  const main = el("main");
  main.append(statusline(), hero(route));
  const state = stateBanner();
  if (state) main.append(box("notices", state));
  if (notice) {
    const actions = notice.tone === "bad" ? [button("Relire le dépôt", () => void onRefresh())] : [];
    main.append(box("notices", banner(notice.tone, notice.text, "", actions, notice.details)));
  }
  const [content, drawer] = screen(route);
  const work = box("work", content);
  if (drawer) work.append(drawer);
  main.append(work);
  root.replaceChildren(navbar(route), main);
  const here = route + detailParam();
  window.scrollTo(0, here === shown ? scroll : 0);
  shown = here;
  if (focus) { const i = root.querySelector<HTMLInputElement>("input[type=search]"); if (i) { i.focus(); i.setSelectionRange(i.value.length, i.value.length); } }
}

function onSearch(q: string): void {
  search = q;
  window.clearTimeout(searchTimer);
  searchTimer = window.setTimeout(() => void load(), 250);
}

async function onRefresh(): Promise<void> {
  notice = null;
  editing.refusal = null;
  try {
    status = await refresh(token as string);
    casquettes = await fetchCasquettes();
    alertes = await read<Alertes>(token as string, "alertes").catch(() => null);
    message = "";
  } catch (e) { message = fail(e); }
  loadedFor = "";
  void load();
}

// Palette ⌘K (#240) : les écrans, puis les faits, skills et connecteurs du dépôt (lus à l'ouverture)
function openPalette(): void {
  if (!token) return;
  const t = token;
  const ecrans: Destination[] = ([["accueil", "Accueil"], ["relire", "À relire"], ["memoire", "Mémoire"], ["skills", "Skills"],
    ["connecteurs", "Connecteurs"], ["casquettes", "Casquettes"]] as Array<[string, string]>).map(([r, l]) => ({ label: l, hint: "Écran", hash: link(r) }));
  showPalette(async () => {
    const [m, sk, cn] = await Promise.all([
      read<Memoire>(t, "memoire", { q: "" }).catch(() => null),
      read<Skills>(t, "skills", {}).catch(() => null),
      read<ConnecteursData>(t, "connecteurs").catch(() => null),
    ]);
    return [
      ...ecrans,
      ...(m?.faits ?? []).map((f) => ({ label: f.masque.length ? f.id : f.resume || f.id, hint: "Fait · " + f.casquette, hash: link("memoire", "fait", f.path) })),
      ...(sk?.skills ?? []).map((k) => ({ label: k.name, hint: "Skill · " + k.portee, hash: skillsLink({ name: k.name, portee: k.portee }) })),
      ...(cn?.connecteurs ?? []).map((c) => ({ label: c.name, hint: "Connecteur · " + (c.casquette || "commun"), hash: link("connecteurs", "edite", c.name) })),
    ];
  }, go);
}

async function fetchCasquettes(): Promise<CasquetteRow[]> {
  const rows = (await read<{ casquettes: CasquetteRow[] }>(token as string, "casquettes")).casquettes;
  setIdentities(rows);
  return rows;
}

async function start(): Promise<void> {
  loadToken();
  window.addEventListener("hashchange", () => {
    notice = null; editing.refusal = null; editing.confirm = ""; drafts.confirm = ""; drafts.editing = "";
    void load();
  });
  if (!token) { message = describeError(401); render(); return; }
  installKeyboard(() => routeFromHash(location.hash), openPalette);
  casq = stored(CASQ_KEY) ?? "";
  render();
  try {
    status = await getStatus(token);
    casquettes = await fetchCasquettes().catch(() => []);
    if (casq && !names().includes(casq)) casq = "";
    alertes = await read<Alertes>(token, "alertes").catch(() => null);
  } catch (e) { message = fail(e); render(); return; }
  await load();
}

void start();
