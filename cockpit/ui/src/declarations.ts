// Écrans « Casquettes » et « Connecteurs » : lecture, et tiroir pour ajouter, corriger ou retirer (#132, ADR 0005 § 6).
// Les saisies sont gardées dans Editing (hors du DOM) ; un refus du serveur s'affiche dans le tiroir.
import { banner, box, button, casqTag, el, empty, explained, field, list, table } from "./dom.ts";
import { drawer, refusalBox, type Editing } from "./editor.ts";
import {
  connecteurDraft, linesOf, pairsOf, pl, validCasqName, validConnName,
  type CasquetteDraft, type CasquetteRow, type CasquettesData, type ConnecteurDraft, type ConnecteurRow, type ConnecteursData,
} from "./lib.ts";

export interface DeclActions {
  open(name: string): void;
  create(): void;
  close(): void;
  redraw(): void;
  reload(): void;
  createCasquette(nom: string, base: string): void;
  saveCasquette(nom: string, d: CasquetteDraft): void;
  removeCasquette(nom: string, base: string): void;
  saveConnecteur(creer: boolean, d: ConnecteurDraft, base: string): void;
  removeConnecteur(nom: string, base: string, baseCasquettes: string): void;
}
export interface DeclView { names: string[]; casq: string; ro: boolean; edite: string; nouveau: boolean }

function textInput(value: string, max: number, placeholder = ""): HTMLInputElement {
  const i = el("input");
  i.type = "text"; i.value = value; i.maxLength = max; i.placeholder = placeholder;
  i.autocomplete = "off"; i.spellcheck = false;
  return i;
}
function select(options: string[], value: string): HTMLSelectElement {
  const s = el("select");
  for (const o of options) { const x = el("option", o); x.value = o; x.selected = o === value; s.append(x); }
  return s;
}
function area(value: string, rows: number): HTMLTextAreaElement {
  const a = el("textarea", "", "mono");
  a.value = value; a.rows = rows; a.spellcheck = false;
  return a;
}
const hint = (text: string): HTMLElement => el("p", text, "small muted");
const fileNote = (what: string): HTMLElement =>
  el("p", "Enregistrer = un commit direct sur la branche principale, après contrôle des secrets, consignes cachées et caractères invisibles. " + what, "small muted");

// ── Casquettes ───────────────────────────────────────────────────────────────
export function casquettes(d: CasquettesData, v: DeclView, a: DeclActions): HTMLElement {
  const page = box("page");
  page.append(box("toolbar", el("span", "Les casquettes déclarées dans casquettes.toml.", "muted"), button("Nouvelle casquette", a.create, v.ro, "primary")));
  const shown = v.casq ? d.casquettes.filter((c) => c.name === v.casq || c.name === "commun") : d.casquettes;
  for (const c of shown) {
    const card = el("section", "", "card");
    const h = el("h2");
    h.append(casqTag(v.names, c.name));
    card.append(h);
    const dl = el("dl");
    const rows: Array<[string, string]> = [
      ["Comptes", c.comptes.join(", ") || (c.name === "commun" ? "ceux qu'aucune casquette ne réclame" : "aucun")],
      ["Passerelle IA", c.passerelle || "—"],
      ["Connecteurs", c.connecteurs.join(", ") || "aucun"],
      ["Faits", String(c.faits)],
    ];
    for (const [k, x] of rows) dl.append(el("dt", k), el("dd", x));
    card.append(dl);
    if (c.name !== "commun") card.append(box("line", button("Modifier", () => a.open(c.name), false, "link")));
    page.append(card);
  }
  page.append(el("p", "« commun » n'a pas de section : c'est ce qu'aucune casquette ne réclame.", "muted"));
  return page;
}

function casqDraft(c: CasquetteRow | null, base: string): CasquetteDraft {
  return c ? { base, comptes: c.comptes.join("\n"), passerelle: c.passerelle, connecteurs: [...c.connecteurs], symbole: c.symbole ?? "", couleur: c.couleur ?? "" }
    : { base, comptes: "", passerelle: "", connecteurs: [] };
}

