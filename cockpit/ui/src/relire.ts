// Écran « À relire » : propositions de la revue et des fiches (branches revue/… et ingest/…) et notes de inbox/,
// liste à gauche, détail à droite. Tout texte vient du dépôt : textContent seulement (voir dom.ts).
import { badge, banner, box, button, casqTag, el, empty, explained, field, list, tag } from "./dom.ts";
import { casqLabel } from "./screens.ts";
import {
  acceptBlock, canAccept, checkSummary, diffKind, fileTag, proposalBadge, shortDate, validName,
  type Fichier, type Note, type Proposition, type Relire,
  pl,
} from "./lib.ts";

export interface Drafts {
  edits: Record<string, Record<string, string>>; // branche → fichier → texte corrigé
  shas: Record<string, string>; // branche → commit lu
  notes: Record<string, { casquette: string; nom: string }>;
  confirm: string; // action destructive en attente de confirmation
  editing: string; // branche dont les fichiers sont ouverts à la correction
}
export interface Actions {
  open(name: string): void;
  openNote(path: string): void;
  reload(): void;
  redraw(): void;
  accept(p: Proposition): void;
  reject(p: Proposition): void;
  classify(n: Note, casquette: string, nom: string): void;
  remove(n: Note): void;
}
export interface RelireData { liste: Relire; detail: Proposition | null; note: string }

// Deux clics pour ce qui supprime : le premier demande confirmation
function destructive(key: string, label: string, sure: string, d: Drafts, ro: boolean, a: Actions, run: () => void): HTMLElement[] {
  if (d.confirm !== key) return [button(label, () => { d.confirm = key; a.redraw(); }, ro, "quiet-danger")];
  return [button(sure, run, ro, "danger"), button("Annuler", () => { d.confirm = ""; a.redraw(); })];
}

function item(selected: boolean, onClick: () => void, title: string, text: string, foot: HTMLElement[]): HTMLElement {
  const b = button("", onClick, false, "item" + (selected ? " selected" : ""));
  b.setAttribute("aria-current", String(selected));
  b.append(el("span", title, "mono"), el("span", text), box("line tight small muted", ...foot));
  return b;
}

export function relire(r: RelireData, names: string[], casq: string, d: Drafts, ro: boolean, a: Actions): HTMLElement {
  const { liste } = r;
  if (!liste.branches.length && !liste.inbox.length) {
    return box("page", box("card done", el("div", "✓", "figure"), el("h2", "Tout est relu"),
      el("p", "Aucune proposition en attente. La prochaine revue arrive après ta prochaine session.", "muted")));
  }
  const left = el("section", "", "queue");
  left.setAttribute("aria-label", "Propositions");
  left.append(el("h2", "Branches à relire · " + liste.branches.length, "eyebrow"));
  if (!liste.branches.length) left.append(empty("Aucune branche en attente."));
  for (const b of liste.branches) {
    const foot = b.casquettes.map((c) => casqTag(names, c));
    foot.push(el("span", shortDate(b.date)));
    if (b.conflit || b.bloques) foot.push(badge(proposalBadge(b.conflit, b.bloques)));
    left.append(item(r.detail?.name === b.name, () => a.open(b.name), b.name, b.sujets.join(" · ") || pl(b.fichiers, "fichier", "fichiers"), foot));
  }
  left.append(el("h2", "Inbox · " + pl(liste.inbox.length, "note", "notes"), "eyebrow"));
  if (!liste.inbox.length) left.append(empty("Inbox vide."));
  for (const n of liste.inbox) {
    left.append(item(r.note === n.path, () => a.openNote(n.path), n.path, n.masque.length ? "Contenu masqué" : n.texte.slice(0, 80),
      [tag({ label: "À trier", tone: "warn" })]));
  }
  const right = el("section", "", "detail");
  right.setAttribute("aria-label", "Détail");
  const n = liste.inbox.find((x) => x.path === r.note);
  if (r.detail) right.append(...proposition(r.detail, d, ro, a));
  else if (n) right.append(box("page", note(n, liste.casquettes, names, casq, d, ro, a)));
  else right.append(box("page", empty("Choisis une proposition ou une note.")));
  return box("split", left, right);
}