export function casquetteDrawer(d: CasquettesData, v: DeclView, e: Editing, a: DeclActions): HTMLElement | null {
  const c = v.edite ? d.casquettes.find((x) => x.name === v.edite && x.name !== "commun") ?? null : null;
  if (!c && !v.nouveau) return null;
  const key = c?.name ?? "";
  const panel = drawer(c ? "Casquette" : "Nouvelle casquette", c ? c.name : "casquettes.toml", a.close);
  if (e.refusal) panel.append(refusalBox(e.refusal, "", a.reload, a.reload, () => { e.refusal = null; a.redraw(); }));

  if (!c) {
    const name = textInput(e.casquettes[""]?.comptes ?? "", 31, "pro, perso, asso…");
    const create = button("Créer la casquette", () => a.createCasquette(name.value.trim(), d.base), v.ro || !validCasqName(name.value.trim()), "primary");
    name.addEventListener("input", () => {
      e.casquettes[""] = { base: d.base, comptes: name.value, passerelle: "", connecteurs: [] };
      create.disabled = v.ro || !validCasqName(name.value.trim());
    });
    panel.append(field("Nom (minuscules, chiffres et tirets)", name), hint("Elle est créée vide : ajoute ensuite ses comptes et ses connecteurs. Sur un Mac, elle n'a ni trousseau ni compte tant que rien ne s'y applique."), box("line", create), fileNote(""));
    return panel;
  }

  const draft = e.casquettes[key] ?? casqDraft(c, d.base);
  const comptes = area(draft.comptes, 4);
  const passerelle = textInput(draft.passerelle, 41, "un des comptes ci-dessus, ou vide");
  // Apparence (#236) : un symbole pas encore pris par une autre casquette, une couleur de la palette
  const pal = d.palette ?? { symboles: [], couleurs: [] };
  const taken = new Set(d.casquettes.filter((x) => x.name !== c.name).map((x) => x.symbole ?? ""));
  const symbole = select(pal.symboles.filter((s) => !taken.has(s) || s === draft.symbole), draft.symbole ?? "");
  const couleur = select(pal.couleurs, draft.couleur ?? "");
  const current = (): CasquetteDraft => ({ base: draft.base, comptes: comptes.value, passerelle: passerelle.value.trim(), connecteurs: boxes.filter(([, b]) => b.checked).map(([n]) => n),
    symbole: symbole.value, couleur: couleur.value });
  const boxes: Array<[string, HTMLInputElement]> = [];
  const known = [...d.declares, ...draft.connecteurs.filter((n) => !d.declares.includes(n))];
  const checks = box("stack");
  for (const n of known) {
    const b = el("input");
    b.type = "checkbox"; b.checked = draft.connecteurs.includes(n);
    boxes.push([n, b]);
    const l = el("label", "", "check");
    l.append(b, el("span", n + (d.declares.includes(n) ? "" : " (déclaré nulle part : décoche pour l'ôter)")));
    checks.append(l);
  }
  const save = button("Enregistrer", () => a.saveCasquette(c.name, current()), v.ro, "primary");
  const keep = (): void => { e.casquettes[key] = current(); };
  for (const x of [comptes, passerelle, symbole, couleur, ...boxes.map(([, b]) => b)]) x.addEventListener("input", keep);

  if (e.casquettes[key] && draft.base !== d.base) {
    panel.append(banner("warn", "Le fichier a changé depuis ta saisie", "Version actuelle : " + (c.comptes.join(", ") || "aucun compte") + ".",
      [button("Reprendre la version du dépôt", () => { delete e.casquettes[key]; e.refusal = null; a.redraw(); }),
        button("Garder ma saisie", () => { e.casquettes[key] = { ...current(), base: d.base }; e.refusal = null; a.redraw(); })]));
  }
  panel.append(field("Comptes (un nom par ligne)", comptes), hint("Les noms des comptes dotfiles (dotfiles account list, sur un Mac). Un compte n'appartient qu'à une casquette."),
    field("Passerelle IA", passerelle));
  if (pal.symboles.length) {
    panel.append(box("line", field("Symbole", symbole), field("Couleur", couleur)),
      hint("Son apparence partout : cockpit, invite du terminal, barre des menus. Deux casquettes n'ont jamais le même symbole."));
  }
  if (known.length) panel.append(el("div", "Connecteurs", "eyebrow"), checks);
  else panel.append(hint("Aucun connecteur déclaré : ajoute-en depuis l'écran Connecteurs."));
  const actions = box("line", save);
  const blockers = c.bloquants ?? [];
  if (e.confirm === "casquette:" + c.name) {
    actions.append(button("Confirmer le retrait", () => a.removeCasquette(c.name, d.base), v.ro, "danger"), button("Annuler", () => { e.confirm = ""; a.redraw(); }));
  } else actions.append(explained(button("Retirer la casquette", () => { e.confirm = "casquette:" + c.name; a.redraw(); }, v.ro || blockers.length > 0),
    v.ro ? "Lecture seule : les écritures sont désactivées" : "Bloqué : elle porte encore " + pl(blockers.length, "élément", "éléments") + " (liste ci-dessous)"));
  panel.append(actions);
  if (blockers.length) panel.append(banner("muted", "Retrait impossible tant qu'elle porte encore :", "Déplace ou archive d'abord ces éléments (rien n'est jamais supprimé ici).", [], blockers));
  else panel.append(hint("Une casquette vide se retire : seule sa déclaration disparaît (elle reste dans l'historique git)."));
  panel.append(fileNote("Base : " + d.base.slice(0, 7) + "."));
  return panel;
}

// ── Connecteurs ──────────────────────────────────────────────────────────────
export function connecteurs(d: ConnecteursData, v: DeclView, a: DeclActions): HTMLElement {
  const page = box("page");
  page.append(box("toolbar", el("span", "Les connecteurs déclarés dans acces/connecteurs.toml.", "muted"), button("Nouveau connecteur", a.create, v.ro, "primary")));
  if (!d.connecteurs.length) { page.append(empty("Aucun connecteur déclaré (acces/connecteurs.toml).")); return page; }
  page.append(table("Connecteurs", ["Connecteur", "Casquette", "Portée", "Cible", "Variables", "Secrets (noms)"],
    d.connecteurs.map((c) => [button(c.name, () => a.open(c.name), false, "row-link"), casqTag(v.names, c.casquette), c.portee, c.cible || "—",
      c.variables.join(", ") || "—", c.secrets.join(", ") || "—"]),
    d.connecteurs.findIndex((c) => c.name === v.edite)));
  page.append(el("p", "Seuls les noms des secrets sont lus et écrits, jamais leur valeur : elle se saisit sur chaque Mac (secret set).", "muted"));
  return page;
}

function problems(x: ConnecteurDraft, creer: boolean): string[] {
  const out: string[] = [];
  if (creer && !validConnName(x.nom.trim())) out.push("Nom : minuscules, chiffres et tirets");
  if (x.portee === "local" && !linesOf(x.command).length) out.push("Commande : une ligne par argument");
  if (x.portee === "distant" && !/^https?:\/\/[^\s"\\@]+$/.test(x.url.trim())) out.push("Adresse : http(s), sans identifiants");
  if (x.portee !== "compte") {
    const bad = [...pairsOf(x.vars)[1].map((l) => "Variables : « " + l + " »"), ...pairsOf(x.secrets)[1].map((l) => "Secrets : « " + l + " »")];
    out.push(...bad);
  }
  return out;
}

export function connecteurDrawer(d: ConnecteursData, v: DeclView, e: Editing, a: DeclActions): HTMLElement | null {
  const c: ConnecteurRow | null = v.edite ? d.connecteurs.find((x) => x.name === v.edite) ?? null : null;
  if (!c && !v.nouveau) return null;
  const key = c?.name ?? "";
  const panel = drawer(c ? "Connecteur" : "Nouveau connecteur", c ? c.name : "acces/connecteurs.toml", a.close);
  if (c?.masque) {
    panel.append(banner("bad", "Contenu masqué", "Le contrôle de sécurité a écarté une valeur de ce connecteur. Corrige le fichier dans le dépôt : il ne se modifie pas ici.", []));
    return panel;
  }
  const draft = e.connecteurs[key] ?? connecteurDraft(c, v.casq, d.base);
  const nom = textInput(draft.nom, 30, "gitlab, docs…");
  const casq = el("select");
  for (const n of ["commun", ...v.names.filter((x) => x !== "commun")]) casq.append(new Option(n, n));
  casq.value = draft.casquette;
  const portee = el("select");
  portee.append(new Option("local : lancé sur le Mac (commande)", "local"), new Option("distant : serveur en HTTPS (adresse)", "distant"), new Option("compte : branché dans l'appli Claude (rien n'est généré)", "compte"));
  portee.value = draft.portee;
  const command = area(draft.command, 3);
  const url = textInput(draft.url, 300, "https://mcp.exemple.example/mcp");
  const vars = area(draft.vars, 3);
  const secrets = area(draft.secrets, 3);

  const current = (): ConnecteurDraft => ({ base: draft.base, nom: nom.value, casquette: casq.value, portee: portee.value, command: command.value, url: url.value, vars: vars.value, secrets: secrets.value });
  const save = button("Enregistrer", () => a.saveConnecteur(!c, current(), d.base), v.ro || problems(draft, !c).length > 0, "primary");
  const note = el("p", "", "small muted");
  const keep = (): void => {
    const x = current();
    e.connecteurs[key] = x;
    const p = problems(x, !c);
    save.disabled = v.ro || p.length > 0;
    note.textContent = p.length ? "À corriger : " + p.join(" ; ") : "";
  };
  for (const x of [nom, casq, command, url, vars, secrets]) x.addEventListener("input", keep);
  casq.addEventListener("change", keep);
  portee.addEventListener("change", () => { keep(); a.redraw(); });

  if (c && e.connecteurs[key] && draft.base !== d.base) {
    panel.append(banner("warn", "Le fichier a changé depuis ta saisie", "Version actuelle : " + (c.cible || c.portee) + ".",
      [button("Reprendre la version du dépôt", () => { delete e.connecteurs[key]; e.refusal = null; a.redraw(); }),
        button("Garder ma saisie", () => { e.connecteurs[key] = { ...current(), base: d.base }; e.refusal = null; a.redraw(); })]));
  }
  if (e.refusal) panel.append(refusalBox(e.refusal, "", a.reload, a.reload, () => { e.refusal = null; a.redraw(); }));
  if (!c) panel.append(field("Nom (minuscules, chiffres et tirets)", nom));
  panel.append(field("Casquette", casq), field("Portée", portee));
  if (draft.portee === "local") panel.append(field("Commande (un argument par ligne)", command));
  if (draft.portee === "distant") panel.append(field("Adresse", url));
  if (draft.portee !== "compte") {
    panel.append(field("Variables (NOM = valeur)", vars), field("Secrets (VARIABLE = nom du secret)", secrets),
      hint("Le nom d'un secret commence par mcp-<casquette>-<connecteur> (mcp-commun-… sans casquette), et sa valeur se saisit sur chaque Mac : jamais ici."));
  } else panel.append(hint("Un connecteur « compte » est seulement déclaré : dotfiles doctor rappelle de le brancher dans l'appli."));
  panel.append(note);
  keep();
  const actions = box("line", save);
  if (c) {
    if (e.confirm === "connecteur:" + c.name) {
      actions.append(button("Confirmer le retrait", () => a.removeConnecteur(c.name, d.base, d.base_casquettes), v.ro, "danger"), button("Annuler", () => { e.confirm = ""; a.redraw(); }));
    } else actions.append(button("Retirer le connecteur", () => { e.confirm = "connecteur:" + c.name; a.redraw(); }, v.ro));
  }
  panel.append(actions);
  if (c) panel.append(list(["Retirer ôte aussi son nom de la liste des casquettes qui le citent (un seul commit).", "Les secrets déjà saisis restent dans le trousseau de chaque Mac."]));
  panel.append(fileNote(c ? "Base : " + d.base.slice(0, 7) + "." : ""));
  return panel;
}