function note(n: Note, casquettes: string[], names: string[], casq: string, d: Drafts, ro: boolean, a: Actions): HTMLElement {
  const c = el("section", "", "card");
  c.append(el("h2", n.path, "mono"));
  const remove = destructive("note:" + n.path, "Supprimer", "Confirmer la suppression", d, ro, a, () => a.remove(n));
  if (n.masque.length) {
    c.append(banner("bad", "Contenu masqué", n.masque.join(" ; ") + ". Corrige le fichier dans le dépôt, ou supprime la note."), box("line", ...remove));
    return c;
  }
  c.append(el("pre", n.texte, "fact"));
  const draft = d.notes[n.path] ?? { casquette: casquettes.includes(casq) ? casq : "", nom: n.nom };
  const sel = el("select");
  sel.append(new Option("— à choisir —", ""));
  for (const k of casquettes) sel.append(new Option(casqLabel(names, k), k));
  sel.value = draft.casquette;
  const inp = el("input");
  inp.type = "text"; inp.value = draft.nom; inp.maxLength = 60;
  const go = button("Classer dans la mémoire", () => a.classify(n, sel.value, inp.value), ro || !draft.casquette || !validName(draft.nom), "primary");
  const save = (): void => { d.notes[n.path] = { casquette: sel.value, nom: inp.value }; go.disabled = ro || !sel.value || !validName(inp.value); };
  sel.addEventListener("change", save);
  inp.addEventListener("input", save);
  c.append(field("Casquette", sel), field("Nom du fait (minuscules, chiffres et tirets)", inp), box("line", go, ...remove));
  return c;
}

function diff(lines: string[]): HTMLElement {
  const pre = el("pre", "", "diff");
  for (const l of lines) pre.append(el("span", l, diffKind(l)));
  return pre;
}

function file(p: Proposition, f: Fichier, d: Drafts, ro: boolean): HTMLElement {
  const c = el("section", "", "card file");
  c.append(box("file-head", box("", el("h3", f.resume), el("div", f.path, "mono small muted")), tag(fileTag(f))));
  if (f.blocage.length) c.append(banner("bad", "Contrôle refusé", "", [], f.blocage));
  if (f.modifie_sur_main) c.append(el("p", "Ce fichier a aussi changé sur la branche principale : il ne se corrige pas ici.", "muted"));
  if (f.diff.length) c.append(diff(f.diff));
  else if (f.masque) c.append(el("p", "Diff non affiché : il montrerait une valeur écartée par le contrôle.", "muted"));
  if (f.editable) {
    const current = d.edits[p.name]?.[f.path];
    const det = el("details");
    det.open = d.editing === p.name || (current !== undefined && current !== f.texte);
    det.append(el("summary", "Corriger ce fichier"));
    const area = el("textarea", "", "mono");
    area.value = current ?? f.texte;
    area.rows = Math.min(24, area.value.split("\n").length + 2);
    area.disabled = ro;
    area.spellcheck = false;
    area.setAttribute("aria-label", "Texte de " + f.path);
    area.addEventListener("input", () => { (d.edits[p.name] ??= {})[f.path] = area.value; });
    det.append(area);
    c.append(det);
  }
  return c;
}

function proposition(p: Proposition, d: Drafts, ro: boolean, a: Actions): HTMLElement[] {
  const page = box("page with-bar"); // la barre d'actions flottante ne recouvre jamais la fin de la page
  page.append(box("", el("h2", p.name, "mono"), el("div", shortDate(p.date) + " · " + pl(p.fichiers.length, "fichier", "fichiers"), "muted")));
  const checks = box("card checks");
  for (const b of checkSummary(p.fichiers)) checks.append(badge(b));
  checks.append(badge(proposalBadge(p.conflit, p.fichiers.filter((f) => f.blocage.length).length)));
  page.append(checks);
  if (p.sujets.length) page.append(list(p.sujets));
  if (p.conflit) page.append(banner("bad", "Fusion en conflit", "Résous-la dans le dépôt, ou refuse la proposition."));
  for (const f of p.fichiers) page.append(file(p, f, d, ro));
  const actions = box("line tight",
    ...destructive("branche:" + p.name, "Refuser", "Confirmer : supprimer la branche distante", d, ro, a, () => a.reject(p)),
    explained(button("Éditer avant d'accepter", () => { d.editing = p.name; a.redraw(); }, ro || !p.fichiers.some((f) => f.editable)),
      ro ? "" : "Aucun fichier modifiable ici"),
    explained(button("Accepter et fusionner", () => a.accept(p), ro || !canAccept(p), "primary"), acceptBlock(p, ro)));
  const bar = box("actionbar", el("p", "Accepter fusionne la branche puis pousse, contrôles et lint compris. Refuser supprime la branche distante.", "small muted"), actions);
  return [page, bar];
}
